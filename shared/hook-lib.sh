# shellcheck shell=sh
newline='
'

lint_on_edit_enabled() {
	[ "${CLAUDE_PLUGIN_OPTION_LINT_ON_EDIT:-false}" = "true" ]
}

report_context() {
	jq -n --arg context "$1" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $context}}'
}

hook_field() {
	printf '%s' "$hook_input" | jq -r "$1 // empty" 2>/dev/null || true
}

read_hook_input() {
	if ! command -v jq >/dev/null 2>&1; then
		printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"devops-lsp: jq is not on PATH, so no per-edit check ran. Treat the edit as unchecked."}}'
		exit 0
	fi
	hook_input="$(cat)"
	# subagents run in parallel, so a per-edit process in each one is what froze the machine
	[ -z "$(hook_field .agent_id)" ] || exit 0
	session_id="$(hook_field .session_id | tr -cd 'A-Za-z0-9_-')"
	file_path="$(hook_field .tool_input.file_path)"
	[ -f "$file_path" ] || exit 0
	file_dir="$(cd "$(dirname -- "$file_path")" 2>/dev/null && pwd)" || exit 0
}

report_missing_once() {
	if [ -n "${CLAUDE_PLUGIN_DATA:-}" ]; then
		marker_path="$CLAUDE_PLUGIN_DATA/missing-$1-${session_id:-session}"
		[ ! -e "$marker_path" ] || exit 0
		mkdir -p "$CLAUDE_PLUGIN_DATA" && : >"$marker_path"
	fi
	report_context "devops-lsp: $1 is not available, so no per-edit $1 check ran. Treat edited files as unchecked."
	exit 0
}

require_tool() {
	command -v "$1" >/dev/null 2>&1 || report_missing_once "$1"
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
		search_dir="$(dirname -- "$search_dir")"
	done
	return 1
}

repo_root_of() {
	(cd "$1" && { git rev-parse --show-toplevel 2>/dev/null || pwd; })
}

resolve_tool() {
	if tool_root="$(find_up "$1" "node_modules/.bin/$2")"; then
		printf '%s\n' "$tool_root/node_modules/.bin/$2"
	else
		command -v "$2" || return 1
	fi
}

prettier_check_hook() {
	lint_on_edit_enabled || exit 0
	prettier_bin="$(resolve_tool "$file_dir" prettier)" || report_missing_once prettier
	repo_root="$(repo_root_of "$file_dir")"
	if ! prettier_output="$(cd "$repo_root" && "$prettier_bin" --check -- "$file_path" 2>&1)"; then
		report_context "devops-lsp: 'prettier --check' found a problem in ${file_path}: the file does not parse as $1, or it is not formatted canonically. Nothing is fixed automatically; fix it yourself:${newline}${prettier_output}"
	fi
}
