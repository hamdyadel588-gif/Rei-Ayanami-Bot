FROM node:24-bookworm-slim

RUN apt-get update \
 && apt-get install -y --no-install-recommends ffmpeg git ca-certificates \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app

RUN git clone https://github.com/youssf354/Rei-Ayanami-Bot.git . \
 && git checkout 0394a7921b4802c602334474ce476d4c72ad3eb1 \
 && rm -rf .git

# Default anti-delete and anti-badwords ON in every chat. The image is built from upstream, not from
# this fork's own magi/database.js, so the defaults are applied here. Fails loudly if the anchor is
# missing or the defaults are already there.
RUN node -e "const fs=require('fs');const p='magi/database.js';const f='    adminOnly: false,\n';const add='    antidelete: true,\n    antibadwords: true,\n';let s=fs.readFileSync(p,'utf8');const n=s.split(f).length-1;if(n!==1){console.error('[dbpatch] FAILED: anchor occurrences='+n+' in '+p);process.exit(1)}if(s.includes('antidelete: true')){console.error('[dbpatch] FAILED: defaults already present');process.exit(1)}fs.writeFileSync(p,s.split(f).join(f+add));console.log('[dbpatch] defaults: antidelete + antibadwords on')"

RUN git clone --depth 1 https://github.com/hamdyadel07/rei-ayanami-deploy /tmp/dep \
 && cp -r /tmp/dep/profile /app/profile \
 && cp /tmp/dep/welcome_natasha.png /app/image/welcome_natasha.png \
 && cp /tmp/dep/patch.mjs /app/patch.mjs \
 && rm -rf /tmp/dep

RUN node /app/patch.mjs
# Extra reply-card photos (photo-19..30) uploaded by the user. patch.mjs builds rotateThumbs with
# photo-1..18; these files are copied into the same profile folder and appended after photo-18.
# Fails loudly if a photo is missing from the image, the anchor is missing, or the photos are
# already in the list.
COPY profile-extra/ /app/profile/
RUN node -e "const fs=require('fs');const miss=[];for(let i=19;i<=36;i++){if(!fs.existsSync('profile/photo-'+i+'.jpg')) miss.push(i)}if(miss.length){console.error('[ppatch] FAILED: missing profile/photo-*.jpg for '+miss.join(','));process.exit(1)}const p='config.js';let s=fs.readFileSync(p,'utf8');if(s.includes('photo-19.jpg')){console.error('[ppatch] FAILED: photo-19 already in config.js');process.exit(1)}const f=\"        './profile/photo-18.jpg'\n      ]\";const add=[19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,36].map(i=>\"        './profile/photo-\"+i+\".jpg'\").join(',\n');const t=\"        './profile/photo-18.jpg',\n\"+add+\"\n      ]\";const n=s.split(f).length-1;if(n!==1){console.error('[ppatch] FAILED: anchor occurrences='+n+' for photo-18 tail');process.exit(1)}fs.writeFileSync(p,s.split(f).join(t));console.log('[ppatch] rotateThumbs now photo-1..33 + 36')"
# Command images: the mute, warn and kick replies carry their own picture from /app/profile, and the
# command's picture wins over the rotating reply-card photo. Fails loudly if a picture is missing, an
# anchor is not found exactly once, or the patch is already applied.
RUN node -e "const fs=require('fs');const miss=['profile/mute.jpg','profile/kick-1.jpg','profile/kick-2.jpg','profile/warn-4.jpg','profile/warn-1.jpg','profile/warn-2.jpg','profile/warn-3.jpg'].filter(f=>!fs.existsSync(f));if(miss.length){console.error('[ipatch] FAILED: missing '+miss.join(','));process.exit(1)}const edits=[{p:'magi/socket.js',f:\"        const rawThumb = thumbSource || options.imageSource\",t:\"        const picked = Array.isArray(options.imageSource)\n          ? options.imageSource[(globalThis.__cmdImageIdx = (Number(globalThis.__cmdImageIdx ?? -1) + 1) % options.imageSource.length)]\n          : options.imageSource\n        const rawThumb = picked || thumbSource\",m:\"__cmdImageIdx\"},{p:'units/group/mute.js',f:\"    await ctx.reply(ctx.t('muted', { num: target.number }), { mentions: [target.jid] })\",t:\"    await ctx.reply(ctx.t('muted', { num: target.number }), { mentions: [target.jid], imageSource: './profile/mute.jpg' })\",m:\"imageSource: './profile/mute.jpg'\"},{p:'units/group/warn.js',f:\"      { mentions: [target.jid] }\n    )\",t:\"      { mentions: [target.jid], imageSource: ['./profile/warn-1.jpg', './profile/warn-2.jpg', './profile/warn-3.jpg', './profile/warn-4.jpg'] }\n    )\",m:\"warn-1.jpg\"},{p:'units/group/kick.js',f:\"    await ctx.reply(ctx.t('done', { num: target.number }), { mentions: [target.jid] })\",t:\"    await ctx.reply(ctx.t('done', { num: target.number }), { mentions: [target.jid], imageSource: ['./profile/kick-1.jpg', './profile/kick-2.jpg'] })\",m:\"imageSource: ['./profile/kick-1.jpg', './profile/kick-2.jpg']\"}];for(const e of edits){let s=fs.readFileSync(e.p,'utf8');if(s.includes(e.m)){console.error('[ipatch] FAILED: '+e.p+' already has '+e.m);process.exit(1)}const n=s.split(e.f).length-1;if(n!==1){console.error('[ipatch] FAILED: anchor occurrences='+n+' in '+e.p);process.exit(1)}fs.writeFileSync(e.p,s.split(e.f).join(e.t))}console.log('[ipatch] command images wired: mute, kick, warn rotates 3')"
# A session WhatsApp rejected must not come back on the next boot: when the bot clears the local
# session after a logout, drop the KV copy too. Fails loudly if the anchor is missing or already patched.
RUN node -e "const fs=require('fs');const p='index.js';const f=\"      try { this.mainAuthStore.deleteAuthSession(MAIN_SESSION_ID) } catch {}\";const t=\"      try { this.mainAuthStore.deleteAuthSession(MAIN_SESSION_ID) } catch {}\n      clearRemote().catch(() => {})\";let s=fs.readFileSync(p,'utf8');if(s.includes('clearRemote()')){console.error('[lpatch] FAILED: already patched');process.exit(1)}const n=s.split(f).length-1;if(n!==1){console.error('[lpatch] FAILED: anchor occurrences='+n+' for the logout branch');process.exit(1)}fs.writeFileSync(p,s.split(f).join(t));console.log('[lpatch] logout clears the KV copy')"
RUN git clone https://github.com/youssf354/Rei-Ayanami-Bot.git /tmp/up \
 && git -C /tmp/up checkout 0394a7921b4802c602334474ce476d4c72ad3eb1 \
 && cp /tmp/up/units/toggles/antidelete.js /app/units/toggles/antidelete.js \
 && cp /tmp/up/units/owner/extractor.js /app/units/owner/extractor.js \
 && rm -rf /tmp/up

