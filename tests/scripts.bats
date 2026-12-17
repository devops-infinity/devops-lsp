#!/usr/bin/env bats
# Hook and gate behavior: silence, reporting, exit status, and every bug fixed once.
# shellcheck disable=SC2016 # single quotes keep $1 for the inner shell

REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
WORK=""

setup() {
	WORK="$(cd "$(mktemp -d)" && pwd -P)"
	unset CLAUDE_PLUGIN_OPTION_LINT_ON_EDIT CLAUDE_PLUGIN_DATA
}

teardown() {
	[ -n "$WORK" ] && rm -rf "$WORK"
}

notify() {
	# notify <plugin> <name> <file> [extra-json]
	payload="{\"session_id\":\"s1\",\"tool_input\":{\"file_path\":\"$3\"}${4:-}}"
	run sh -c 'printf "%s" "$1" | "$2"' _ "$payload" "$REPO/plugins/$1/scripts/$2-notify.sh"
}

gate() {
	# gate <plugin> <name> [args] ; runs inside $WORK/repo
	plugin="$1" name="$2"
	shift 2
	run sh -c 'cd "$1" && shift && "$@" </dev/null' _ "$WORK/repo" "$REPO/plugins/$plugin/scripts/$name-gate.sh" "$@"
}

new_repo() {
	git init -q "$WORK/repo"
}

stub() {
	# stub <name> <body>
	mkdir -p "$WORK/bin"
	printf '#!/bin/sh\n%s\n' "$2" >"$WORK/bin/$1"
	chmod +x "$WORK/bin/$1"
}

path_without() {
	# a PATH holding only the basic tools, so the named checker is missing
	mkdir -p "$WORK/minimal"
	for tool in sh git jq mktemp rm cat sort tr cut head grep sed awk dirname printf; do
		ln -sf "$(command -v "$tool")" "$WORK/minimal/$tool"
	done
	printf '%s' "$WORK/minimal"
}

