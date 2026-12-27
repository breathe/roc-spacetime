app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table

# Refused: "Dune" is not a tag.
Task : { id : U64, state : [Open, Waiting(U32), Closed(Str), Cancelled] }

tasks : Table(Task)
tasks = Table.public("task").tags(|row| row.state, ["Open", "Waiting", "Closed", "Dune"])

database = tasks.rows().reducers([])
