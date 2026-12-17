#!/bin/sh
# Run prettier --check on each changed JSON file.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=gate-lib.sh
. "$script_dir/gate-lib.sh"

gate_start json JSON "$@"
changed_matching '*.json' '*.jsonc' >"$gate_tmp/files"
[ -s "$gate_tmp/files" ] || gate_finish

if ! prettier_bin="$(resolve_tool "$repo_root" prettier)"; then
	unverified "prettier is not installed, so no JSON file was checked"
	gate_finish
fi

set --
while IFS= read -r file_path; do
	set -- "$@" "$file_path"
done <"$gate_tmp/files"

prettier_rc=0
prettier_output="$(cd "$repo_root" && "$prettier_bin" --check -- "$@" 2>&1)" || prettier_rc=$?
# prettier exits 2 for a parse error and for its own failure, so the output carries the difference
[ "$prettier_rc" -eq 0 ] || finding "$prettier_output"

gate_finish
