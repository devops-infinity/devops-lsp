# typescript-lsp

TypeScript and JavaScript support for Claude Code from the TypeScript 7 language server, part of the `devops-lsp` marketplace.

Install the tools, then the plugin:

```sh
bun add -g typescript@latest
claude plugin marketplace add https://github.com/devops-infinity/devops-lsp
claude plugin install typescript-lsp@devops-lsp
```

It needs Python 3.11 or newer for the relay that delivers TypeScript 7 diagnostics to Claude Code. It covers `.ts`, `.tsx`, `.mts`, `.cts`, `.js`, `.jsx`, `.mjs`, and `.cjs`. A project config that TypeScript 7 rejects, such as one with `baseUrl`, must be migrated. Editor plugins listed in `tsconfig.json` do not load.

The gate script is `scripts/ts-gate.sh`. The per-edit check is off by default. Turn on `lint_on_edit` in `/config` to run it.

See [the marketplace README](../../README.md) for requirements, settings, security notes, and limits.
