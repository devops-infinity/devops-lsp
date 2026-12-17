#!/bin/sh
# PostToolUse hook: report a rustfmt parse failure on the edited .rs file; never modify it.
set -eu

script_dir="$(cd "$(dirname -- "$0")" && pwd)"
# shellcheck source=hook-lib.sh
. "$script_dir/hook-lib.sh"
# shellcheck source=toolchain-pin.sh
. "$script_dir/toolchain-pin.sh"

read_hook_input

case "$file_path" in
*.rs) ;;
*) exit 0 ;;
esac

edition_of() {
	sed -nE 's/^[[:space:]]*edition[[:space:]]*=[[:space:]]*"([0-9]{4})".*/\1/p' "$1" | head -n 1
}

# an edition comes from the nearest manifest, or from an ancestor when that one inherits it; cargo defaults to 2015
manifest_dir="$(find_up "$file_dir" Cargo.toml)" || exit 0
edition="$(edition_of "$manifest_dir/Cargo.toml")"
if [ -z "$edition" ] && grep -qE '^[[:space:]]*edition(\.workspace|[[:space:]]*=[[:space:]]*\{)' "$manifest_dir/Cargo.toml"; then
	if parent_dir="$(find_up "$(dirname -- "$manifest_dir")" Cargo.toml)"; then
		edition="$(edition_of "$parent_dir/Cargo.toml")"
	fi
fi
[ -n "$edition" ] || edition="2015"

! pinned_toolchain_missing "$file_dir" || exit 0
(cd / && rustfmt --version >/dev/null 2>&1) || report_missing_once rustfmt

# the --check diff is formatting drift and is dropped; only stderr (a parse failure) is reported
rustfmt_stderr="$(cd "$file_dir" && rustfmt --edition "$edition" --check --color never "$file_path" 2>&1 >/dev/null)" || true
[ -n "$rustfmt_stderr" ] || exit 0

report_context "devops-lsp: rustfmt cannot parse ${file_path}. Usually this means the file has a syntax error. Nothing is fixed automatically; fix it yourself:${newline}${rustfmt_stderr}"
