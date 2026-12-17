---
name: postgres-notify
description: Work on PostgreSQL SQL files and migrations with Postgres Language Server. Use when editing or reviewing .sql files, database migrations, functions, or policies, when a SQL syntax or migration-safety problem is reported, or when asked to fix or check SQL.
---

# PostgreSQL SQL

The server is Postgres Language Server, and it is read-only here: it reports syntax errors and migration-safety warnings, and you make every change. It reads every `.sql` file as PostgreSQL.

## Database access

No database is connected unless the user set `database_url` for this plugin. Without one there is no type check against real tables and no completion, so a wrong column name is not reported. Check names against the schema files.

## Migration safety

Treat a warning about locks, table rewrites, or a dropped column as a design question, not noise. A statement that is valid SQL can still block writes on a large table.

## How feedback reaches you

The language server sends diagnostics on its own after an Edit or Write. They can arrive one tool call later, and at most ten are shown at a time. A file changed by a Bash command or a script is not re-read by the server, so its diagnostics may be stale: change files with Edit or Write, and trust the gate script over an old diagnostic.

## Check once, at the end

Do not run linters or project-wide checks while you are still editing. When all edits are done, run the gate script once, from the main session, with nothing else heavy running:

```sh
"${CLAUDE_PLUGIN_ROOT}/scripts/sql-gate.sh"
```

It checks the uncommitted files of the current git repository. Exit status `0` means clean, `1` means problems were found, and `2` means part of the check could not run, which is never a pass. Fix what it reports and run it again. A subagent does not run it: it reports the files it changed, and the main session checks them.

The gate runs `postgres-language-server check` on each changed SQL file, connected to a database only when the project has a `postgres-language-server.jsonc`.
