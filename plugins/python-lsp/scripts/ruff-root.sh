# shellcheck shell=sh
# Only a project that opted into ruff gets ruff, so a project on another linter is left alone.
ruff_root_of() {
	ruff_search_dir="$1"
	while [ -n "$ruff_search_dir" ] && [ "$ruff_search_dir" != "/" ]; do
		if [ -f "$ruff_search_dir/ruff.toml" ] || [ -f "$ruff_search_dir/.ruff.toml" ] ||
			grep -q '^\[tool\.ruff' "$ruff_search_dir/pyproject.toml" 2>/dev/null; then
			printf '%s\n' "$ruff_search_dir"
			return 0
		fi
		ruff_search_dir="$(dirname -- "$ruff_search_dir")"
	done
	return 1
}
