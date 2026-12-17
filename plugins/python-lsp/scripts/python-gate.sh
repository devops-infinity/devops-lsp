#!/bin/sh
# Type check each project that holds a changed Python file, then run ruff where a project uses it.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=gate-lib.sh
. "$script_dir/gate-lib.sh"
# shellcheck source=ruff-root.sh
. "$script_dir/ruff-root.sh"

gate_start python Python "$@"
changed_matching '*.py' '*.pyi' >"$gate_tmp/files"
[ -s "$gate_tmp/files" ] || gate_finish

while IFS= read -r file_path; do
	find_up "$(dirname -- "$file_path")" pyproject.toml pyrightconfig.json setup.py setup.cfg ||
		printf '%s\n' "$repo_root"
done <"$gate_tmp/files" | sort -u >"$gate_tmp/projects"

venv_python_of() {
	for candidate in "$1/.venv/bin/python" "$1/venv/bin/python" "$1/.venv/Scripts/python.exe"; do
		if [ -x "$candidate" ]; then
			printf '%s\n' "$candidate"
			return 0
		fi
	done
	# an inherited VIRTUAL_ENV belongs to this project only when it lives under it
	case "${VIRTUAL_ENV:-}" in
	"$1"/*)
		[ -x "$VIRTUAL_ENV/bin/python" ] || return 1
		printf '%s\n' "$VIRTUAL_ENV/bin/python"
		;;
	*) return 1 ;;
	esac
}

if command -v basedpyright >/dev/null 2>&1; then
	while IFS= read -r project_dir; do
		set -- --outputjson
		if venv_python="$(venv_python_of "$project_dir")"; then
			set -- "$@" --pythonpath "$venv_python"
		fi
		pyright_rc=0
		pyright_json="$(cd "$project_dir" && basedpyright "$@" </dev/null 2>"$gate_tmp/stderr")" || pyright_rc=$?
		stderr_line="$(head -n 1 "$gate_tmp/stderr")"

		# basedpyright exits 4 with nothing on stdout, which reads as a clean project
		if [ "$pyright_rc" -ge 2 ] ||
			! printf '%s' "$pyright_json" | jq -e 'has("summary") and has("generalDiagnostics")' >/dev/null 2>&1; then
			unverified "$project_dir: basedpyright exited $pyright_rc without a usable report. $stderr_line"
			continue
		fi
		if grep -qE 'unrecognized setting|invalid "|could not be parsed' "$gate_tmp/stderr"; then
			unverified "$project_dir: the configuration was rejected, so other settings applied. $stderr_line"
		fi
		type_errors="$(printf '%s' "$pyright_json" | jq -r '
			.generalDiagnostics[]
			| select(.severity == "error")
			| "\(.file):\(.range.start.line + 1):\(.range.start.character + 1): \(.message | split("\n")[0])"
		')"
		[ -z "$type_errors" ] || finding "$type_errors"
	done <"$gate_tmp/projects"
else
	unverified "basedpyright is not on PATH, so no type check ran"
fi

tab="$(printf '\t')"
while IFS= read -r file_path; do
	if ruff_root="$(ruff_root_of "$(dirname -- "$file_path")")"; then
		printf '%s\t%s\n' "$ruff_root" "$file_path"
	fi
done <"$gate_tmp/files" | sort >"$gate_tmp/lintable"
cut -f1 "$gate_tmp/lintable" | sort -u >"$gate_tmp/lint-roots"

while IFS= read -r lint_root; do
	if ! command -v ruff >/dev/null 2>&1; then
		unverified "$lint_root: ruff is configured but not on PATH"
		continue
	fi
	set --
	while IFS="$tab" read -r file_root file_path; do
		if [ "$file_root" = "$lint_root" ]; then
			set -- "$@" "$file_path"
		fi
	done <"$gate_tmp/lintable"
	ruff_rc=0
	ruff_output="$(cd "$lint_root" && ruff check --quiet --no-cache --output-format concise -- "$@" 2>&1)" || ruff_rc=$?
	case "$ruff_rc" in
	0) ;;
	1) finding "$ruff_output" ;;
	*) unverified "$lint_root: ruff could not run (exit $ruff_rc): $ruff_output" ;;
	esac
done <"$gate_tmp/lint-roots"

gate_finish
