#!/usr/bin/env bash
# Plugin-specific smoke checks, run by scripts/smoke-test.sh against a live dev
# server (LMS_HTTP is set, scripts/ is on PATH). Exit non-zero to fail.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
base="http://localhost:${LMS_HTTP:-9000}"

# The player page and its script are served.
if curl -sf "$base/browserplayer" | grep -q 'player.js'; then
	echo "ok   /browserplayer serves the player page"
else
	echo "FAIL /browserplayer does not serve the player page"; exit 1
fi
if curl -sf "$base/plugins/BrowserPlayer/player.js" | grep -q '/browserplayer/api'; then
	echo "ok   player.js is served"
else
	echo "FAIL player.js is not served"; exit 1
fi

# The API rejects requests without a valid player id.
code="$(curl -s -o /dev/null -w '%{http_code}' -X POST -d '{"op":"hello","id":"nope","tab":"x"}' "$base/browserplayer/api")"
if [[ "$code" == 400 ]]; then
	echo "ok   API rejects a bad player id"
else
	echo "FAIL API returned $code for a bad player id"; exit 1
fi

# End-to-end playback in headless Chromium, when Playwright is available
# (set NODE_PATH to where it is installed if it isn't global).
if command -v node >/dev/null && node -e "require('playwright')" 2>/dev/null; then
	echo "== browser test"
	node "$here/browser-test.js"
else
	echo "skip browser test: node with Playwright not found (npm i playwright && npx playwright install chromium)"
fi