@test "every notify script stays silent on a non-matching file" {
	printf 'x\n' >"$WORK/plain.txt"
	export CLAUDE_PLUGIN_OPTION_LINT_ON_EDIT=true
	for script in "$REPO"/plugins/*-lsp/scripts/*-notify.sh; do
		run sh -c 'printf "%s" "$1" | "$2"' _ "{\"tool_input\":{\"file_path\":\"$WORK/plain.txt\"}}" "$script"
		[ "$status" -eq 0 ]
		[ -z "$output" ]
	done
}

@test "every notify script stays silent on invalid stdin" {
	export CLAUDE_PLUGIN_OPTION_LINT_ON_EDIT=true
	for script in "$REPO"/plugins/*-lsp/scripts/*-notify.sh; do
		run sh -c 'printf "not-json" | "$1"' _ "$script"
		[ "$status" -eq 0 ]
		[ -z "$output" ]
	done
}

@test "lint checks stay off until the option turns them on" {
	command -v shellcheck >/dev/null 2>&1 || skip "shellcheck not installed"
	printf '#!/bin/sh\necho $1\n' >"$WORK/bad.sh"
	notify shell-lsp shell "$WORK/bad.sh"
	[ "$status" -eq 0 ]
	[ -z "$output" ]
}

@test "shell-notify reports findings when lint on edit is enabled" {
	command -v shellcheck >/dev/null 2>&1 || skip "shellcheck not installed"
	export CLAUDE_PLUGIN_OPTION_LINT_ON_EDIT=true
	printf '#!/bin/sh\necho $1\n' >"$WORK/bad.sh"
	printf '#!/bin/sh\nprintf "%%s\\n" "quoted"\n' >"$WORK/good.sh"
	notify shell-lsp shell "$WORK/bad.sh"
	[ "$status" -eq 0 ]
	printf '%s' "$output" | jq -e '.hookSpecificOutput.additionalContext | contains("SC2086")' >/dev/null
	notify shell-lsp shell "$WORK/good.sh"
	[ -z "$output" ]
}

@test "a hook does nothing inside a subagent" {
	command -v shellcheck >/dev/null 2>&1 || skip "shellcheck not installed"
	export CLAUDE_PLUGIN_OPTION_LINT_ON_EDIT=true
	printf '#!/bin/sh\necho $1\n' >"$WORK/bad.sh"
	notify shell-lsp shell "$WORK/bad.sh" ',"agent_id":"a1"'
	[ "$status" -eq 0 ]
	[ -z "$output" ]
}

@test "a missing checker is reported once per session, not on every edit" {
	export CLAUDE_PLUGIN_OPTION_LINT_ON_EDIT=true CLAUDE_PLUGIN_DATA="$WORK/data"
	printf 'a = 1\n' >"$WORK/a.toml"
	payload="{\"session_id\":\"s1\",\"tool_input\":{\"file_path\":\"$WORK/a.toml\"}}"
	minimal="$(path_without)"
	ln -sf "$(command -v mkdir)" "$minimal/mkdir"
	run env PATH="$minimal" sh -c 'printf "%s" "$1" | "$2"' _ "$payload" "$REPO/plugins/toml-lsp/scripts/toml-notify.sh"
	[ "$status" -eq 0 ]
	printf '%s' "$output" | jq -e '.hookSpecificOutput.additionalContext | contains("tombi is not available")' >/dev/null
	run env PATH="$minimal" sh -c 'printf "%s" "$1" | "$2"' _ "$payload" "$REPO/plugins/toml-lsp/scripts/toml-notify.sh"
	[ "$status" -eq 0 ]
	[ -z "$output" ]
}

@test "rust-notify reports a parse error with no option set and never modifies the file" {
	command -v rustfmt >/dev/null 2>&1 || skip "rustfmt not installed"
	mkdir -p "$WORK/crate/src"
	printf '[package]\nname = "c"\nedition = "2024"\n' >"$WORK/crate/Cargo.toml"
	printf 'fn main( {}\n' >"$WORK/crate/src/main.rs"
	notify rust-lsp rust "$WORK/crate/src/main.rs"
	[ "$status" -eq 0 ]
	printf '%s' "$output" | jq -e '.hookSpecificOutput.additionalContext | contains("cannot parse")' >/dev/null
	[ "$(cat "$WORK/crate/src/main.rs")" = 'fn main( {}' ]
}

@test "every gate stays silent when stop_hook_active is true" {
	new_repo
	for script in "$REPO"/plugins/*-lsp/scripts/*-gate.sh; do
		run sh -c 'cd "$1" && printf "%s" "{\"stop_hook_active\":true}" | "$2" --hook' _ "$WORK/repo" "$script"
		[ "$status" -eq 0 ]
		[ -z "$output" ]
	done
}

@test "every gate passes a clean repository and says so from the command line" {
	new_repo
	for script in "$REPO"/plugins/*-lsp/scripts/*-gate.sh; do
		run sh -c 'cd "$1" && "$2" </dev/null' _ "$WORK/repo" "$script"
		[ "$status" -eq 0 ]
		[[ "$output" == *"no problems"* ]]
	done
}

@test "a gate outside a git repository is unverified, in both modes" {
	mkdir -p "$WORK/plain"
	run env GIT_CEILING_DIRECTORIES="$WORK" "$REPO/plugins/json-lsp/scripts/json-gate.sh" "$WORK/plain"
	[ "$status" -eq 2 ]
	[[ "$output" == *"unverified, not clean"* ]]
	run env GIT_CEILING_DIRECTORIES="$WORK" sh -c 'cd "$1" && printf "%s" "{}" | "$2" --hook' _ "$WORK/plain" "$REPO/plugins/json-lsp/scripts/json-gate.sh"
	[ "$status" -eq 0 ]
	printf '%s' "$output" | jq -e '.decision == "block"' >/dev/null
}

@test "a gate help exits zero and an unknown flag exits two" {
	run "$REPO/plugins/yaml-lsp/scripts/yaml-gate.sh" --help
	[ "$status" -eq 0 ]
	[[ "$output" == *"usage:"* ]]
	run "$REPO/plugins/yaml-lsp/scripts/yaml-gate.sh" --nope
	[ "$status" -eq 2 ]
}

@test "a missing checker makes a gate unverified instead of clean" {
	new_repo
	printf 'a = 1\n' >"$WORK/repo/a.toml"
	printf 'echo hi\n' >"$WORK/repo/a.sh"
	minimal="$(path_without)"
	run env PATH="$minimal" "$REPO/plugins/toml-lsp/scripts/toml-gate.sh" "$WORK/repo"
	[ "$status" -eq 2 ]
	[[ "$output" == *"tombi is not installed"* ]]
	run env PATH="$minimal" "$REPO/plugins/shell-lsp/scripts/shell-gate.sh" "$WORK/repo"
	[ "$status" -eq 2 ]
	[[ "$output" == *"shellcheck is not on PATH"* ]]
}

@test "json-gate finds an unparseable untracked file with a space in its name" {
	command -v prettier >/dev/null 2>&1 || skip "prettier not installed"
	new_repo
	printf '{ "broken": , }\n' >"$WORK/repo/bad file.json"
	gate json-lsp json
	[ "$status" -eq 1 ]
	[[ "$output" == *"bad file.json"* ]]
}

@test "shell-gate checks an extensionless script by its shebang" {
	command -v shellcheck >/dev/null 2>&1 || skip "shellcheck not installed"
	new_repo
	printf '#!/bin/sh\necho $1\n' >"$WORK/repo/tool"
	gate shell-lsp shell
	[ "$status" -eq 1 ]
	[[ "$output" == *"SC2086"* ]]
}

@test "yaml-gate lists a warning without blocking and blocks a duplicate key" {
	command -v yamllint >/dev/null 2>&1 || skip "yamllint not installed"
	command -v prettier >/dev/null 2>&1 || skip "prettier not installed"
	new_repo
	printf 'a: 1\nb: yes\n' >"$WORK/repo/a.yaml"
	gate yaml-lsp yaml
	[ "$status" -eq 0 ]
	[[ "$output" == *"warnings, which do not block"* ]]
	printf 'a: 1\na: 2\n' >"$WORK/repo/a.yaml"
	gate yaml-lsp yaml
	[ "$status" -eq 1 ]
}

@test "toml-gate blocks a duplicate key" {
	command -v tombi >/dev/null 2>&1 || skip "tombi not installed"
	new_repo
	printf '[a]\nb = 1\nb = 2\n' >"$WORK/repo/a.toml"
	gate toml-lsp toml
	[ "$status" -eq 1 ]
	[[ "$output" == *"duplicate"* ]]
}

@test "sql-gate checks without reaching a database when the project has no config" {
	command -v postgres-language-server >/dev/null 2>&1 || skip "postgres-language-server not installed"
	new_repo
	printf 'select 1;\n' >"$WORK/repo/ok.sql"
	run env PGHOST=127.0.0.1 PGPORT=1 "$REPO/plugins/postgres-lsp/scripts/sql-gate.sh" "$WORK/repo"
	[ "$status" -eq 0 ]
	printf 'selec 1;\n' >"$WORK/repo/bad.sql"
	gate postgres-lsp sql
	[ "$status" -eq 1 ]
}

@test "ts-gate checks a solution-style tsconfig instead of passing it" {
	command -v tsc >/dev/null 2>&1 || skip "tsc not installed"
	new_repo
	printf '{"files":[],"references":[{"path":"./tsconfig.app.json"}]}\n' >"$WORK/repo/tsconfig.json"
	printf '{"compilerOptions":{"composite":true,"strict":true},"include":["a.ts"]}\n' >"$WORK/repo/tsconfig.app.json"
	printf 'export const n: number = "x";\n' >"$WORK/repo/a.ts"
	gate typescript-lsp ts
	[ "$status" -eq 1 ]
	[[ "$output" == *"TS2322"* ]]
}

@test "ts-gate checks a nested project that has its own tsconfig" {
	command -v tsc >/dev/null 2>&1 || skip "tsc not installed"
	new_repo
	mkdir -p "$WORK/repo/packages/api"
	printf '{"compilerOptions":{"strict":true}}\n' >"$WORK/repo/packages/api/tsconfig.json"
	printf 'export const n: number = "x";\n' >"$WORK/repo/packages/api/a.ts"
	gate typescript-lsp ts
	[ "$status" -eq 1 ]
	[[ "$output" == *"TS2322"* ]]
}

@test "rust-gate reports clippy errors even though cargo exits 101" {
	new_repo
	mkdir -p "$WORK/repo/crate/src"
	printf '[package]\nname = "crate"\nedition = "2024"\n' >"$WORK/repo/crate/Cargo.toml"
	printf 'fn main() {}\n' >"$WORK/repo/crate/src/lib.rs"
	stub cargo '[ "$2" = "--version" ] && exit 0
if [ "$1" = "locate-project" ]; then
	printf "%s\n" "$PWD/../Cargo.toml"
	exit 0
fi
printf "%s\n" "{\"reason\":\"compiler-message\",\"message\":{\"level\":\"error\",\"message\":\"cannot find trait Foo\",\"spans\":[{\"file_name\":\"src/lib.rs\",\"is_primary\":true,\"line_start\":3,\"column_start\":10}]}}"
exit 101'
	run env PATH="$WORK/bin:$PATH" "$REPO/plugins/rust-lsp/scripts/rust-gate.sh" "$WORK/repo"
	[ "$status" -eq 1 ]
	[[ "$output" == *"cannot find trait"* ]]
	[[ "$output" != *"did not run"* ]]
}

@test "python-gate checks every touched project, including the last one" {
	new_repo
	mkdir -p "$WORK/repo/projA" "$WORK/repo/projB"
	for name in projA projB; do
		printf '[project]\nname = "%s"\n' "$name" >"$WORK/repo/$name/pyproject.toml"
		printf 'x = 1\n' >"$WORK/repo/$name/mod.py"
	done
	stub basedpyright "pwd >>'$WORK/invocations.log'
printf '%s' '{\"summary\":{},\"generalDiagnostics\":[]}'"
	run env PATH="$WORK/bin:$PATH" "$REPO/plugins/python-lsp/scripts/python-gate.sh" "$WORK/repo"
	[ "$status" -eq 0 ]
	[ "$(wc -l <"$WORK/invocations.log" | tr -d ' ')" -eq 2 ]
}

@test "python-gate checks a changed file that has no project file" {
	new_repo
	printf 'x = 1\n' >"$WORK/repo/loose.py"
	stub basedpyright "pwd >>'$WORK/invocations.log'
printf '%s' '{\"summary\":{},\"generalDiagnostics\":[]}'"
	run env PATH="$WORK/bin:$PATH" "$REPO/plugins/python-lsp/scripts/python-gate.sh" "$WORK/repo"
	[ "$status" -eq 0 ]
	[ "$(cat "$WORK/invocations.log")" = "$WORK/repo" ]
}
