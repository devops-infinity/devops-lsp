#!/bin/sh
# PostToolUse hook: report shellcheck findings on the edited shell file; never modify it.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=hook-lib.sh
. "$script_dir/hook-lib.sh"

lint_on_edit_enabled || exit 0
read_hook_input

case "$file_path" in
*.sh | *.bash | *.bats) ;;
*) exit 0 ;;
esac

require_tool shellcheck

# no --severity: it empties the comment list and exits 0, which looks like a clean run
shellcheck_rc=0
shellcheck_json="$(shellcheck --format=json1 --exclude=SC1091 -- "$file_path" 2>/dev/null)" || shellcheck_rc=$?

case "$shellcheck_rc" in
0) exit 0 ;;
1) ;;
*)
	report_context "devops-lsp: shellcheck could not scan ${file_path} (exit ${shellcheck_rc}), so the check did not happen. Treat this as unverified, not clean."
	exit 0
	;;
esac

findings="$(printf '%s' "$shellcheck_json" |
	jq -r '.comments[]
	| select(.level != "style")
	| "\(.file):\(.line):\(.column): \(.level) SC\(.code) \(.message | gsub("[\\n\\r]+"; " "))"')"
[ -n "$findings" ] || exit 0

report_context "devops-lsp: shellcheck reports findings on ${file_path}. Nothing is fixed automatically; fix them yourself:${newline}${findings}"
