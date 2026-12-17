# toml-lsp

TOML support for Claude Code from Tombi, part of the `devops-lsp` marketplace.

Install the tools, then the plugin:

```sh
brew install tombi
claude plugin marketplace add https://github.com/devops-infinity/devops-lsp
claude plugin install toml-lsp@devops-lsp
```

It covers `.toml`, with schemas for `Cargo.toml` and `pyproject.toml`. The gate checks formatting only in a project with a `tombi.toml` or a `[tool.tombi]` table.

The gate script is `scripts/toml-gate.sh`. The per-edit check is off by default. Turn on `lint_on_edit` in `/config` to run it.

See [the marketplace README](../../README.md) for requirements, settings, security notes, and limits.
