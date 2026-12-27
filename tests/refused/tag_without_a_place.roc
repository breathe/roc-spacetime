app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table

# Refused: the order does not say where "Cancelled" goes.
Task : { id : U64, state : [Open, Waiting(U32), Closed(Str), Cancelled] }

tasks : Table(Task)
tasks = Table.public("task").tags(|row| row.state, ["Open", "Waiting", "Closed"])

database = tasks.rows().reducers([])
