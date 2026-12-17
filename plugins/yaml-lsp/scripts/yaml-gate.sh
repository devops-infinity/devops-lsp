#!/bin/sh
# Run yamllint and prettier --check on each changed YAML file.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=gate-lib.sh
. "$script_dir/gate-lib.sh"

gate_start yaml YAML "$@"
changed_matching '*.yaml' '*.yml' >"$gate_tmp/files"
[ -s "$gate_tmp/files" ] || gate_finish

set --
while IFS= read -r file_path; do
	set -- "$@" "$file_path"
done <"$gate_tmp/files"

# Prettier writes one comment space and no document start, which the stock yamllint rules reject
default_config='{extends: default, rules: {braces: {min-spaces-inside: 0, max-spaces-inside: 1}, comments: {min-spaces-from-content: 1}, comments-indentation: disable, document-start: disable, line-length: {max: 160}, octal-values: {forbid-implicit-octal: true, forbid-explicit-octal: true}}}'

if yamllint_bin="$(resolve_tool "$repo_root" yamllint)"; then
	has_config=""
	for config_name in .yamllint .yamllint.yaml .yamllint.yml; do
		[ ! -f "$repo_root/$config_name" ] || has_config=1
	done
	yamllint_rc=0
	if [ -n "$has_config" ]; then
		yamllint_output="$(cd "$repo_root" && "$yamllint_bin" -- "$@" 2>&1)" || yamllint_rc=$?
	else
		yamllint_output="$(cd "$repo_root" && "$yamllint_bin" -d "$default_config" -- "$@" 2>&1)" || yamllint_rc=$?
	fi
	case "$yamllint_rc" in
	0) [ -z "$yamllint_output" ] || note "yamllint warnings, which do not block:${newline}${yamllint_output}" ;;
	1) finding "$yamllint_output" ;;
	*) unverified "yamllint exited $yamllint_rc, so the lint did not run: $yamllint_output" ;;
	esac
else
	unverified "yamllint is not installed, so the YAML lint did not run"
fi

if prettier_bin="$(resolve_tool "$repo_root" prettier)"; then
	prettier_rc=0
	prettier_output="$(cd "$repo_root" && "$prettier_bin" --check -- "$@" 2>&1)" || prettier_rc=$?
	[ "$prettier_rc" -eq 0 ] || finding "$prettier_output"
else
	unverified "prettier is not installed, so the format check did not run"
fi

gate_finish
