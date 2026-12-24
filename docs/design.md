# Design

A SpacetimeDB module is a WebAssembly binary that exports a small set of entry points and
imports SpacetimeDB's host functions. This platform compiles a Roc app into one: `roc build`
links the app with a Rust host, and `spacetime publish --bin-path` deploys the resulting
module.

## Division of responsibilities

- **Roc owns everything typed**: rows, keys, reducer arguments, and BSATN, the binary format
  used across the boundary. App code works with Roc types and never touches raw bytes.
- **The Rust host owns everything SpacetimeDB-specific**: host functions, error codes, and the
  module definition, built with SpacetimeDB's own Rust types. That schema format still changes
  between releases, so only SpacetimeDB's crates are relied on to construct it.
- **Only bytes, strings, and small integers cross the boundary.** Very few types are shared in
  memory between Roc and Rust, and `roc glue` generates the Rust definitions for those that
  are.

## Defining types once

Roc automatically derives a parser and an encoder for any record. Because BSATN is implemented
as a Roc encoding, row types get serialization and deserialization directly from the compiler.
The table schema comes from the same derived parser: run in a "describe" mode that reads no
input bytes, it walks each field in order and records the type structure it expects.

Decoding and schema extraction share one encoding with two modes rather than two separate
encodings because a Roc type variable can carry only one `parser_for` constraint, not two.

## Explicit column and tag order

SpacetimeDB identifies columns and union variants by position, and once a table has rows, new
columns or tags can only be appended to the end. Roc orders both alphabetically, so adding a
new name could shift the positions of existing ones. Because field and variant order reflects
publication history rather than the type itself, modules declare it explicitly as a list of
names:

- **Columns belong to a table** (`Table.columns`). The column list is checked against the row
  type in both directions, so neither can change without updating the other.
- **Tags belong to a type** (`Variants`), since a single union may appear in multiple tables,
  other unions, and reducer arguments. The type's custom codec passes the tag list to the
  encoding right before calling Roc's derived codec.
- **Nested records inside a row** stay in alphabetical order. SpacetimeDB does not allow
  adding fields to nested records in existing tables, so custom ordering would add no benefit.

## Compile-time checks

A mistake in how an app describes its database is an error from `roc check`, however the app is
written. There are two layers:

- **Types, for what a type can say.** `requires` says what an app provides, and `where` clauses
  say what a type must support. A type with no SpacetimeDB equivalent fails here, because the
  BSATN encoding defines no method for it.
- **Evaluation, for what depends on names and lists:** that a column exists, that a key has its
  column's type, that a tag order matches its union. The platform turns the type into data by
  running its derived parser in a mode that records what it is asked for, checks that data with
  ordinary Roc code, and uses `crash` to name the mistake. Roc evaluates top-level constants at
  compile time, so the crash is a compile error.

The second layer only works if Roc evaluates the check, and it can skip a constant the app has
not annotated. So the platform builds the module's description from `database` in a constant of
its own. That covers everything in `database`, and nothing that is left out of it.

## Reaching tables through the context

A reducer uses a table through its context, as `ctx.db`, like in SpacetimeDB's own languages.
The definition of a table (`Table`) has no operations that read or write it. Those belong to
`Rows`, `Key`, and `UniqueKey`, which an app can only combine with the record builder
`{ ... }.Tables`. The builder makes the record that becomes `ctx.db` and, from the same parts,
the list of tables the module declares.

So the two cannot disagree: a reducer that uses a table the module does not declare is a type
error. If tables were global values and `database` listed them separately, a forgotten table
would only show when a reducer first used it, because the platform cannot see what a reducer's
body does.

Whether keys sit beside their tables (`ctx.db.note_by_id`) or under them
(`ctx.db.notes.by_id`) is up to the app, because a builder can contain other builders.

## Runtime errors

At runtime, bugs that should never happen in a valid module (such as a missing table or a row
that fails to decode) trap the reducer with a log message instead of forcing app code to
handle them. Expected runtime outcomes (such as a unique constraint violation or a missing
row) are returned as a `Try`.

## Licenses

The SpacetimeDB server, CLI, and `core` and `schema` crates are under the Business Source
License. The module crates (`spacetimedb-bindings-sys`, `spacetimedb-lib`, `spacetimedb-sats`,
`spacetimedb-primitives`) are under the Apache License 2.0. The host depends only on the
Apache-licensed crates, so neither this platform nor any module built with it contains
BSL-licensed code. Running the SpacetimeDB server is still subject to its license.
