#!/bin/sh
# PostToolUse hook: report tombi lint findings on the edited TOML file; never modify it.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=hook-lib.sh
. "$script_dir/hook-lib.sh"

lint_on_edit_enabled || exit 0
read_hook_input

case "$file_path" in
*.toml) ;;
*) exit 0 ;;
esac

require_tool tombi

if ! tombi_output="$(cd "$file_dir" && NO_COLOR=1 tombi lint -- "$file_path" </dev/null 2>&1)"; then
	report_context "devops-lsp: tombi reports problems in ${file_path}. Nothing is fixed automatically; fix them yourself:${newline}${tombi_output}"
fi
