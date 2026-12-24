app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table
import stdb.Variants

# Refused: "Open" is in the order twice.
State := [Open, Done].{
	parser_for = |encoding| Variants.parser_for(encoding, ["Open", "Done", "Open"], |tag| State.(tag))
	encoder_for = |encoding| Variants.encoder_for(encoding, ["Open", "Done", "Open"], |State.(tag)| tag)
}

Task : { id : U64, state : State }

rows : Table(Task)
rows = Table.public("task")

database = { tables: [rows.def()], reducers: [] }
