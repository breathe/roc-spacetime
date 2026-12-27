app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Reducer
import stdb.Table

# Refused: "agee" is not a column.
Person : { id : U64, age : U8 }

people : Table(Person)
people = Table.public("person").index(|row| row.agee)

database = people.rows().reducers([])
