#!/bin/sh
# Type check each project that holds a changed TS/JS file, then run eslint on those files.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=gate-lib.sh
. "$script_dir/gate-lib.sh"

gate_start ts type-check "$@"
changed_matching '*.ts' '*.tsx' '*.mts' '*.cts' '*.js' '*.jsx' '*.mjs' '*.cjs' >"$gate_tmp/files"
[ -s "$gate_tmp/files" ] || gate_finish

group_by_marker "$gate_tmp/files" tsconfig.json | cut -f1 | sort -u >"$gate_tmp/projects"
while IFS= read -r project_dir; do
	if ! tsc_bin="$(resolve_tool "$project_dir" tsc)"; then
		unverified "$project_dir: tsc is not installed"
		continue
	fi
	# a solution-style tsconfig checks nothing without build mode and still exits 0
	if grep -q '"references"' "$project_dir/tsconfig.json"; then
		set -- -b --noEmit --pretty false
	else
		set -- --noEmit --pretty false -p tsconfig.json
	fi
	tsc_rc=0
	tsc_output="$(cd "$project_dir" && "$tsc_bin" "$@" </dev/null 2>&1)" || tsc_rc=$?
	[ "$tsc_rc" -eq 0 ] || finding "$project_dir: tsc exited $tsc_rc${newline}$tsc_output"
done <"$gate_tmp/projects"

group_by_marker "$gate_tmp/files" eslint.config.js eslint.config.mjs eslint.config.cjs eslint.config.ts eslint.config.mts eslint.config.cts >"$gate_tmp/lintable"
cut -f1 "$gate_tmp/lintable" | sort -u >"$gate_tmp/lint-roots"
tab="$(printf '\t')"
while IFS= read -r lint_root; do
	if ! eslint_bin="$(resolve_tool "$lint_root" eslint)"; then
		unverified "$lint_root: eslint is configured but not installed"
		continue
	fi
	set --
	while IFS="$tab" read -r file_root file_path; do
		if [ "$file_root" = "$lint_root" ]; then
			set -- "$@" "$file_path"
		fi
	done <"$gate_tmp/lintable"
	eslint_rc=0
	eslint_output="$(cd "$lint_root" && "$eslint_bin" -- "$@" </dev/null 2>&1)" || eslint_rc=$?
	case "$eslint_rc" in
	0) ;;
	1) finding "$eslint_output" ;;
	*) unverified "$lint_root: eslint could not run (exit $eslint_rc): $eslint_output" ;;
	esac
done <"$gate_tmp/lint-roots"

gate_finish
