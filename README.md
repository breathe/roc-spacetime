# roc-spacetime

A [Roc](https://roc-lang.org) platform for writing [SpacetimeDB](https://spacetimedb.com)
modules. A table's rows are a Roc record: the compiler derives their encoding and their
schema from it.

> **Pre-alpha.** An experiment, to read and to play with. Anything may change, so keep no data
> in it that you care about. It is not affiliated with Roc or SpacetimeDB.

What it does not do yet is in [docs/status.md](docs/status.md), and how it is meant to work in
[docs/design.md](docs/design.md).

```roc
app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Reducer
import stdb.Table
import stdb.UniqueKey

Person : { id : U64, name : Str, age : U8 }

people : Table(Person)
people = Table.public("person").primary_key("id").auto_inc("id")

by_id : UniqueKey(Person, U64)
by_id = people.unique_key("id")

database = {
	tables: [people.def()],
	reducers: [Reducer.new("add", add!), Reducer.new("birthday", birthday!)],
}

add! : Reducer.Ctx, { name : Str, age : U8 } => Try({}, Str)
add! = |_, { name, age }|
	people.insert!({ id: 0, name, age }).map_ok(|_| {}).map_err(|_| "there is such a person")

birthday! : Reducer.Ctx, { id : U64 } => Try({}, Str)
birthday! = |_, { id }|
	match by_id.find!(id) {
		Ok(person) => by_id.update!({ ..person, age: person.age + 1 }).map_err(|_| "not updated")
		Err(NotFound) => Err("there is no person ${id.to_str()}")
	}
```

A column that is not there, a key of another type than its column, and a type SpacetimeDB
has no equal of each stop the build:

```text
people = Table.public("person").index("agee")
    person has no column agee
```

## Order

SpacetimeDB keeps columns and tags by their position, and a Roc type has no order. Say one
before you publish what you mean to keep:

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

- **To add a column** to a table that has rows, put it last in `columns` and give it a
  `default`. A column without a place stops the build.
- **To add a tag**, put it last in its list. SpacetimeDB refuses one whose value takes more room
  in a row than the largest there was. A tag you leave out does **not** stop the build:
  storing a value that has it crashes the reducer. [docs/status.md](docs/status.md) says why.
- A table without `columns` has them in alphabetical order. To add one later, first write that
  order down.

## Try it

With [Nix](https://nixos.org) and flakes, and nothing else installed:

```bash
nix develop                    # Roc, SpacetimeDB, Rust and provable, at the pinned versions
scripts/build_host.sh          # once
roc build --target=wasm32 --opt=size --output=people.wasm examples/people/main.roc

spacetime start &
spacetime publish --server local --bin-path people.wasm people
spacetime call --server local people add 36 '"Ada"'
spacetime sql --server local people 'SELECT * FROM person'
```

Arguments are in the **alphabetical order** of their names, since a Roc record has no order:
`age` comes before `name`. The command line spells a tag `waiting` where Roc and generated
clients have `Waiting`.

`spacetime generate --bin-path people.wasm --lang typescript --out-dir client` writes a typed
client, as for a module in any other language. [examples/chat](examples/chat/main.roc) has
identities, optional values, records in rows, and what runs when clients come and go.

## Checks

`provable prove` runs them all: the host's tests, the platform's own expects, the modules that
must not compile, that the generated Rust is what the pinned Roc generates, both examples published to a real
server, and a table with rows that is given more columns and tags. They have been run on Apple silicon only.

## License

[MIT](LICENSE). `host/src/roc_platform_abi.rs` is written by Roc's glue generator, and what it
takes from Roc is under [Roc's license](https://github.com/roc-lang/roc/blob/main/LICENSE). The
SpacetimeDB server has its own license, the Business Source License:
[docs/design.md](docs/design.md#licenses).
