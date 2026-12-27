app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Database
import stdb.Log
import stdb.Reducer
import stdb.Rows
import stdb.Table
import stdb.Tables
import stdb.Timestamp
import stdb.UniqueKey
import stdb.View

Person : { id : U64, name : Str, age : U8, added : Timestamp, standing : Standing }

Standing : [Member, Guest(Timestamp), Banned(Str)]

people : Table(Person)
people =
	Table.public("person")
		.columns(["id", "name", "age", "added", "standing"])
		.primary_key(|row| row.id)
		.auto_inc(|row| row.id)
		.index(|row| row.name)

Db : { people : Rows(Person), by_id : UniqueKey(Person, U64) }

Ctx : Reducer.Ctx(Db)

tables : Tables(Db)
tables = { people: people.rows(), by_id: people.unique_key(|row| row.id) }.Tables

database : Database
database = tables.reducers([
	Reducer.new("add", add!),
	Reducer.new("ban", ban!),
	Reducer.new("birthday", birthday!),
	Reducer.new("remove", remove!),
]).with_views([adults])

# SpacetimeDB keeps this up to date for the clients that subscribe to it, by running the
# function below as SQL.
adults : View
adults = people.view("adult", is_adult)

is_adult : Person -> Bool
is_adult = |p| p.age >= 18 and p.name != "BOT"

expect is_adult({ id: 1, name: "Ada", age: 18, added: Timestamp.from_micros(0), standing: Member })

add! : Ctx, { name : Str, age : U8 } => Try({}, Str)
add! = |ctx, { name, age }| {
	if name.is_empty() {
		return Err("a person needs a name")
	}
	match ctx.db.people.insert!({ id: 0, name, age, added: ctx.at, standing: Member }) {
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
		Ok({ standing: Banned(why), .. }) => Err("no birthday for who is banned: ${why}")
		Ok(person) => ctx.db.by_id.update!({ ..person, age: person.age + 1 }).map_err(|_| "the person could not be updated")
		Err(NotFound) => Err("there is no person ${id.to_str()}")
	}

ban! : Ctx, { id : U64, why : Str } => Try({}, Str)
ban! = |ctx, { id, why }|
	match ctx.db.by_id.find!(id) {
		Ok(person) => ctx.db.by_id.update!({ ..person, standing: Banned(why) }).map_err(|_| "the person could not be updated")
		Err(NotFound) => Err("there is no person ${id.to_str()}")
	}

remove! : Ctx, { id : U64 } => Try({}, Str)
remove! = |ctx, { id }| if (ctx.db.by_id.delete!(id)) Ok({}) else Err("there is no person ${id.to_str()}")
