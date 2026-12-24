app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Reducer
import stdb.Table

import stdb.UniqueKey

# Refused: the key says Str, and the column is U64.
Person : { id : U64, age : U8 }

people : Table(Person)
people = Table.public("person").primary_key("id")

by_id : UniqueKey(Person, Str)
by_id = people.unique_key("id")

database = { tables: [people.def()], reducers: [Reducer.new("find", |_, { id }| by_id.find!(id).map_ok(|_| {}).map_err(|_| "none"))] }