# Enable the extractor's live message capture on sub-units (upstream guard blocks it),
# so reply-extraction can download view-once media instead of the flattened reply copy.
# Fails loudly if any guard line is missing or changed upstream.
RUN node -e 'const fs=require("fs");const p="units/owner/extractor.js";let s=fs.readFileSync(p,"utf8");const edits=[["if (!sock || isSubUnit || sock.isSubUnit || boundSockets.has(sock)) return","if (!sock || boundSockets.has(sock)) return"],["      if (ctx.isSubUnit || ctx.sock?.isSubUnit) return false\n      bindExtractorSocket(ctx.sock, false)","      bindExtractorSocket(ctx.sock)\n      captureRawMessage(ctx.raw)"],["    if (!isSub) {\n      bindExtractorSocket(ctx.sock, false)\n    }","    bindExtractorSocket(ctx.sock)"]];for(const [f,t] of edits){if(s.split(f).length!==2){console.error("[xpatch] FAILED: pattern not found exactly once: "+JSON.stringify(f));process.exit(1)}s=s.replace(f,t)}fs.writeFileSync(p,s);console.log("[xpatch] extractor live capture enabled for sub-units: "+edits.length+" guards removed")'
# Let the anti-delete reveal command work in any chat, not only groups (the dispatcher gates
# access.scope === 'group' to group chats). Only the unit's access scope changes; category stays 'group'.
# Fails loudly unless that exact line occurs once.
RUN node -e "const fs=require('fs');const p='units/toggles/antidelete.js';const f=\"scope: 'group',\", t=\"scope: 'all',\";let s=fs.readFileSync(p,'utf8');const n=s.split(f).length-1;if(n!==1){console.error('[apatch] FAILED: expected exactly 1 occurrence of '+JSON.stringify(f)+' in '+p+', found '+n);process.exit(1)}fs.writeFileSync(p,s.split(f).join(t));console.log('[apatch] antidelete scope -> all')"
# The reveal itself still bails outside groups; drop that guard so deleted DMs are handled too.
# Fails loudly unless that exact line occurs once.
RUN node -e "const fs=require('fs');const p='units/toggles/antidelete.js';const f=\"  if (!chat || !chat.endsWith('@g.us')) return true\", t='  if (!chat) return true';let s=fs.readFileSync(p,'utf8');const n=s.split(f).length-1;if(n!==1){console.error('[gpatch] FAILED: expected exactly 1 occurrence of '+JSON.stringify(f)+' in '+p+', found '+n);process.exit(1)}fs.writeFileSync(p,s.split(f).join(t));console.log('[gpatch] antidelete works outside groups')"
# In a private chat the dispatcher passes no chatData, so the toggle uses the chat's own record
# (handleAntiDelete reads the same one). Fails loudly unless both lines occur exactly once.
RUN node -e "const fs=require('fs');const p='units/toggles/antidelete.js';const edits=[[\"    const arg = String(ctx.args[0] || '').toLowerCase()\n    let next = !ctx.chatData.antidelete\",\"    const chatStore = ctx.chatData || ctx.db.getChat(ctx.chat)\n    const arg = String(ctx.args[0] || '').toLowerCase()\n    let next = !chatStore.antidelete\"],[\"    ctx.chatData.antidelete = next\",\"    chatStore.antidelete = next\"]];let s=fs.readFileSync(p,'utf8');for(const [f,t] of edits){if(s.split(f).length!==2){console.error('[spatch] FAILED: pattern not found exactly once: '+JSON.stringify(f));process.exit(1)}s=s.replace(f,t)}fs.writeFileSync(p,s);console.log('[spatch] antidelete toggle works in private chats')"

