# shellcheck shell=sh
newline='
'
shown_limit=40

gate_usage() {
	printf 'usage: %s-gate.sh [--hook] [directory]\n' "$gate_label"
	printf '  Check the uncommitted files of the git repository that holds the directory.\n'
	printf '  --hook  read Stop hook JSON on stdin and answer with a block decision\n'
	printf 'exit status: 0 clean, 1 problems found, 2 the check could not run or bad usage\n'
}

gate_block() {
	if [ "$gate_mode" = "hook" ]; then
		if command -v jq >/dev/null 2>&1; then
			jq -n --arg reason "$1" '{decision: "block", reason: $reason}'
		else
			printf '%s\n' '{"decision":"block","reason":"devops-lsp: jq is not on PATH, so the check did not happen. Treat this as unverified, not clean."}'
		fi
		exit 0
	fi
	printf '%s\n' "$1"
	exit "$2"
}

gate_abort() {
	gate_block "devops-lsp $gate_name gate: $1 Treat this as unverified, not clean." 2
}

gate_start() {
	gate_label="$1"
	gate_name="$2"
	shift 2
	gate_mode="cli"
	gate_dir="."
	for argument in "$@"; do
		case "$argument" in
		--hook) gate_mode="hook" ;;
		-h | --help)
			gate_usage
			exit 0
			;;
		-*)
			gate_usage >&2
			exit 2
			;;
		*) gate_dir="$argument" ;;
		esac
	done

	if [ "$gate_mode" = "hook" ]; then
		command -v jq >/dev/null 2>&1 || gate_abort "jq is not on PATH, so the check did not happen."
		hook_input="$(cat)"
		stop_active="$(printf '%s' "$hook_input" | jq -r '.stop_hook_active // false' 2>/dev/null || echo false)"
		[ "$stop_active" != "true" ] || exit 0
	else
		command -v jq >/dev/null 2>&1 || gate_abort "jq is not on PATH, so the check did not happen."
	fi

	command -v git >/dev/null 2>&1 || gate_abort "git is not on PATH, so the check did not happen."
	repo_root="$(cd "$gate_dir" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null)" ||
		gate_abort "git could not list the changed files, so the check did not happen."

	gate_tmp="$(mktemp -d)" || gate_abort "mktemp failed, so the check did not happen."
	trap 'rm -rf "$gate_tmp"' EXIT
	trap 'exit 130' INT
	trap 'exit 143' HUP TERM
	: >"$gate_tmp/findings"
	: >"$gate_tmp/unverified"
	: >"$gate_tmp/notes"

	(cd "$repo_root" && {
		git diff --name-only -z || exit 1
		git diff --name-only --cached -z || exit 1
		git ls-files --others --exclude-standard -z || exit 1
	}) >"$gate_tmp/nul" 2>/dev/null || gate_abort "git could not list the changed files, so the check did not happen."
	# POSIX sh has no NUL-safe read, so a file name holding a newline is outside this line protocol
	tr '\0' '\n' <"$gate_tmp/nul" | sort -u >"$gate_tmp/candidates"
	: >"$gate_tmp/changed"
	while IFS= read -r candidate; do
		if [ -n "$candidate" ] && [ -f "$repo_root/$candidate" ]; then
			printf '%s\n' "$repo_root/$candidate" >>"$gate_tmp/changed"
		fi
	done <"$gate_tmp/candidates"
}

changed_matching() {
	while IFS= read -r changed_path; do
		for pattern in "$@"; do
			# shellcheck disable=SC2254  # the pattern is meant to glob
			case "$changed_path" in
			$pattern)
				printf '%s\n' "$changed_path"
				break
				;;
			esac
		done
	done <"$gate_tmp/changed"
}

finding() {
	printf '%s\n' "$1" >>"$gate_tmp/findings"
}

unverified() {
	printf -- '- %s\n' "$1" >>"$gate_tmp/unverified"
}

note() {
	printf '%s\n' "$1" >>"$gate_tmp/notes"
}

find_up() {
	search_dir="$1"
	shift
	while [ -n "$search_dir" ] && [ "$search_dir" != "/" ]; do
		for marker_name in "$@"; do
			if [ -e "$search_dir/$marker_name" ]; then
				printf '%s\n' "$search_dir"
				return 0
			fi
		done
		[ "$search_dir" != "$repo_root" ] || return 1
		search_dir="$(dirname -- "$search_dir")"
	done
	return 1
}

resolve_tool() {
	if tool_root="$(find_up "$1" "node_modules/.bin/$2")"; then
		printf '%s\n' "$tool_root/node_modules/.bin/$2"
	else
		command -v "$2" || return 1
	fi
}

group_by_marker() {
	list_file="$1"
	shift
	while IFS= read -r listed_path; do
		if marker_dir="$(find_up "$(dirname -- "$listed_path")" "$@")"; then
			printf '%s\t%s\n' "$marker_dir" "$listed_path"
		fi
	done <"$list_file" | sort
}

gate_finish() {
	finding_total="$(grep -c . "$gate_tmp/findings" || true)"
	unverified_total="$(grep -c . "$gate_tmp/unverified" || true)"
	notes_text="$(cat "$gate_tmp/notes")"
	if [ "$finding_total" -eq 0 ] && [ "$unverified_total" -eq 0 ]; then
		if [ "$gate_mode" = "cli" ]; then
			printf 'devops-lsp %s gate: no problems in the uncommitted files.\n' "$gate_name"
			[ -z "$notes_text" ] || printf '%s\n' "$notes_text"
		fi
		exit 0
	fi

	reason="devops-lsp $gate_name gate:"
	if [ "$unverified_total" -gt 0 ]; then
		reason="${reason}${newline}Part of the check did not run. Treat it as unverified, not clean:${newline}$(cat "$gate_tmp/unverified")"
	fi
	if [ "$finding_total" -gt 0 ]; then
		reason="${reason}${newline}Problems found. Fix them before finishing:${newline}$(head -n "$shown_limit" "$gate_tmp/findings")"
		[ "$finding_total" -le "$shown_limit" ] || reason="${reason}${newline}... $((finding_total - shown_limit)) more lines"
	fi
	[ -z "$notes_text" ] || reason="${reason}${newline}${notes_text}"

	if [ "$unverified_total" -gt 0 ]; then
		gate_block "$reason" 2
	fi
	gate_block "$reason" 1
}
