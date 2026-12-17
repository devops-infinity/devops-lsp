# json-lsp

JSON and JSONC support for Claude Code from the VS Code JSON language server, part of the `devops-lsp` marketplace.

Install the tools, then the plugin:

```sh
bun add -g vscode-langservers-extracted@latest prettier@latest
claude plugin marketplace add https://github.com/devops-infinity/devops-lsp
claude plugin install json-lsp@devops-lsp
```

It covers `.json` and `.jsonc`. `package.json`, `tsconfig.json`, and `jsconfig.json` are matched to their schemas, and comments are accepted in `tsconfig.json` and `jsconfig.json`. Add more schemas under `settings.json.schemas` in `.lsp.json`.

The gate script is `scripts/json-gate.sh`. The per-edit check is off by default. Turn on `lint_on_edit` in `/config` to run it.

See [the marketplace README](../../README.md) for requirements, settings, security notes, and limits.
