---
name: toml-notify
description: Work on TOML files with Tombi. Use when editing, refactoring, or reviewing .toml files such as Cargo.toml or pyproject.toml, when a TOML schema or syntax problem is reported, or when asked to fix or check TOML.
---

# TOML

The server is Tombi, and it is read-only here: it checks syntax and schema, shows hover text, and you make every change. It knows the schemas of `Cargo.toml` and `pyproject.toml`.

## Before you edit

Hover a key to read what it means before you set it. A key the tool does not know is silently ignored by many tools.

## The details that bite

- A duplicate key or table is an error, not a last-one-wins.
- A dotted key and a table header can define the same table twice.
- Do not reformat a whole file to change one value.

## How feedback reaches you

The language server sends diagnostics on its own after an Edit or Write. They can arrive one tool call later, and at most ten are shown at a time. A file changed by a Bash command or a script is not re-read by the server, so its diagnostics may be stale: change files with Edit or Write, and trust the gate script over an old diagnostic.

## Check once, at the end

Do not run linters or project-wide checks while you are still editing. When all edits are done, run the gate script once, from the main session, with nothing else heavy running:

```sh
"${CLAUDE_PLUGIN_ROOT}/scripts/toml-gate.sh"
```

It checks the uncommitted files of the current git repository. Exit status `0` means clean, `1` means problems were found, and `2` means part of the check could not run, which is never a pass. Fix what it reports and run it again. A subagent does not run it: it reports the files it changed, and the main session checks them.

The gate runs `tombi lint` on each changed TOML file, and `tombi format --check` where the project configured Tombi.
