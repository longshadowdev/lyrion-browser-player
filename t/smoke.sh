#!/usr/bin/env bash
# Plugin-specific smoke checks, run by scripts/smoke-test.sh against a live dev
# server (LMS_HTTP is set, scripts/ is on PATH). Exit non-zero to fail.
# Replace this example with checks for your plugin's behaviour.
set -euo pipefail

greeting="$(lms.sh pref plugin.__LCNAME__:greeting '?' | perl -MJSON::PP -e 'local $/; print JSON::PP->new->decode(<STDIN>)->{_p2} // ""')"

if [[ "$greeting" == "Hello" ]]; then
	echo "ok   default greeting pref is set"
else
	echo "FAIL expected greeting pref 'Hello', got '$greeting'"
	exit 1
fi
