app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table

# Refused: "Open" is in the order twice.
Task : { id : U64, state : [Open, Waiting(U32), Closed(Str), Cancelled] }

tasks : Table(Task)
tasks = Table.public("task").tags(|row| row.state, ["Open", "Waiting", "Closed", "Cancelled", "Open"])

database = tasks.rows().reducers([])
