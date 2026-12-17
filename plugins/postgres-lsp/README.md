# postgres-lsp

PostgreSQL SQL support for Claude Code from Postgres Language Server, part of the `devops-lsp` marketplace.

Install the tools, then the plugin:

```sh
brew install postgres-language-server
claude plugin marketplace add https://github.com/devops-infinity/devops-lsp
claude plugin install postgres-lsp@devops-lsp
```

It covers `.sql` and reads every such file as PostgreSQL. It connects to no database unless you set the `database_url` option, so without one it reports syntax errors and migration-safety warnings and no type errors. The language server ignores the `PGHOST` and `DATABASE_URL` of your shell.

The gate script is `scripts/sql-gate.sh`. The per-edit check is off by default. Turn on `lint_on_edit` in `/config` to run it.

See [the marketplace README](../../README.md) for requirements, settings, security notes, and limits.
