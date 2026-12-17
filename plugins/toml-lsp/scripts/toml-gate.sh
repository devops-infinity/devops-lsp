#!/bin/sh
# Lint each changed TOML file with tombi, and check formatting where the project configured tombi.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=gate-lib.sh
. "$script_dir/gate-lib.sh"

gate_start toml TOML "$@"
changed_matching '*.toml' >"$gate_tmp/files"
[ -s "$gate_tmp/files" ] || gate_finish

if ! tombi_bin="$(resolve_tool "$repo_root" tombi)"; then
	unverified "tombi is not installed, so no TOML file was checked"
	gate_finish
fi

set --
while IFS= read -r file_path; do
	set -- "$@" "$file_path"
done <"$gate_tmp/files"

lint_rc=0
lint_output="$(cd "$repo_root" && NO_COLOR=1 "$tombi_bin" lint -- "$@" </dev/null 2>&1)" || lint_rc=$?
[ "$lint_rc" -eq 0 ] || finding "$lint_output"

if [ -f "$repo_root/tombi.toml" ] || grep -q '^\[tool\.tombi' "$repo_root/pyproject.toml" 2>/dev/null; then
	format_rc=0
	format_output="$(cd "$repo_root" && NO_COLOR=1 "$tombi_bin" format --check -- "$@" </dev/null 2>&1)" || format_rc=$?
	[ "$format_rc" -eq 0 ] || finding "$format_output"
fi

gate_finish
