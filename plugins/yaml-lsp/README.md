# yaml-lsp

YAML support for Claude Code from the Red Hat YAML language server, part of the `devops-lsp` marketplace.

Install the tools, then the plugin:

```sh
bun add -g yaml-language-server@latest prettier@latest
uv tool install yamllint
claude plugin marketplace add https://github.com/devops-infinity/devops-lsp
claude plugin install yaml-lsp@devops-lsp
```

It covers `.yaml` and `.yml`, and needs Node.js 22.13 or newer. Schemas come from SchemaStore by file name. The gate uses the project `.yamllint` when there is one, and a Prettier-compatible default when there is none. A yamllint warning is listed and does not block.

The gate script is `scripts/yaml-gate.sh`. The per-edit check is off by default. Turn on `lint_on_edit` in `/config` to run it.

See [the marketplace README](../../README.md) for requirements, settings, security notes, and limits.
