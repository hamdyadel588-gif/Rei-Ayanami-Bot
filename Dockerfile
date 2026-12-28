FROM node:24-bookworm-slim

RUN apt-get update \
 && apt-get install -y --no-install-recommends ffmpeg git ca-certificates \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app

RUN git clone https://github.com/youssf354/Rei-Ayanami-Bot.git . \
 && git checkout 0394a7921b4802c602334474ce476d4c72ad3eb1 \
 && rm -rf .git

RUN git clone --depth 1 https://github.com/hamdyadel07/rei-ayanami-deploy /tmp/dep \
 && cp -r /tmp/dep/profile /app/profile \
 && cp /tmp/dep/welcome_natasha.png /app/image/welcome_natasha.png \
 && cp /tmp/dep/patch.mjs /app/patch.mjs \
 && rm -rf /tmp/dep

RUN node /app/patch.mjs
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

RUN npm install --omit=dev --no-audit --no-fund

ENV NODE_ENV=production

CMD ["node", "index.js"]
