# Status

What the code does not do yet of [design.md](design.md).

## What is whose

- An app cannot declare views, procedures, scheduled reducers, event tables or HTTP handlers.
- An index is on one column and finds equal values: no ranges, no index on several columns.
- `all!` and `filter!` read every row they find into a list before the app sees the first.
- A reducer has no source of random numbers.
- Only `aarch64-darwin` has been run. The flake pins Linux builds that nobody has tried.
- The platform is used from a checkout: there is no bundle an app can name by URL.
- How fast a reducer is, beside the same one in Rust, has not been measured.

## A type is said once

- **Tuples and `Dec` cannot be in a row.**
- A type that contains itself cannot be in a row.
- A record inside a row is named to clients by where it is (`PersonAddress`). A table named
  `person_address` beside it would have the same name, and the server would refuse the module.

## Order is said, and not derived

- **A tag left out of its union's list is found only when a value with it is written**, and not
  by the build. Roc gives an encoding no way to ask what tags a union has, as it does for the
  fields of a record. **After** it does (roc-lang/roc#14061 would).
- Arguments are in alphabetical order, so a new one may move those that clients made before it
  send.
