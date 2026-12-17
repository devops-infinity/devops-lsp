# python-lsp

Python support for Claude Code from `basedpyright`, part of the `devops-lsp` marketplace.

Install the tools, then the plugin:

```sh
uv tool install basedpyright
uv tool install ruff
claude plugin marketplace add https://github.com/devops-infinity/devops-lsp
claude plugin install python-lsp@devops-lsp
```

It covers `.py` and `.pyi`. The server reports on open files. `ruff` runs only in a project that configured it with `ruff.toml`, `.ruff.toml`, or a `[tool.ruff]` table.

The gate script is `scripts/python-gate.sh`. The per-edit check is off by default. Turn on `lint_on_edit` in `/config` to run it.

See [the marketplace README](../../README.md) for requirements, settings, security notes, and limits.
