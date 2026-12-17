---
name: json-notify
description: Work on JSON and JSONC files with the JSON language server and prettier. Use when editing, refactoring, or reviewing .json or .jsonc files, when a schema or syntax problem is reported, or when asked to fix or check JSON.
---

# JSON

The server is the VS Code JSON language server, and it is read-only: it checks syntax and schema, and you make every change.

## Before you edit

- Hover a property to read its description and type from the schema.
- `package.json`, `tsconfig.json`, and `jsconfig.json` already have schemas. Add others under `settings.json.schemas` in the plugin `.lsp.json`.
- Do not add a `$schema` key to a file only to get validation. The program that reads the file may reject the key.

## The details that bite

- A `.json` file takes no comments and no trailing commas. `tsconfig.json`, `jsconfig.json`, and `.jsonc` files do.
- A duplicate key is legal to a parser that keeps the last one and a bug to every reader. Fix it.
- Keep the key order of the file unless the project sorts keys.

## How feedback reaches you

The language server sends diagnostics on its own after an Edit or Write. They can arrive one tool call later, and at most ten are shown at a time. A file changed by a Bash command or a script is not re-read by the server, so its diagnostics may be stale: change files with Edit or Write, and trust the gate script over an old diagnostic.

## Check once, at the end

Do not run linters or project-wide checks while you are still editing. When all edits are done, run the gate script once, from the main session, with nothing else heavy running:

```sh
"${CLAUDE_PLUGIN_ROOT}/scripts/json-gate.sh"
```

It checks the uncommitted files of the current git repository. Exit status `0` means clean, `1` means problems were found, and `2` means part of the check could not run, which is never a pass. Fix what it reports and run it again. A subagent does not run it: it reports the files it changed, and the main session checks them.

The gate runs `prettier --check` on each changed JSON file.
