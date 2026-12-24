# Status

Gaps between the current implementation and [design.md](design.md).

## Division of responsibilities

- Apps cannot yet declare views, procedures, scheduled reducers, event tables, or HTTP
  handlers.
- Indexes only support single-column equality lookups; range queries and multi-column indexes
  are not supported.
- `all!` and `filter!` load every matching row into a list before returning anything to the
  app.
- Reducers have no source of random numbers.
- Only `aarch64-darwin` has been tested. The Nix flake pins Linux builds, but nobody has run
  them yet.
- The platform must be used from a local checkout; there is no published bundle URL yet.
- Reducer performance has not been benchmarked against an equivalent Rust module.

## Defining types once

- **Tuples and `Dec` cannot be used in a row.**
- Recursive (self-referential) types cannot be used in a row.
- Nested records inside a row are named for generated clients by their path (for example,
  `PersonAddress`). A separate table named `person_address` produces the same type name, which
  causes the server to reject the module.

## Explicit column and tag order

- **A tag omitted from its union's tag list is only caught at runtime when encoding a value
  with that tag**, not at compile time. Roc does not currently let an encoding inspect all
  tags of a union the way it does for record fields. **After** it does (roc-lang/roc#14061
  would enable this), missing tags can be rejected at compile time.
- Reducer arguments are ordered alphabetically, so adding a new argument can shift the
  positions expected by existing clients.

## Compile-time checks and runtime errors

- A mistake in a definition the app does not annotate can be reported at the platform's own
  `described` constant rather than the app's line, though the message still names the table or
  reducer. Annotating it (`database : Database`) gives the line. **After** Roc evaluates
  unannotated constants that contain functions (roc-lang/roc#14810), that will not be needed.
- **A table that reducers use but `database` does not list is only caught at runtime:** the
  module builds and publishes, and the first call that touches the table fails with
  `No such table` in the log. The platform cannot see which tables a reducer's body uses.
- A mistake in a reducer that `database` does not list may not be reported. Such a reducer is
  not part of the module, so nothing can call it.
