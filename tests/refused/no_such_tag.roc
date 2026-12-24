app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table
import stdb.Variants

# Refused: "Dune" is not a tag.
State := [Open, Done].{
	parser_for = |encoding| Variants.parser_for(encoding, ["Open", "Dune"], |tag| State.(tag))
	encoder_for = |encoding| Variants.encoder_for(encoding, ["Open", "Dune"], |State.(tag)| tag)
}

Task : { id : U64, state : State }

rows : Table(Task)
rows = Table.public("task")

database = { tables: [rows.def()], reducers: [] }
