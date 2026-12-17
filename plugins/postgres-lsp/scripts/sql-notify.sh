#!/bin/sh
# PostToolUse hook: report postgres-language-server findings on the edited SQL file; never modify it.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=hook-lib.sh
. "$script_dir/hook-lib.sh"

lint_on_edit_enabled || exit 0
read_hook_input

case "$file_path" in
*.sql) ;;
*) exit 0 ;;
esac

require_tool postgres-language-server

check_rc=0
# without --disable-db the check connects to 127.0.0.1:5432 even when the project asked for nothing
check_output="$(cd "$(repo_root_of "$file_dir")" && postgres-language-server check --disable-db --colors=off "$file_path" </dev/null 2>&1)" || check_rc=$?

if [ "$check_rc" -ne 0 ] || printf '%s' "$check_output" | grep -q 'lint/'; then
	report_context "devops-lsp: postgres-language-server reports on ${file_path}. Nothing is fixed automatically; fix it yourself:${newline}${check_output}"
fi