# If the member who deleted the message is a group admin or superadmin, stay completely silent:
# no group notice, no bot-DM notice, no forward. Matches the deleter across id/jid/lid/phoneNumber
# and phone numbers, and refreshes group metadata when the cache has no participants.
# Fails loudly if the anchor is missing or the patch is already applied.
RUN node -e "const fs=require('fs');const p='units/toggles/antidelete.js';let s=fs.readFileSync(p,'utf8');const f=Buffer.from('ICBjb25zdCBncm91cE1ldGEgPSBrZXJuZWwuY2FjaGVzPy5ncm91cHM/LmdldChjaGF0KQo=','base64').toString('utf8');const t=Buffer.from('ICBsZXQgZ3JvdXBNZXRhID0ga2VybmVsLmNhY2hlcz8uZ3JvdXBzPy5nZXQoY2hhdCkKICBpZiAoIUFycmF5LmlzQXJyYXkoZ3JvdXBNZXRhPy5wYXJ0aWNpcGFudHMpKSB7CiAgICBjb25zdCBmcmVzaCA9IGF3YWl0IHNvY2suZ3JvdXBNZXRhZGF0YShjaGF0KS5jYXRjaCgoKSA9PiBudWxsKQogICAgaWYgKGZyZXNoKSB7CiAgICAgIGdyb3VwTWV0YSA9IHsgLi4uKGdyb3VwTWV0YSB8fCB7fSksIC4uLmZyZXNoIH0KICAgICAga2VybmVsLmNhY2hlcz8uZ3JvdXBzPy5zZXQoY2hhdCwgZ3JvdXBNZXRhKQogICAgfQogIH0KICBjb25zdCB0b0lkcyA9IChqaWQpID0+IHsKICAgIGNvbnN0IG5vcm0gPSBub3JtYWxpemVKaWQoamlkKQogICAgY29uc3QgbnVtID0gZXh0cmFjdE51bWJlcihub3JtKQogICAgcmV0dXJuIFtub3JtLCBudW1dLmZpbHRlcihCb29sZWFuKQogIH0KICBjb25zdCBkZWxldGVySWRzID0gbmV3IFNldCgKICAgIFtkZWxldGVySmlkLCBub3JtYWxpemVKaWQocmF3LmtleT8ucGFydGljaXBhbnRBbHQgfHwgcmF3LnBhcnRpY2lwYW50QWx0IHx8ICcnKSwgY2FjaGVkLnNlbmRlcl0KICAgICAgLmZpbHRlcihCb29sZWFuKQogICAgICAuZmxhdE1hcCh0b0lkcykKICApCiAgY29uc3QgaXNBZG1pbkZsYWcgPSAocCkgPT4KICAgIHA/LmFkbWluID09PSAnYWRtaW4nIHx8IHA/LmFkbWluID09PSAnc3VwZXJhZG1pbicgfHwgcD8uYWRtaW4gPT09IHRydWUgfHwKICAgIHA/LmlzQWRtaW4gPT09IHRydWUgfHwgcD8uaXNTdXBlckFkbWluID09PSB0cnVlCiAgY29uc3QgcGFydGljaXBhbnRJZHMgPSAocCkgPT4KICAgIFtwPy5pZCwgcD8uamlkLCBwPy5saWQsIHA/LnBob25lTnVtYmVyLCBwPy5wYXJ0aWNpcGFudF0uZmlsdGVyKEJvb2xlYW4pLmZsYXRNYXAodG9JZHMpCiAgY29uc3QgcGFydGljaXBhbnRzID0gQXJyYXkuaXNBcnJheShncm91cE1ldGE/LnBhcnRpY2lwYW50cykgPyBncm91cE1ldGEucGFydGljaXBhbnRzIDogW10KICBjb25zdCBkZWxldGVySXNBZG1pbiA9IHBhcnRpY2lwYW50cy5zb21lKAogICAgKHApID0+IGlzQWRtaW5GbGFnKHApICYmIHBhcnRpY2lwYW50SWRzKHApLnNvbWUoKGlkKSA9PiBkZWxldGVySWRzLmhhcyhpZCkpCiAgKQogIGNvbnNvbGUubG9nKAogICAgJ1thbnRpZGVsZXRlXSBjaGF0PScgKyBjaGF0ICsgJyBkZWxldGVyPScgKyBkZWxldGVySmlkICsgJyBzZW5kZXI9JyArIHNlbmRlckppZCArCiAgICAnIHBhcnRpY2lwYW50cz0nICsgcGFydGljaXBhbnRzLmxlbmd0aCArICcgYWRtaW49JyArIGRlbGV0ZXJJc0FkbWluCiAgKQogIGlmIChkZWxldGVySXNBZG1pbikgcmV0dXJuIHRydWUK','base64').toString('utf8');const n=s.split(f).length-1;if(n!==1){console.error('[adpatch] FAILED: anchor occurrences='+n+' in '+p);process.exit(1)}if(s.includes('deleterIsAdmin')){console.error('[adpatch] FAILED: already patched');process.exit(1)}fs.writeFileSync(p,s.split(f).join(t));console.log('[adpatch] admin deleter is silent')"

