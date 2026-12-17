---
name: python-notify
description: Work on Python with basedpyright and ruff. Use when editing, refactoring, or reviewing .py or .pyi files, when type errors, import errors, or lint failures show up, or when asked to fix, lint, or type-check Python.
---

# Python

The server is basedpyright, and it is read-only: it looks things up and reports type errors, and you make every change.

When the `python-scripts` skill is available and the file is a script, a command, or a pipeline step, load it before you fix the file, and follow its rules.

## Use the server before you search

- Hover a name to read the inferred type. An annotation can be missing or wrong.
- Before you change a signature, a class attribute, or anything a module exports, run findReferences. Python resolves names at run time, so nothing else catches a missed caller.

## What the live diagnostics cover

The server reports on open files only. A caller you broke three modules away stays silent until the gate script runs.

## Fix the cause

- Do not add `# type: ignore` unless you can say in one sentence why the checker is wrong.
- Do not widen a type to `Any` to end an argument with the checker.
- Do not wrap a call in `try` and `except` to hide an error the checker found.
- Do not add a `cast()` where an `isinstance` check, an early return, or an assert narrows the type honestly.

## How feedback reaches you

The language server sends diagnostics on its own after an Edit or Write. They can arrive one tool call later, and at most ten are shown at a time. A file changed by a Bash command or a script is not re-read by the server, so its diagnostics may be stale: change files with Edit or Write, and trust the gate script over an old diagnostic.

## Check once, at the end

Do not run linters or project-wide checks while you are still editing. When all edits are done, run the gate script once, from the main session, with nothing else heavy running:

```sh
"${CLAUDE_PLUGIN_ROOT}/scripts/python-gate.sh"
```

It checks the uncommitted files of the current git repository. Exit status `0` means clean, `1` means problems were found, and `2` means part of the check could not run, which is never a pass. Fix what it reports and run it again. A subagent does not run it: it reports the files it changed, and the main session checks them.

The gate runs `basedpyright` on each project with a changed file, then `ruff check` where the project configured ruff.
