// Session sync: keeps the WhatsApp auth database in Cloudflare KV so a deploy or a
// restart resumes the same session instead of asking for a new pairing.
//
// Everything here is best-effort. If the env vars are missing, or Cloudflare returns
// an error, the bot boots normally and just runs without sync.
import fsp from 'node:fs/promises'
import path from 'node:path'
import { createRequire } from 'node:module'

const require = createRequire(import.meta.url)

const DB_NAME = 'main.db'
const KV_KEY = process.env.CF_KV_KEY || 'sessions/main/main.db'
const CHECK_INTERVAL_MS = 60 * 1000        // look for changes every minute
const MIN_UPLOAD_INTERVAL_MS = 5 * 60 * 1000 // and upload at most once per 5 minutes
const MAX_VALUE_BYTES = 24 * 1024 * 1024   // Cloudflare KV caps a value at 25 MB
const SQLITE_MAGIC = 'SQLite format 3\0'

let activeStore = null
let timer = null
let lastSignature = ''
let lastUploadAt = 0
let uploading = false

function log(message) {
  console.log('[session-sync] ' + message)
}

function readConfig() {
  const account = process.env.CF_ACCOUNT_ID
  const namespace = process.env.CF_KV_NAMESPACE
  const token = process.env.CF_API_TOKEN
  if (!account || !namespace || !token) {
    return { error: 'missing CF_ACCOUNT_ID / CF_KV_NAMESPACE / CF_API_TOKEN' }
  }
  return { account, namespace, token }
}

function valueUrl({ account, namespace }) {
  return 'https://api.cloudflare.com/client/v4/accounts/' + account +
    '/storage/kv/namespaces/' + namespace + '/values/' + encodeURIComponent(KV_KEY)
}

function isSqlite(buffer) {
  return buffer.length > 16 && buffer.subarray(0, 16).toString('latin1') === SQLITE_MAGIC
}

// A database file exists as soon as the auth store creates it, before anyone pairs. Saving or
// restoring one of those would make the next boot think it has a session, so only a database
// that actually holds the main creds counts.
// A creds row appears as soon as the socket opens, before anyone pairs, so the row alone proves
// nothing. Only creds that carry a linked account count.
function credsRegistered(raw) {
  try {
    const creds = JSON.parse(String(raw))
    return Boolean(creds && (creds.me || creds.registered === true))
  } catch {
    return false
  }
}

function hasPairing(filePath) {
  try {
    const { DatabaseSync } = require('node:sqlite')
    const db = new DatabaseSync(filePath, { readOnly: true })
    try {
      const row = db.prepare("SELECT value FROM auth_sessions WHERE key_id = 'creds' LIMIT 1").get()
      return Boolean(row && credsRegistered(row.value))
    } finally {
      db.close()
    }
  } catch (err) {
    log('pairing check failed (' + (err?.message || err) + '), treating the copy as unpaired')
    return false
  }
}

function storeHasPairing(store) {
  try {
    const row = store.db.prepare("SELECT value FROM auth_sessions WHERE session_id = 'main' AND key_id = 'creds' LIMIT 1").get()
    return Boolean(row && credsRegistered(row.value))
  } catch {
    return false
  }
}

function signatureOf(stat) {
  return String(stat.size) + ':' + String(Math.round(stat.mtimeMs))
}

// Download the saved database into the session folder before the auth store opens it.
// Returns true when it is safe to auto-save from this boot.
export async function restoreSession(sessionDir) {
  const config = readConfig()
  if (config.error) {
    log('skipped: ' + config.error)
    return false
  }

  const dbPath = path.join(sessionDir, DB_NAME)
  try {
    const response = await fetch(valueUrl(config), {
      method: 'GET',
      headers: { Authorization: 'Bearer ' + config.token }
    })

    if (response.status === 404) {
      log('no saved session in KV (' + KV_KEY + '), starting fresh')
      return true
    }
    if (!response.ok) {
      log('skipped: KV GET failed HTTP ' + response.status)
      return false
    }

    const buffer = Buffer.from(await response.arrayBuffer())
    if (!isSqlite(buffer)) {
      log('skipped: KV value is not a SQLite database (' + buffer.length + ' bytes)')
      return false
    }

    await fsp.mkdir(sessionDir, { recursive: true })
    const tempPath = dbPath + '.restore'
    await fsp.writeFile(tempPath, buffer)
    if (!hasPairing(tempPath)) {
      await fsp.rm(tempPath, { force: true })
      log('KV copy holds no pairing yet, starting fresh')
      return true
    }
    // A stale WAL from an older boot would not match the restored database.
    for (const suffix of ['-wal', '-shm']) {
      await fsp.rm(dbPath + suffix, { force: true })
    }
    await fsp.rename(tempPath, dbPath)
    log('restored ' + DB_NAME + ' from KV (' + buffer.length + ' bytes)')
    return true
  } catch (err) {
    log('skipped: restore failed: ' + (err?.message || err))
    return false
  }
}

