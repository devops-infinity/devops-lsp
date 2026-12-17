# shell-lsp

Shell script support for Claude Code from `bash-language-server`, part of the `devops-lsp` marketplace.

Install the tools, then the plugin:

```sh
bun add -g bash-language-server@latest
brew install shellcheck
claude plugin marketplace add https://github.com/devops-infinity/devops-lsp
claude plugin install shell-lsp@devops-lsp
```

It covers `.sh`, `.bash`, and `.bats`, and the gate also finds scripts with a shell shebang and no extension. Zsh is not checked.

The gate script is `scripts/shell-gate.sh`. The per-edit check is off by default. Turn on `lint_on_edit` in `/config` to run it.

See [the marketplace README](../../README.md) for requirements, settings, security notes, and limits.
