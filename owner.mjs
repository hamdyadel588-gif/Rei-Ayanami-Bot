// LID -> phone resolution, two places:
//  1) the owner check: in groups WhatsApp delivers the sender as a @lid jid, so a phone
//     number in config.owners never matched. Resolve the sender's phone before the check.
//  2) resolveTargetFromEnvelope: a target taken from a mention came back as the @lid jid,
//     so the reply text carried the long LID digits. Prefer the participant's phone jid.
// Group participants first, then Baileys' own lidMapping. Fails loudly, safe to re-run.
import fs from 'node:fs'

const p = 'magi/dispatcher.js'
let s = fs.readFileSync(p, 'utf8')

if (s.includes('[owner] lid=')) {
  console.log('[owner] already applied')
  process.exit(0)
}

const edits = [
  {
    label: 'target jid',
    find: `  const jid = normalizeJid(matched?.id || matched?.jid || clean)\n`,
    repl: `  const pnJid = normalizeJid(matched?.phoneNumber || '')\n  const jidFromJid = normalizeJid(matched?.jid || '')\n  const phoneJid = [pnJid, jidFromJid].find((x) => x && !x.endsWith('@lid')) || ''\n  const jid = phoneJid || normalizeJid(matched?.id || matched?.jid || clean)\n`
  },
  {
    label: 'ids list',
    find: `    [clean, matched?.id, matched?.jid, matched?.lid]\n`,
    repl: `    [clean, matched?.id, matched?.jid, matched?.lid, phoneJid]\n`
  },
  {
    label: 'owner check',
    find: `  const owners = new Set((cfg.owners || []).map((n) => String(n).replace(/\\D/g, '')))\n  const isOwner = owners.has(envelope.senderNumber)\n`,
    repl: `  const owners = new Set((cfg.owners || []).map((n) => String(n).replace(/\\D/g, '')))\n  let ownerCheckNumber = envelope.senderNumber\n  if (!owners.has(ownerCheckNumber) && String(envelope.sender || '').endsWith('@lid')) {\n    try {\n      let pn = ''\n      if (envelope.isGroup) {\n        const meta = envelope.groupMetadata || (await ensureGroupMetadata(sock, kernel, envelope.chat))\n        const parts = Array.isArray(meta?.participants) ? meta.participants : []\n        const senderLid = normalizeJid(envelope.sender)\n        const hit = parts.find((pt) => normalizeJid(pt.lid || '') === senderLid || normalizeJid(pt.id || '') === senderLid || normalizeJid(pt.jid || '') === senderLid)\n        pn = extractNumber(normalizeJid(hit?.phoneNumber || hit?.jid || ''))\n      }\n      if (!pn) {\n        const mapped = await sock?.signalRepository?.lidMapping?.getPNForLID?.(envelope.sender)\n        pn = extractNumber(normalizeJid(mapped || ''))\n      }\n      if (pn) ownerCheckNumber = pn\n      console.log('[owner] lid=' + envelope.sender + ' phone=' + (pn || '-') + ' owner=' + owners.has(ownerCheckNumber))\n    } catch (e) {\n      console.log('[owner] lookup failed: ' + ((e && e.message) || e))\n    }\n  }\n  const isOwner = owners.has(ownerCheckNumber)\n`
  }
]

for (const e of edits) {
  const n = s.split(e.find).length - 1
  if (n !== 1) {
    console.error('[owner] FAILED: ' + e.label + ' anchor occurrences=' + n)
    process.exit(1)
  }
  s = s.split(e.find).join(e.repl)
}

fs.writeFileSync(p, s)
console.log('[owner] LID resolved to phone for the owner check and for command targets')
