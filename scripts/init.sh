#!/usr/bin/env bash
# Turn this template into your plugin. Run once, right after "Use this template".
#
#   scripts/init.sh <PluginName> [--author "Your Name"] [--repo owner/repo] [--desc "One line"]
#
# <PluginName> must be a valid Perl package segment, e.g. MergeArtists.
# Replaces __NAME__, __LCNAME__, __UCNAME__, __UUID__, __AUTHOR__, __REPO__ and
# __DESCRIPTION__ in every file, renames __NAME__ directories, then deletes itself.
set -euo pipefail

cd "$(dirname "$0")/.."

name="${1:-}"
shift || true
if [[ ! "$name" =~ ^[A-Z][A-Za-z0-9]*$ ]]; then
	echo "usage: scripts/init.sh <PluginName> [--author NAME] [--repo owner/repo] [--desc TEXT]" >&2
	echo "PluginName must start with a capital letter and contain only letters and digits." >&2
	exit 1
fi

author="$(git config user.name 2>/dev/null || echo 'Your Name')"
repo="$(git remote get-url origin 2>/dev/null | sed -E 's#^(https://github.com/|git@github.com:)##; s#\.git$##' || true)"
desc="A Lyrion Music Server plugin."

while [[ $# -gt 0 ]]; do
	case "$1" in
		--author) author="$2"; shift 2 ;;
		--repo)   repo="$2";   shift 2 ;;
		--desc)   desc="$2";   shift 2 ;;
		*) echo "unknown option: $1" >&2; exit 1 ;;
	esac
done
repo="${repo:-owner/repo}"

lc="$(echo "$name" | tr '[:upper:]' '[:lower:]')"
uc="$(echo "$name" | tr '[:lower:]' '[:upper:]')"
uuid="$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid 2>/dev/null || python3 -c 'import uuid; print(uuid.uuid4())')"
uuid="$(echo "$uuid" | tr '[:upper:]' '[:lower:]')"

# Escape for use as a sed replacement.
esc() { printf '%s' "$1" | sed -e 's/[\/&|]/\\&/g'; }

files=$(git ls-files 2>/dev/null || find . -type f -not -path './.git/*')
for f in $files; do
	[[ -f "$f" ]] || continue
	[[ "$f" == "scripts/init.sh" || "$f" == "LICENSE" ]] && continue
	grep -Iq . "$f" 2>/dev/null || continue   # skip binary files
	grep -q '__[A-Z]*__' "$f" || continue
	sed -i.bak \
		-e "s|__UCNAME__|$(esc "$uc")|g" \
		-e "s|__LCNAME__|$(esc "$lc")|g" \
		-e "s|__NAME__|$(esc "$name")|g" \
		-e "s|__UUID__|$(esc "$uuid")|g" \
		-e "s|__AUTHOR__|$(esc "$author")|g" \
		-e "s|__REPO__|$(esc "$repo")|g" \
		-e "s|__DESCRIPTION__|$(esc "$desc")|g" \
		"$f"
	rm -f "$f.bak"
done

# Rename directories named __NAME__ (deepest first).
find . -depth -type d -name '__NAME__' -not -path './.git/*' | while read -r d; do
	mv "$d" "$(dirname "$d")/$name"
done

rm -f scripts/init.sh

echo "Initialised plugin $name (Plugins::$name, prefs plugin.$lc, id $uuid)."
echo "Next: edit README.md, then run scripts/check.sh and scripts/dev-server.sh."
