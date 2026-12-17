#!/bin/sh
# Run postgres-language-server check on each changed SQL file; errors block and warnings are listed.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=gate-lib.sh
. "$script_dir/gate-lib.sh"

gate_start sql SQL "$@"
changed_matching '*.sql' >"$gate_tmp/files"
[ -s "$gate_tmp/files" ] || gate_finish

if ! pgls_bin="$(resolve_tool "$repo_root" postgres-language-server)"; then
	unverified "postgres-language-server is not installed, so no SQL file was checked"
	gate_finish
fi

set -- check --colors=off
# only a project with its own config may reach a database; the default would connect to 127.0.0.1:5432
if [ ! -f "$repo_root/postgres-language-server.jsonc" ]; then
	set -- "$@" --disable-db
fi
while IFS= read -r file_path; do
	set -- "$@" "$file_path"
done <"$gate_tmp/files"

check_rc=0
check_output="$(cd "$repo_root" && "$pgls_bin" "$@" </dev/null 2>&1)" || check_rc=$?
if [ "$check_rc" -ne 0 ]; then
	finding "$check_output"
elif printf '%s' "$check_output" | grep -q 'lint/'; then
	note "Warnings, which do not block:${newline}${check_output}"
fi

gate_finish
