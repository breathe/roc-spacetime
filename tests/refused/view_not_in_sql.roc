app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table

# Refused: SpacetimeDB's SQL cannot look into a string.
Person : { id : U64, name : Str }

people : Table(Person)
people = Table.public("person")

is_a : Person -> Bool
is_a = |p| p.id > 0 and p.name.starts_with("A")

database = people.rows().reducers([]).with_views([people.view("a", is_a)])
