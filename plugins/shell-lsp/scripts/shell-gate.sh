#!/bin/sh
# Run shellcheck on each changed shell file, matched by extension or shebang.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=gate-lib.sh
. "$script_dir/gate-lib.sh"

gate_start shell shell "$@"

set --
while IFS= read -r file_path; do
	case "${file_path##*/}" in
	*.sh | *.bash | *.bats) set -- "$@" "$file_path" ;;
	*.*) ;;
	*)
		# [[:space:]] rather than a space: a CRLF shebang line ends with a carriage return
		if head -n 1 "$file_path" 2>/dev/null | grep -qE '^#!.*[/ ](bash|sh|dash|ksh|ash)([[:space:]]|$)'; then
			set -- "$@" "$file_path"
		fi
		;;
	esac
done <"$gate_tmp/changed"
[ "$#" -gt 0 ] || gate_finish

if ! command -v shellcheck >/dev/null 2>&1; then
	unverified "shellcheck is not on PATH, so no shell file was scanned"
	gate_finish
fi

# no --severity: it empties the comment list and exits 0, which looks like a clean run
shellcheck_rc=0
shellcheck_json="$(shellcheck --format=json1 --exclude=SC1091 -- "$@" 2>/dev/null)" || shellcheck_rc=$?

if [ "$shellcheck_rc" -ge 2 ]; then
	unverified "shellcheck exited $shellcheck_rc and did not scan the files (2 = unreadable file, 3 = bad call, 4 = bad option)"
	gate_finish
fi

blocking="$(printf '%s' "$shellcheck_json" | jq -r '
	.comments[]
	| select(.level != "style")
	| "\(.file):\(.line):\(.column): \(.level) SC\(.code) \(.message | gsub("[\\n\\r]+"; " "))"
')"
[ -z "$blocking" ] || finding "$blocking"

style_count="$(printf '%s' "$shellcheck_json" | jq '[.comments[] | select(.level == "style")] | length')"
[ "$style_count" -eq 0 ] || note "There are also $style_count style-level suggestion(s), which do not block."

gate_finish
