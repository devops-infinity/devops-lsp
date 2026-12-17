#!/bin/sh
# PostToolUse hook: report a prettier --check failure on the edited YAML file; never modify it.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=hook-lib.sh
. "$script_dir/hook-lib.sh"

lint_on_edit_enabled || exit 0
read_hook_input

case "$file_path" in
*.yaml | *.yml) prettier_check_hook YAML ;;
esac
