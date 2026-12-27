# roc-spacetime

> **This branch is an experiment and does not build with the Roc it pins.** It is the platform
> on the [`reify` fork of Roc](https://github.com/Karakatiza666/roc/tree/reify), as proposed in
> [#1](https://github.com/breathe/roc-spacetime/issues/1). `nix/roc.nix` still pins stock Roc,
> so entering the development shell does not download the fork; to try this, put the fork's
> `roc` on the `PATH` yourself. It was tested with one built from its source at `5d267c7`.
>
> The rest of this page describes `main`. What differs is in
> [examples/people](examples/people/main.roc): unions are plain Roc unions, columns are named
> by functions (`|row| row.id`), and a view is a Roc function that SpacetimeDB runs as SQL.

A [Roc](https://roc-lang.org) platform for writing [SpacetimeDB](https://spacetimedb.com)
modules. Each table's rows are defined as a Roc record, and the compiler derives both their
binary encoding and their database schema from that type.

> **Pre-alpha.** This is an experimental project meant for reading and trying out. Anything
> may change, so do not store data you care about. It is not affiliated with Roc or
> SpacetimeDB.

See [docs/status.md](docs/status.md) for current limitations and [docs/design.md](docs/design.md)
for how the platform is designed.

```roc
app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Database
import stdb.Reducer
import stdb.Rows
import stdb.Table
import stdb.Tables
import stdb.UniqueKey

Person : { id : U64, name : Str, age : U8 }

people : Table(Person)
people = Table.public("person").primary_key("id").auto_inc("id")

# What reducers reach as `ctx.db`.
Db : { people : Rows(Person), by_id : UniqueKey(Person, U64) }

Ctx : Reducer.Ctx(Db)

tables : Tables(Db)
tables = { people: people.rows(), by_id: people.unique_key("id") }.Tables

database : Database
database = tables.reducers([Reducer.new("add", add!), Reducer.new("birthday", birthday!)])

add! : Ctx, { name : Str, age : U8 } => Try({}, Str)
add! = |ctx, { name, age }|
	ctx.db.people.insert!({ id: 0, name, age }).map_ok(|_| {}).map_err(|_| "there is such a person")

birthday! : Ctx, { id : U64 } => Try({}, Str)
birthday! = |ctx, { id }|
	match ctx.db.by_id.find!(id) {
		Ok(person) => ctx.db.by_id.update!({ ..person, age: person.age + 1 }).map_err(|_| "not updated")
		Err(NotFound) => Err("there is no person ${id.to_str()}")
	}
```

Referencing a column that does not exist, declaring a key whose type does not match its
column, or using a type with no SpacetimeDB equivalent all fail at compile time:

```text
people = Table.public("person").index("agee")
    person has no column agee
```

## Column and tag ordering

SpacetimeDB identifies columns and union tags by position, whereas Roc records and tag unions
are unordered. Declare an explicit order before publishing any schema you plan to evolve:

```roc
Task : { id : U64, name : Str, state : State, effort : U32 }

State := [Open, Waiting(U32), Closed(Str)].{
	parser_for = |encoding| Variants.parser_for(encoding, states, |tag| State.(tag))
	encoder_for = |encoding| Variants.encoder_for(encoding, states, |State.(tag)| tag)
}

states = ["Open", "Waiting", "Closed"]

tasks : Table(Task)
tasks =
	Table.public("task")
		.columns(["id", "name", "state", "effort"])
		.primary_key("id")
		.default("effort", 1.U32)
```

- **To add a column** to a table that already has rows, append it to `columns` and provide a
  `default`. Leaving a column out of `columns` fails at compile time.
- **To add a tag** to a union, append it to its tag list. SpacetimeDB rejects new tags whose
  payload is larger than the largest existing variant. Omitting a tag does **not** fail at
  compile time; encoding a value with that tag crashes the reducer instead. See
  [docs/status.md](docs/status.md) for why.
- A table without `columns` uses alphabetical column order. Before adding a new column later,
  write that alphabetical order into `columns` first.

## Try it

With [Nix](https://nixos.org) and flakes enabled (nothing else needs to be installed):

```bash
nix develop                    # Pinned versions of Roc, SpacetimeDB, Rust, and provable
scripts/build_host.sh          # Build the Rust host once
roc build --target=wasm32 --opt=size --output=people.wasm examples/people/main.roc

spacetime start &
spacetime publish --server local --bin-path people.wasm people
spacetime call --server local people add 36 '"Ada"'
spacetime sql --server local people 'SELECT * FROM person'
```

Reducer arguments are passed in **alphabetical order** by field name because Roc records are
unordered, so `age` comes before `name`. On the CLI, union tags are camelCase (`waiting`),
while Roc and generated clients use `Waiting`.

`spacetime generate --bin-path people.wasm --lang typescript --out-dir client` generates a
typed client just like a module written in any other language.
[examples/chat](examples/chat/main.roc) demonstrates identities, optional values, nested
records, and lifecycle reducers (`init`, `on_connect`, and `on_disconnect`).

## Checks

`provable prove` runs the full test suite: Rust host tests, platform `expect` tests,
compile-fail checks, verification that the generated Rust glue matches the pinned Roc build,
publishing both examples to a real SpacetimeDB server, and schema-migration tests that add
columns and tags to populated tables. These checks have only been run on Apple Silicon so far.

## License

[MIT](LICENSE). `host/src/roc_platform_abi.rs` is produced by Roc's glue generator, and the
parts derived from Roc are under [Roc's license](https://github.com/roc-lang/roc/blob/main/LICENSE).
The SpacetimeDB server has its own license (Business Source License); see
[docs/design.md](docs/design.md#licenses).
