# Agent instructions

- Commands run in the flake's development shell, which pins Roc, SpacetimeDB and Rust. In
  Claude Code the `SessionStart` hook in `.claude/settings.json` loads it before every Bash
  command; elsewhere, use `provable shell -- <command>` or `nix develop --command <command>`.
- Roc changes every day and so does what is written of it. Its syntax and builtins are those
  of the pinned nightly: read them in that build's source (`nix/roc_rust_glue.nix` has the
  address), under `docs/langref` and `src/build/roc/Builtin.roc`, and not from memory.
- `provable prove` runs the checks the flake declares and reuses a pass until something they
  read changes. A new file must be known to Git before Nix sees it: `git add -N FILE`.
- The check `modules` starts a SpacetimeDB server, which asks macOS for its network settings.
  Claude Code's sandbox refuses that and the server panics ("Attempted to create a NULL
  object"), so that check is run outside it. provable confines it all the same.
- After a change to `host/`, run `scripts/build_host.sh` before `roc build`. After a change to
  `platform/Host.roc`, to what `platform/main.roc` provides or to the pinned Roc, run
  `scripts/generate_glue.sh`.
- The host uses only the parts of SpacetimeDB under the Apache License (docs/design.md,
  Licenses). Read a crate's LICENSE before adding it.
- Before changing a document, run `provable guide docs` and follow it.
- Before a commit lands: check, commit, then `provable admit --only-judge main`.
