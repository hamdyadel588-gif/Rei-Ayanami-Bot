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

RUN node -e "const fs=require('fs');let c=fs.readFileSync('config.js','utf8');c=c.replace(/owners:\s*\[[^\]]*\]/,\"owners: [\n    '201550516091',\n    '201104204719',\n    '380960441056'\n  ]\");fs.writeFileSync('config.js',c);console.log('[extra] owners -> '+c.match(/owners:\s*\[[^\]]*\]/)[0].replace(/\s+/g,' '))"

RUN npm install --omit=dev --no-audit --no-fund

ENV NODE_ENV=production

CMD ["node", "index.js"]
