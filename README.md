# devops-lsp

A Claude Code plugin marketplace of language servers for TypeScript, JavaScript, Rust, Python, shell, JSON, YAML, TOML, and PostgreSQL SQL.

Each plugin gives Claude code intelligence and diagnostics from a real language server, plus a gate script that runs the authoritative check over the uncommitted files. Nothing is fixed or formatted automatically. The plugins are independent, so you install only the languages you use.

- [`typescript-lsp`](plugins/typescript-lsp/README.md): the TypeScript 7 language server, with `tsc` and `eslint` in the gate.
- [`rust-lsp`](plugins/rust-lsp/README.md): `rust-analyzer`, with `cargo clippy` in the gate.
- [`python-lsp`](plugins/python-lsp/README.md): `basedpyright`, with `basedpyright` and `ruff` in the gate.
- [`shell-lsp`](plugins/shell-lsp/README.md): `bash-language-server`, with `shellcheck` in the gate.
- [`json-lsp`](plugins/json-lsp/README.md): the VS Code JSON language server, with `prettier` in the gate.
- [`yaml-lsp`](plugins/yaml-lsp/README.md): `yaml-language-server`, with `yamllint` and `prettier` in the gate.
- [`toml-lsp`](plugins/toml-lsp/README.md): Tombi, with `tombi lint` in the gate.
- [`postgres-lsp`](plugins/postgres-lsp/README.md): Postgres Language Server, with its `check` command in the gate.

The marketplace is maintained and MIT licensed.

## Contents

