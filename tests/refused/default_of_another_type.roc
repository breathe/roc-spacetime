app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table

# Refused: the default is a Str, and the column a U8.
Person : { id : U64, age : U8 }

rows : Table(Person)
rows = Table.public("person").default(|row| row.age, "old")

database = rows.rows().reducers([])
