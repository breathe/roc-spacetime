app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Database
import stdb.Log
import stdb.Reducer
import stdb.Rows
import stdb.Table
import stdb.Tables
import stdb.Timestamp
import stdb.UniqueKey
import stdb.Variants

Person : { id : U64, name : Str, age : U8, added : Timestamp, standing : Standing }

# SpacetimeDB keeps tags and columns by their position, so each has an order. Both grow only
# at the end once the module is published.
Standing := [Member, Guest(Timestamp), Banned(Str)].{
	parser_for = |encoding| Variants.parser_for(encoding, standings, |tag| Standing.(tag))
	encoder_for = |encoding| Variants.encoder_for(encoding, standings, |Standing.(tag)| tag)
}

standings : List(Str)
standings = ["Member", "Guest", "Banned"]

people : Table(Person)
people =
	Table.public("person")
		.columns(["id", "name", "age", "added", "standing"])
		.primary_key("id")
		.auto_inc("id")
		.index("name")

Db : { people : Rows(Person), by_id : UniqueKey(Person, U64) }

Ctx : Reducer.Ctx(Db)

tables : Tables(Db)
tables = { people: people.rows(), by_id: people.unique_key("id") }.Tables

database : Database
database = tables.reducers([
	Reducer.new("add", add!),
	Reducer.new("ban", ban!),
	Reducer.new("birthday", birthday!),
	Reducer.new("remove", remove!),
])

add! : Ctx, { name : Str, age : U8 } => Try({}, Str)
add! = |ctx, { name, age }| {
	if name.is_empty() {
		return Err("a person needs a name")
	}
	match ctx.db.people.insert!({ id: 0, name, age, added: ctx.at, standing: Standing.Member }) {
		Ok(person) => {
			Log.info!("${ctx.sender.to_str()} added ${person.name} as ${person.id.to_str()}")
			Ok({})
		}
		Err(AlreadyExists) => Err("there is such a person")
	}
}

birthday! : Ctx, { id : U64 } => Try({}, Str)
birthday! = |ctx, { id }|
	match ctx.db.by_id.find!(id) {
		Ok({ standing: Standing.Banned(why), .. }) => Err("no birthday for who is banned: ${why}")
		Ok(person) => ctx.db.by_id.update!({ ..person, age: person.age + 1 }).map_err(|_| "the person could not be updated")
		Err(NotFound) => Err("there is no person ${id.to_str()}")
	}

ban! : Ctx, { id : U64, why : Str } => Try({}, Str)
ban! = |ctx, { id, why }|
	match ctx.db.by_id.find!(id) {
		Ok(person) => ctx.db.by_id.update!({ ..person, standing: Standing.Banned(why) }).map_err(|_| "the person could not be updated")
		Err(NotFound) => Err("there is no person ${id.to_str()}")
	}

remove! : Ctx, { id : U64 } => Try({}, Str)
remove! = |ctx, { id }| if (ctx.db.by_id.delete!(id)) Ok({}) else Err("there is no person ${id.to_str()}")
