#!/bin/sh
# Run cargo clippy on each workspace that holds a changed Rust file.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=gate-lib.sh
. "$script_dir/gate-lib.sh"
# shellcheck source=toolchain-pin.sh
. "$script_dir/toolchain-pin.sh"

gate_start rust Rust "$@"
changed_matching '*.rs' >"$gate_tmp/files"
[ -s "$gate_tmp/files" ] || gate_finish

if ! (cd / && cargo clippy --version >/dev/null 2>&1); then
	unverified "cargo clippy is not available, so nothing was compiled"
	gate_finish
fi

while IFS= read -r file_path; do
	file_dir="$(dirname -- "$file_path")"
	if pinned_toolchain_missing "$file_dir"; then
		printf 'pinned\t%s\n' "$file_path"
		continue
	fi
	manifest="$(cd "$file_dir" && cargo locate-project --workspace --message-format plain </dev/null 2>/dev/null)" || manifest=""
	if [ -n "$manifest" ]; then
		printf 'workspace\t%s\n' "$(dirname -- "$manifest")"
	elif manifest_dir="$(find_up "$file_dir" Cargo.toml)"; then
		printf 'workspace\t%s\n' "$manifest_dir"
	else
		printf 'orphan\t%s\n' "$file_path"
	fi
done <"$gate_tmp/files" | sort -u >"$gate_tmp/targets"

warning_total=0
tab="$(printf '\t')"
while IFS="$tab" read -r target_kind target_path; do
	case "$target_kind" in
	pinned)
		unverified "$target_path: the pinned Rust toolchain is not installed, so it was not compiled"
		continue
		;;
	orphan)
		unverified "$target_path: no Cargo.toml above it, so it was not compiled"
		continue
		;;
	esac

	clippy_rc=0
	clippy_json="$(cd "$target_path" && cargo clippy --workspace --all-targets --color=never --message-format=json </dev/null 2>"$gate_tmp/stderr")" || clippy_rc=$?
	# cargo reports a failed build as exit 101 with a full JSON report, so the report decides
	if [ -z "$clippy_json" ]; then
		unverified "$target_path: cargo clippy exited $clippy_rc without a report. $(head -n 1 "$gate_tmp/stderr")"
		continue
	fi
	if ! error_lines="$(printf '%s' "$clippy_json" | jq -r --arg workspace "$target_path" '
		select(.reason == "compiler-message")
		| .message
		| select(.level == "error")
		| . as $message
		| (([.spans[]? | select(.is_primary)] | first) // null) as $span
		| if $span then
			(if ($span.file_name | startswith("/")) then $span.file_name else "\($workspace)/\($span.file_name)" end)
			+ ":\($span.line_start):\($span.column_start): \($message.message | gsub("[\\n\\r]+"; " "))"
		  else ($message.message | gsub("[\\n\\r]+"; " ")) end
	' 2>/dev/null)"; then
		unverified "$target_path: the clippy report could not be parsed"
		continue
	fi
	error_lines="$(printf '%s\n' "$error_lines" | grep -v '^aborting due to' | awk '!seen[$0]++')" || error_lines=""
	[ -z "$error_lines" ] || finding "$error_lines"
	if [ "$clippy_rc" -ne 0 ] && [ -z "$error_lines" ]; then
		unverified "$target_path: cargo clippy exited $clippy_rc with no compiler error. $(head -n 1 "$gate_tmp/stderr")"
	fi
	warning_count="$(printf '%s' "$clippy_json" | jq -r '
		select(.reason == "compiler-message") | .message
		| select(.level == "warning")
		| .message
		| select(test(" warnings? emitted$") | not)
		| gsub("[\\n\\r]+"; " ")
	' | grep -c .)" || warning_count=0
	warning_total=$((warning_total + warning_count))
done <"$gate_tmp/targets"

[ "$warning_total" -eq 0 ] || note "There are also $warning_total clippy warning(s)."

gate_finish