- [What you need](#what-you-need)
- [Install](#install)
- [How the plugins work](#how-the-plugins-work)
- [Settings](#settings)
- [Security](#security)
- [Limits](#limits)
- [Development](#development)
- [Support](#support)
- [Contributing](#contributing)
- [License](#license)

## What you need

Every plugin needs Claude Code, `git`, and `jq` on your `PATH`. `rust-lsp` needs Claude Code 2.1.288 or newer. The plugins do not ship the language tools, so install the ones for the plugins you use.

- `typescript-lsp`: TypeScript 7 or newer, and Python 3.11 or newer.

  ```sh
  bun add -g typescript@latest
  ```

- `rust-lsp`: a rustup toolchain.

  ```sh
  rustup component add rust-analyzer rust-src clippy rustfmt
  ```

- `python-lsp`:

  ```sh
  uv tool install basedpyright
  uv tool install ruff
  ```

- `shell-lsp`:

  ```sh
  bun add -g bash-language-server@latest
  brew install shellcheck
  ```

- `json-lsp`:

  ```sh
  bun add -g vscode-langservers-extracted@latest prettier@latest
  ```

- `yaml-lsp`: Node.js 22.13 or newer.

  ```sh
  bun add -g yaml-language-server@latest prettier@latest
  uv tool install yamllint
  ```

- `toml-lsp`:

  ```sh
  brew install tombi
  ```

- `postgres-lsp`:

  ```sh
  brew install postgres-language-server
  ```

A project's own copy of `tsc`, `eslint`, `prettier`, `tombi`, or `postgres-language-server` in `node_modules/.bin` wins over the one on your `PATH` when a gate runs. The language servers always come from your `PATH`.

## Install

```sh
claude plugin marketplace add https://github.com/devops-infinity/devops-lsp
claude plugin install typescript-lsp@devops-lsp
claude plugin install rust-lsp@devops-lsp
claude plugin install python-lsp@devops-lsp
claude plugin install shell-lsp@devops-lsp
claude plugin install json-lsp@devops-lsp
claude plugin install yaml-lsp@devops-lsp
claude plugin install toml-lsp@devops-lsp
claude plugin install postgres-lsp@devops-lsp
```

The default scope is your user account, so the plugins load in every project. Pass `--scope project` to limit one to a single repository. Restart Claude Code, then run `claude plugin list` to see them enabled.

Each plugin declares a version, so `claude plugin update` delivers changes only when that version changes.

## How the plugins work

Each plugin has four parts.

- **Language server.** Claude uses it through the LSP tool: go to definition, go to implementation, find references, hover, document and workspace symbols, and call hierarchy, where the server supports them. The server also sends diagnostics after an edit. The LSP tool reads code and never changes it.
- **Gate script.** A script in `plugins/<name>/scripts/` checks the uncommitted files of a git repository. The bundled skill tells Claude to run it once, after all edits.
- **Per-edit hook.** A `PostToolUse` hook can check each edited file. It stays off unless you turn it on, except in `rust-lsp`, where it always reports a file that does not parse. It never runs inside a subagent.
- **Skill.** It tells Claude how to use the other three for that language.

A gate runs from a terminal with no input:

```sh
plugins/shell-lsp/scripts/shell-gate.sh path/to/repository
```

- Exit status `0`: no problems.
- Exit status `1`: problems found.
- Exit status `2`: part of the check could not run, for example because a tool is missing. This is never a pass.

The gates are not wired to the end of a turn. To enforce one, add a `Stop` hook to the plugin's `hooks/hooks.json`:

```json
"Stop": [
  {
    "hooks": [
      {
        "type": "command",
        "command": "${CLAUDE_PLUGIN_ROOT}/scripts/rust-gate.sh",
        "args": ["--hook"],
        "timeout": 600
      }
    ]
  }
]
```

`typescript-lsp` puts a small relay between Claude Code and TypeScript 7. TypeScript 7 reports file errors only when the client asks, and Claude Code listens only for errors the server sends. The relay asks after each change and passes the answer on, with errors first and hints removed.

## Settings

Turn on the per-edit check for a plugin from the `/config` panel in Claude Code, or from the prompt shown when you enable the plugin. The option is `lint_on_edit`, and it is off by default, so lint runs once at the end through the gate.

`postgres-lsp` has one more option, `database_url`. By default the server connects to no database and reports syntax errors and migration-safety warnings. Set it to a local development database to add type checking and completion, for example `postgres://claude_dev@127.0.0.1:5432/app`. Do not point it at a production database.

To stop a server from sending diagnostics while keeping navigation, add `"diagnostics": false` to its entry in that plugin's `.lsp.json`.

## Security

Open only repositories you trust with these plugins.

- `rust-analyzer` runs a project's build scripts and procedural macros.
- The gates run a project's own tools from `node_modules/.bin`, and `eslint` loads the project's config as code.
- A per-edit check that you turn on does the same after each edit.
- The JSON, YAML, and TOML servers download schemas over HTTPS.

The `postgres-lsp` server ignores the `PGHOST` and `DATABASE_URL` of your shell, so it cannot reach a database that you did not set in `database_url`. The `sql-gate.sh` script reaches a database only when the repository has a `postgres-language-server.jsonc`.

## Limits

- Claude Code gives each file extension to one server. Do not enable another plugin that claims the same extension.
- Claude Code picks a server by extension, so a `Dockerfile` or a `Caddyfile` gets none, and a Compose file is validated as YAML.
- A TypeScript project needs a config that TypeScript 7 accepts. Editor plugins in `tsconfig.json`, including the Next.js one, do not load.
- A file changed by a shell command is not re-read by a language server until it is edited or opened again.
- Zsh scripts are not checked, because `shellcheck` cannot parse them.
- Postgres Language Server runs one background process that all your sessions share.

## Development

Claude Code installs only a plugin's own folder, so each plugin holds a copy of the two libraries in `shared/`. The copies are real files, because a checkout with `core.symlinks=false` breaks a symlink. Edit the files in `shared/`, then copy them into every plugin:

```sh
for plugin in plugins/*/; do cp shared/hook-lib.sh shared/gate-lib.sh "${plugin}scripts/"; done
```

Run the checks on your machine from the repository root:

```sh
shellcheck shared/*.sh plugins/*/scripts/*.sh tests/scripts.bats
shfmt -d shared plugins tests
bats tests/scripts.bats
uvx ruff check . && uvx ruff format --check .
uv run --no-project --with pytest pytest tests
for plugin in plugins/*/; do claude plugin validate --strict "$plugin"; done
claude plugin validate --strict .
```

`claude plugin validate` accepts a broken `.lsp.json`, so `pytest` also starts each installed server and checks that it reports an error. A test for a server that is not installed is skipped.

To add a language, create `plugins/<name>/` with `.claude-plugin/plugin.json`, `.lsp.json`, `hooks/hooks.json`, a gate script, a per-edit script, a skill, a README, and copies of `shared/hook-lib.sh` and `shared/gate-lib.sh`. Add it to `.claude-plugin/marketplace.json` and to the cases in `tests/test_servers.py`.

## Support

Open an issue at https://github.com/devops-infinity/devops-lsp/issues.

## Contributing

Pull requests are welcome at https://github.com/devops-infinity/devops-lsp.

## License

MIT, copyright DevOps. See [LICENSE](LICENSE).
