app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table

# Refused: the tags of `state` have no order.
Task : { id : U64, state : [Open, Done] }

rows : Table(Task)
rows = Table.public("task")

database = { tables: [rows.def()], reducers: [] }