# Log every message that reaches the dispatcher, main unit included (his patch only logs [SUB-DBG] on sub-units).
# Fails loudly if the anchor line is missing or the [IN] log is already there.
RUN node -e "const fs=require('fs');const p='magi/dispatcher.js';const anchor='  const envelope = sock.wrapMessage(effectiveRaw)';const add=\"\n  console.log('[IN] type=' + envelope.type + ' chat=' + envelope.chat + ' fromMe=' + envelope.fromMe + ' bot=' + envelope.isBotMessage + ' len=' + String(envelope.text || '').length)\";let s=fs.readFileSync(p,'utf8');const n=s.split(anchor).length-1;const dup=s.includes('[IN] type=');if(n!==1||dup){console.error('[dapatch] FAILED: anchor occurrences='+n+', existing [IN] log='+dup+' in '+p);process.exit(1)}fs.writeFileSync(p,s.replace(anchor,anchor+add));console.log('[dapatch] dispatcher inbound log added')"

# Log the shape of every message the socket's messages.upsert handler receives, so we can see whether
# WhatsApp delivers media at all (the dispatcher [IN] log sits downstream of this point). Diagnostic only:
# no behaviour changes. Fails loudly if the anchor is missing or the [UP] log is already present.
RUN node -e "const fs=require('fs');const p='index.js';const anchor=\"if (packet.type !== 'notify') return\";const add=\"\n      console.log('[UP] n=' + (packet.messages||[]).length + ' ' + (packet.messages||[]).map(m => Object.keys(m?.message||{}).join('+') + ':fromMe=' + (m?.key?.fromMe===true)).join(' | '))\";let s=fs.readFileSync(p,'utf8');const n=s.split(anchor).length-1;const dup=s.includes('[UP] n=');if(n!==1||dup){console.error('[upatch] FAILED: anchor occurrences='+n+', existing [UP] log='+dup+' in '+p);process.exit(1)}fs.writeFileSync(p,s.replace(anchor,anchor+add));console.log('[upatch] socket upsert log added in '+p)"
# Same line inside the sub-unit socket's messages.upsert handler. The anchor is unique in that file too.
RUN node -e "const fs=require('fs');const p='magi/subunits.js';const anchor=\"if (packet.type !== 'notify') return\";const add=\"\n    console.log('[UP] n=' + (packet.messages||[]).length + ' ' + (packet.messages||[]).map(m => Object.keys(m?.message||{}).join('+') + ':fromMe=' + (m?.key?.fromMe===true)).join(' | '))\";let s=fs.readFileSync(p,'utf8');const n=s.split(anchor).length-1;const dup=s.includes('[UP] n=');if(n!==1||dup){console.error('[usub] FAILED: anchor occurrences='+n+', existing [UP] log='+dup+' in '+p);process.exit(1)}fs.writeFileSync(p,s.replace(anchor,anchor+add));console.log('[usub] socket upsert log added in '+p)"

