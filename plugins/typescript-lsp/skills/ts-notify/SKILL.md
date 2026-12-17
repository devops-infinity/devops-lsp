---
name: ts-notify
description: Work on TypeScript and JavaScript with the TypeScript 7 language server and the project checks. Use when editing, refactoring, or reviewing .ts, .tsx, .js, .jsx, .mts, .cts, .mjs, or .cjs files, when type or lint errors show up, or when asked to fix, lint, or type-check TS or JS.
---

# TypeScript and JavaScript

The server is TypeScript 7 (`tsc --lsp`), behind a small relay that delivers its errors to you. It is read-only here: it looks things up and reports errors, and you make every change.

## Use the server before you search

- For a symbol, use the LSP tool first: goToDefinition, findReferences, goToImplementation, hover, documentSymbol, workspaceSymbol, and call hierarchy. It follows types, where a text search follows spelling.
- Before you change an exported signature, type, or interface, run findReferences and incomingCalls, so you know every call site that has to change.

## TypeScript 7 limits

- A `tsconfig.json` that still uses `baseUrl`, `moduleResolution: node`, or `target: es5` is a hard error in TypeScript 7. Migrate the config; do not hide the error.
- Editor plugins listed under `compilerOptions.plugins`, including the Next.js one, do not load. `next build` is what checks the Next.js route and `use client` rules.

## How feedback reaches you

The language server sends diagnostics on its own after an Edit or Write. They can arrive one tool call later, and at most ten are shown at a time. A file changed by a Bash command or a script is not re-read by the server, so its diagnostics may be stale: change files with Edit or Write, and trust the gate script over an old diagnostic.

## Check once, at the end

Do not run linters or project-wide checks while you are still editing. When all edits are done, run the gate script once, from the main session, with nothing else heavy running:

```sh
"${CLAUDE_PLUGIN_ROOT}/scripts/ts-gate.sh"
```

It checks the uncommitted files of the current git repository. Exit status `0` means clean, `1` means problems were found, and `2` means part of the check could not run, which is never a pass. Fix what it reports and run it again. A subagent does not run it: it reports the files it changed, and the main session checks them.

The gate runs `tsc --noEmit` (or `tsc -b` for a config with references) on each project with a changed file, then `eslint` where a flat config exists.
