# Design

A SpacetimeDB module is a WebAssembly file that exports a few functions and imports the
database's. This platform makes one of a Roc app: `roc build` links the app with a host
written in Rust, and `spacetime publish --bin-path` takes the result.

## What is whose

- **Roc has everything that is typed**: rows, keys, arguments, and BSATN, the format they
  cross in. An app is written against Roc types and never sees bytes.
- **The host has everything that is SpacetimeDB's**: its functions, its errors, and the
  module definition, built with SpacetimeDB's own types. That format still changes from
  release to release, and only their crate knows it.
- **Between them are bytes, strings and small numbers.** Little is laid out in memory by both
  sides, and `roc glue` writes the Rust for what is.

## A type is said once

Roc derives a parser and an encoder for any record. BSATN is given as an encoding, so rows
get their codec from the compiler. The schema comes from the same derived parser: run in a
mode that reads nothing, it asks for each field in turn, and what it asked for is the type.

It is one encoding with two modes, and not two encodings, because a type variable in Roc can
have one `parser_for` constraint and not two.

## Order is said, and not derived

SpacetimeDB finds a column and a tag by position, and in a database that has rows only the end
of either may grow. Roc numbers both by the alphabet, so a new name would move the old ones.
Which came first is not in the type: it is the history of what was published. So it is
written in the module, as a list of names.

- **Columns belong to a table** (`Table.columns`). The list is held to the row's type both
  ways, so neither can change without the other.
- **Tags belong to a type** (`Variants`), because one union may be in many rows, in other
  unions and in arguments. The type's own codec gives the list to the encoding just before the
  codec Roc derived runs.
- **Records inside a row** stay alphabetical. SpacetimeDB lets them have no new field at all,
  so another order would gain nothing.

## Mistakes are found by the build

Tables and keys are constants, and Roc evaluates constants when it compiles. So what a table
says of its columns is checked with an ordinary `crash`, which is then a compile error that
names the column. A type with no equal in SpacetimeDB is refused earlier still: the encoding
has no method for it.

What only a mistake can cause when the module runs (a table that is not there, a row that
cannot be read) stops the reducer with a line in the log, and is not an error to handle. What
an app may act on (a value that must be unique and is not, a row not found) is a `Try`.

## Licenses

The SpacetimeDB server, its command line and its `core` and `schema` crates are under the
Business Source License. The crates a module is made with (`spacetimedb-bindings-sys`,
`spacetimedb-lib`, `spacetimedb-sats`, `spacetimedb-primitives`) are under the Apache
License 2.0. The host uses only the second kind, so neither the platform nor a module built
with it contains the first. Whoever runs the server is still held to its license.
