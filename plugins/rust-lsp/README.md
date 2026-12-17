# rust-lsp

Rust support for Claude Code from `rust-analyzer`, part of the `devops-lsp` marketplace.

Install the tools, then the plugin:

```sh
rustup component add rust-analyzer rust-src clippy rustfmt
claude plugin marketplace add https://github.com/devops-infinity/devops-lsp
claude plugin install rust-lsp@devops-lsp
```

It covers `.rs`. It needs Claude Code 2.1.288 or newer. On save the server runs `cargo check` for the saved package, into its own target directory so it does not wait on a build you run yourself. `cargo clippy` over the whole workspace belongs to the gate.

The gate script is `scripts/rust-gate.sh`. A per-edit hook always reports a file that does not parse. It never runs inside a subagent.

See [the marketplace README](../../README.md) for requirements, settings, security notes, and limits.
