#!/bin/sh
# PostToolUse hook: report ruff findings on the edited Python file; never modify it.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=hook-lib.sh
. "$script_dir/hook-lib.sh"
# shellcheck source=ruff-root.sh
. "$script_dir/ruff-root.sh"

lint_on_edit_enabled || exit 0
read_hook_input

case "$file_path" in
*.py | *.pyi) ;;
*) exit 0 ;;
esac

ruff_root="$(ruff_root_of "$file_dir")" || exit 0
require_tool ruff

ruff_rc=0
ruff_output="$(cd "$ruff_root" && ruff check --quiet --no-cache --output-format concise "$file_path" 2>&1)" || ruff_rc=$?

case "$ruff_rc" in
0) ;;
1) report_context "devops-lsp: ruff reports findings on ${file_path}. Nothing is fixed automatically; fix them yourself:${newline}${ruff_output}" ;;
*) report_context "devops-lsp: ruff could not run on ${file_path} (exit ${ruff_rc}). This is a tool or config problem, not a lint finding:${newline}${ruff_output}" ;;
esac
