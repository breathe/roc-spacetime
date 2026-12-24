app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table

# Refused: "name" has no place in the order.
Person : { id : U64, name : Str, age : U8 }

rows : Table(Person)
rows = Table.public("person").columns(["id", "age"])

database = { tables: [rows.def()], reducers: [] }
