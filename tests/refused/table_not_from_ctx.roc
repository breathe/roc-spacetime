app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Reducer
import stdb.Rows
import stdb.Table
import stdb.Tables

# Refused: a table is used as it was defined, and not from `ctx.db`, so nothing says that the
# module has it.
Note : { id : U64, text : Str }

Tally : { id : U64, total : U64 }

notes : Table(Note)
notes = Table.public("note").primary_key(|row| row.id)

tallies : Table(Tally)
tallies = Table.public("tally").primary_key(|row| row.id)

database = notes.rows().reducers([Reducer.new("count", count!)])

count! : Reducer.Ctx(Rows(Note)), {} => Try({}, Str)
count! = |_, {}| if (tallies.count!() > 0) Ok({}) else Err("none")
