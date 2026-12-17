---
name: rust-notify
description: Work on Rust with rust-analyzer and cargo clippy. Use when editing, refactoring, or reviewing .rs files, when cargo, clippy, borrow-checker, trait, or lifetime errors show up, or when asked to fix, check, or format a Rust crate or Cargo workspace.
---

# Rust

The server is rust-analyzer, and it is read-only here: it looks things up and reports errors, and you make every change.

## Use the server before you search

- Hover a binding to read the inferred type. Rust leaves most types unwritten, so the source alone does not show them.
- Before you touch a public signature, a trait method, or an enum variant, run findReferences and incomingCalls.
- Before you change a trait, run goToImplementation. Implementors often sit in files that never name the trait.

## What the live diagnostics cover

On save the server runs `cargo check` for the saved package only. It does not run clippy, and it does not check the rest of the workspace. A clean editor view is not a clean build.

## Fix the cause

- Do not add `.clone()` only to end an argument with the borrow checker. Decide which binding owns the data.
- Do not add `#[allow(...)]` unless you can say in one sentence why the lint is wrong here.
- Do not reach for `unsafe`, `unwrap()`, or `expect()` to get past a type or lifetime problem.

## How feedback reaches you

The language server sends diagnostics on its own after an Edit or Write. They can arrive one tool call later, and at most ten are shown at a time. A file changed by a Bash command or a script is not re-read by the server, so its diagnostics may be stale: change files with Edit or Write, and trust the gate script over an old diagnostic.

## Check once, at the end

Do not run linters or project-wide checks while you are still editing. When all edits are done, run the gate script once, from the main session, with nothing else heavy running:

```sh
"${CLAUDE_PLUGIN_ROOT}/scripts/rust-gate.sh"
```

It checks the uncommitted files of the current git repository. Exit status `0` means clean, `1` means problems were found, and `2` means part of the check could not run, which is never a pass. Fix what it reports and run it again. A subagent does not run it: it reports the files it changed, and the main session checks them.

The gate runs `cargo clippy --workspace --all-targets` on each workspace with a changed file.
