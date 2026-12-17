#!/bin/sh
# PostToolUse hook: report eslint findings on the edited TS/JS file; never modify it.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=hook-lib.sh
. "$script_dir/hook-lib.sh"

lint_on_edit_enabled || exit 0
read_hook_input

case "$file_path" in
*.ts | *.tsx | *.mts | *.cts | *.js | *.jsx | *.mjs | *.cjs) ;;
*) exit 0 ;;
esac

lint_root="$(find_up "$file_dir" eslint.config.js eslint.config.mjs eslint.config.cjs eslint.config.ts eslint.config.mts eslint.config.cts)" || exit 0
eslint_bin="$(resolve_tool "$lint_root" eslint)" || report_missing_once eslint

eslint_rc=0
eslint_output="$(cd "$lint_root" && "$eslint_bin" -- "$file_path" </dev/null 2>&1)" || eslint_rc=$?

case "$eslint_rc" in
0) ;;
1) report_context "devops-lsp: eslint reports findings on ${file_path}. Nothing is fixed automatically; fix them yourself:${newline}${eslint_output}" ;;
*) report_context "devops-lsp: eslint could not run on ${file_path} (exit ${eslint_rc}). This is a tool or config problem, not a lint finding:${newline}${eslint_output}" ;;
esac