async function upload(store, reason) {
  if (uploading) return false
  uploading = true
  try {
    const config = readConfig()
    if (config.error) {
      log('skipped: ' + config.error)
      return false
    }

    if (!storeHasPairing(store)) {
      log('skipped: the main session is not paired yet, nothing to save')
      return false
    }

    // Flush the WAL through the bot's own connection, so main.db is complete on its own.
    try {
      store.db.exec('PRAGMA wal_checkpoint(TRUNCATE)')
    } catch (err) {
      log('checkpoint failed: ' + (err?.message || err))
    }

    const stat = await fsp.stat(store.dbPath)
    const buffer = await fsp.readFile(store.dbPath)
    if (!isSqlite(buffer)) {
      log('skipped: local database is not ready')
      return false
    }
    if (buffer.length > MAX_VALUE_BYTES) {
      log('skipped: database is ' + buffer.length + ' bytes, over the KV limit')
      return false
    }

    const response = await fetch(valueUrl(config), {
      method: 'PUT',
      headers: {
        Authorization: 'Bearer ' + config.token,
        'Content-Type': 'application/octet-stream'
      },
      body: buffer
    })
    if (!response.ok) {
      log('skipped: KV PUT failed HTTP ' + response.status + ' (' + reason + ')')
      return false
    }

    lastSignature = signatureOf(stat)
    lastUploadAt = Date.now()
    log('saved ' + DB_NAME + ' to KV (' + buffer.length + ' bytes, ' + reason + ')')
    return true
  } catch (err) {
    log('skipped: save failed: ' + (err?.message || err))
    return false
  } finally {
    uploading = false
  }
}

// Save right now, regardless of the change check. Used on shutdown and right after pairing.
export async function saveNow(store) {
  const target = store || activeStore
  if (!target?.dbPath) return false
  return upload(target, 'now')
}

// Drop the saved copy: a session WhatsApp has rejected must never come back on the next boot.
export async function clearRemote() {
  const config = readConfig()
  if (config.error) {
    log('skipped: ' + config.error)
    return false
  }
  try {
    const response = await fetch(valueUrl(config), {
      method: 'DELETE',
      headers: { Authorization: 'Bearer ' + config.token }
    })
    if (!response.ok && response.status !== 404) {
      log('skipped: KV DELETE failed HTTP ' + response.status)
      return false
    }
    lastSignature = ''
    log('cleared remote copy after logout')
    return true
  } catch (err) {
    log('skipped: clear failed: ' + (err?.message || err))
    return false
  }
}

export function startAutoSave(store) {
  if (timer) return
  if (!store?.dbPath) {
    log('skipped: no auth store to save')
    return
  }

  activeStore = store
  timer = setInterval(async () => {
    try {
      const stat = await fsp.stat(store.dbPath)
      const signature = signatureOf(stat)
      if (signature === lastSignature) return
      if (Date.now() - lastUploadAt < MIN_UPLOAD_INTERVAL_MS) return
      await upload(store, 'auto')
    } catch {
      // The database may be mid-write; the next tick tries again.
    }
  }, CHECK_INTERVAL_MS)
  timer.unref?.()

  process.on('beforeExit', () => {
    saveNow(store).catch(() => {})
  })

  log('auto-save on: checks every ' + Math.round(CHECK_INTERVAL_MS / 1000) + 's, uploads at most every ' +
    Math.round(MIN_UPLOAD_INTERVAL_MS / 60000) + ' min -> ' + KV_KEY)
}

export default { restoreSession, startAutoSave, saveNow, clearRemote }
