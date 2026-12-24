app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Log
import stdb.Reducer
import stdb.Table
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

by_id : UniqueKey(Person, U64)
by_id = people.unique_key("id")

database : { tables : List(Table.Def), reducers : List(Reducer) }
database = {
	tables: [people.def()],
	reducers: [
		Reducer.new("add", add!),
		Reducer.new("ban", ban!),
		Reducer.new("birthday", birthday!),
		Reducer.new("remove", remove!),
	],
}

add! : Reducer.Ctx, { name : Str, age : U8 } => Try({}, Str)
add! = |ctx, { name, age }| {
	if name.is_empty() {
		return Err("a person needs a name")
	}
	match people.insert!({ id: 0, name, age, added: ctx.at, standing: Standing.Member }) {
		Ok(person) => {
			Log.info!("${ctx.sender.to_str()} added ${person.name} as ${person.id.to_str()}")
			Ok({})
		}
		Err(AlreadyExists) => Err("there is such a person")
	}
}

birthday! : Reducer.Ctx, { id : U64 } => Try({}, Str)
birthday! = |_, { id }|
	match by_id.find!(id) {
		Ok({ standing: Standing.Banned(why), .. }) => Err("no birthday for who is banned: ${why}")
		Ok(person) => by_id.update!({ ..person, age: person.age + 1 }).map_err(|_| "the person could not be updated")
		Err(NotFound) => Err("there is no person ${id.to_str()}")
	}

ban! : Reducer.Ctx, { id : U64, why : Str } => Try({}, Str)
ban! = |_, { id, why }|
	match by_id.find!(id) {
		Ok(person) => by_id.update!({ ..person, standing: Standing.Banned(why) }).map_err(|_| "the person could not be updated")
		Err(NotFound) => Err("there is no person ${id.to_str()}")
	}

remove! : Reducer.Ctx, { id : U64 } => Try({}, Str)
remove! = |_, { id }| if (by_id.delete!(id)) Ok({}) else Err("there is no person ${id.to_str()}")
