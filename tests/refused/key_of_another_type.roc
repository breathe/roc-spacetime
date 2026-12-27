app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Reducer
import stdb.Table
import stdb.Tables
import stdb.UniqueKey

# Refused: the key says Str, and the column is U64.
Person : { id : U64, age : U8 }

people : Table(Person)
people = Table.public("person").primary_key(|row| row.id)

by_id : Tables(UniqueKey(Person, Str))
by_id = people.unique_key(|row| row.id)

database = by_id.reducers([Reducer.new("find", |ctx, { id }| ctx.db.find!(id).map_ok(|_| {}).map_err(|_| "none"))])
