app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table

# Refused: this is not a column but something made of one.
Person : { id : U64, name : Str }

people : Table(Person)
people = Table.public("person").index(|p| p.id + 1)

database = people.rows().reducers([])
