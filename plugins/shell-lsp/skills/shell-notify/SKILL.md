---
name: shell-notify
description: Work on shell scripts with bash-language-server and shellcheck. Use when editing, refactoring, or reviewing .sh, .bash, or .bats files, when shellcheck reports problems, or when asked to fix, lint, or check a bash or POSIX shell script.
---

# Shell

The server is bash-language-server, and it is read-only: it looks things up, shows shellcheck findings, and you make every change. It has no implementations or call hierarchy, and it does not check zsh.

When the `shell-scripts` skill is available, load it before you fix a script, and follow its rules.

## Use the server before you search

Before you rename a function or change its arguments, run findReferences. Shell has no compiler, so a missed call fails at run time.

## The bugs that bite

- Quote every expansion unless you have a stated reason not to: `"$var"`, `"$@"`, `"${list[@]}"`.
- Match the shebang. A `#!/bin/sh` script cannot use arrays, `[[ ]]`, or `read -d`.
- `set -e` does not fire inside an `if` test or on the left side of `||`.
- Never add a bare `# shellcheck disable=`. Name the code, and say why the tool is wrong.
- Fix by severity: `error`, then `warning`, then `info`. A wipe of the wrong folder is only a warning to shellcheck.

## How feedback reaches you

The language server sends diagnostics on its own after an Edit or Write. They can arrive one tool call later, and at most ten are shown at a time. A file changed by a Bash command or a script is not re-read by the server, so its diagnostics may be stale: change files with Edit or Write, and trust the gate script over an old diagnostic.

## Check once, at the end

Do not run linters or project-wide checks while you are still editing. When all edits are done, run the gate script once, from the main session, with nothing else heavy running:

```sh
"${CLAUDE_PLUGIN_ROOT}/scripts/shell-gate.sh"
```

It checks the uncommitted files of the current git repository. Exit status `0` means clean, `1` means problems were found, and `2` means part of the check could not run, which is never a pass. Fix what it reports and run it again. A subagent does not run it: it reports the files it changed, and the main session checks them.

The gate runs `shellcheck` on each changed shell file, including scripts found by their shebang.
