#!/usr/bin/env bash
# Plugin-specific smoke checks, run by scripts/smoke-test.sh against a live dev
# server (LMS_HTTP and LMS_STATE are set, scripts/ is on PATH). Exit non-zero to fail.
#
# Material can't be installed here, so t/fake-material stands in for it. The
# server is restarted twice with it: as Material < 6.5.1 (no registerPluginJS:
# the plugin falls back to a block in custom.js) and as current Material
# (registerPluginJS: the block is removed again).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
base="http://localhost:${LMS_HTTP:-9000}"
customjs="$LMS_STATE/prefs/material-skin/custom.js"
mine='// my own customisation'
fail=0

ok()   { echo "ok   $*"; }
bad()  { echo "FAIL $*"; fail=1; }

# The API rejects requests without a valid player id.
code="$(curl -s -o /dev/null -w '%{http_code}' -X POST -d '{"op":"hello","id":"nope","tab":"x"}' "$base/browserplayer/api")"
[[ "$code" == 400 ]] && ok "API rejects a bad player id" || bad "API returned $code for a bad player id"

# No Material installed: nothing is written to its custom.js.
[[ ! -e "$customjs" ]] && ok "without Material, custom.js is left alone" || bad "custom.js written without Material"

# Some existing user customisation that must survive.
mkdir -p "$(dirname "$customjs")"
echo "$mine" > "$customjs"

ln -sfn "$here/fake-material" "$LMS_STATE/cache/InstalledPlugins/Plugins/MaterialSkin"

have_playwright=0
if command -v node >/dev/null && node -e "require('playwright')" 2>/dev/null; then
	have_playwright=1
fi

for mode in old api; do
	echo "== Material $([[ $mode == old ]] && echo '< 6.5.1 (custom.js)' || echo '6.5.1+ (registerPluginJS)')"
	dev-server.sh stop >/dev/null
	FAKE_MATERIAL_MODE=$mode dev-server.sh start >/dev/null

	page="$(curl -sf "$base/material/")"
	location="$(curl -s -o /dev/null -w '%{redirect_url}' "$base/browserplayer")"
	[[ "$location" == "$base/material/?browserplayer" ]] && ok "/browserplayer redirects to Material" || bad "/browserplayer redirects to '$location'"
	grep -qxF "$mine" "$customjs" && ok "user's custom.js content kept" || bad "user's custom.js content lost"

	if [[ $mode == old ]]; then
		[[ "$(grep -c '>>> Browser Player plugin' "$customjs")" == 1 ]] && ok "custom.js has the player block once" || bad "custom.js block missing or duplicated"
		src="$(sed -n 's/.*s.src = "\(.*\)";/\1/p' "$customjs")"
	else
		! grep -q 'Browser Player plugin' "$customjs" && ok "custom.js block removed when the API is available" || bad "custom.js block still there"
		src="$(echo "$page" | sed -n 's/.*<script src="\(plugins\/BrowserPlayer[^"]*\)".*/\1/p')"
		[[ -n "$src" ]] && ok "Material page loads $src" || bad "Material page doesn't load player.js"
		src="/material/$src"
	fi
	if curl -sf "$base$src" | grep -q '/browserplayer/api'; then
		ok "player.js is served at $src"
	else
		bad "player.js not served at $src"
	fi

	if [[ $have_playwright == 1 ]]; then
		node "$here/browser-test.js" || fail=1
	fi
done

[[ $have_playwright == 1 ]] || echo "skip browser test: node with Playwright not found (npm i playwright && npx playwright install chromium)"

exit $fail