RUN node -e "const fs=require('fs');let c=fs.readFileSync('config.js','utf8');c=c.replace(/owners:\s*\[[^\]]*\]/,\"owners: [\n    '201550516091',\n    '201104204719',\n    '380960441056'\n  ]\");fs.writeFileSync('config.js',c);console.log('[extra] owners -> '+c.match(/owners:\s*\[[^\]]*\]/)[0].replace(/\s+/g,' '))"
# WhatsApp may withhold view-once media from a linked device that identifies itself with an unknown browser name.
# Set the device identity to a standard browser so view-once images can arrive. Regex-matched: his patch rewrites this array too.
RUN node -e "const fs=require('fs');let s=fs.readFileSync('config.js','utf8');const re=/browser:\s*\[[^\]]*\]/;if(!re.test(s)){console.error('[bpatch] FAILED: browser array not found');process.exit(1)}s=s.replace(re,\"browser: ['Ubuntu', 'Chrome', '120.0.0']\");fs.writeFileSync('config.js',s);console.log('[bpatch] browser -> ' + (s.match(re)||[''])[0])"

# Session persistence: the WhatsApp auth DB (sessions/main/main.db) is saved to Cloudflare KV and
# restored at boot, so a deploy or a restart resumes the same session instead of asking for a new
# pairing. The file comes from this fork because the image is built from upstream. Fails loudly if
# the copy, the syntax check, or any index.js anchor is wrong.
RUN git clone --depth 1 https://github.com/hamdyadel588-gif/Rei-Ayanami-Bot.git /tmp/fork \
 && cp /tmp/fork/magi/sessionSync.js /app/magi/sessionSync.js \
 && rm -rf /tmp/fork \
 && node --check magi/sessionSync.js \
 && node -e "const fs=require('fs');const p='index.js';let s=fs.readFileSync(p,'utf8');if(s.includes('sessionSync.js')){console.error('[ssync] FAILED: index.js already patched');process.exit(1)}const edits=[[\"import { createAuthStore, initAuthStore } from './magi/authStore.js'\",\"import { createAuthStore, initAuthStore } from './magi/authStore.js'\nimport { restoreSession, startAutoSave, saveNow, clearRemote } from './magi/sessionSync.js'\"],[\"    this.mainAuthStore = createAuthStore(path.join(this.paths.session, 'main.db'))\",\"    this.sessionSyncReady = await restoreSession(this.paths.session)\n    this.mainAuthStore = createAuthStore(path.join(this.paths.session, 'main.db'))\"],[\"    this.#authPlan = await this.#resolveAuthPlan()\n    await this.#openSocket()\",\"    this.#authPlan = await this.#resolveAuthPlan()\n    await this.#openSocket()\n    if (this.sessionSyncReady) startAutoSave(this.mainAuthStore)\"],[\"      await this.#snapshotCredentials()\n      this.mainAuthStore?.close?.()\",\"      await this.#snapshotCredentials()\n      await saveNow(this.mainAuthStore)\n      this.mainAuthStore?.close?.()\"],[\"      await this.#snapshotCredentials()\n      await this.#sendBootReport(this.#socket, selfNumber)\",\"      await this.#snapshotCredentials()\n      await saveNow(this.mainAuthStore)\n      await this.#sendBootReport(this.#socket, selfNumber)\"]];for(const [f,t] of edits){const n=s.split(f).length-1;if(n!==1){console.error('[ssync] FAILED: anchor occurrences='+n+' for '+JSON.stringify(f));process.exit(1)}s=s.split(f).join(t)}fs.writeFileSync(p,s);console.log('[ssync] index.js patched: restore before auth store, auto-save after socket, save on pairing and shutdown')"

RUN npm install --omit=dev --no-audit --no-fund

ENV NODE_ENV=production

CMD ["node", "index.js"]
