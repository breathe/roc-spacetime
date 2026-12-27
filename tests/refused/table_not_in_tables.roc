app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Reducer
import stdb.Rows
import stdb.Table
import stdb.Tables

# Refused: `Db` has `tallies`, and `tables` does not.
Note : { id : U64, text : Str }

Tally : { id : U64, total : U64 }

notes : Table(Note)
notes = Table.public("note").primary_key(|row| row.id)

tallies : Table(Tally)
tallies = Table.public("tally").primary_key(|row| row.id)

Db : { notes : Rows(Note), drafts : Rows(Note), tallies : Rows(Tally) }

tables : Tables(Db)
tables = { notes: notes.rows(), drafts: notes.rows() }.Tables

database = tables.reducers([Reducer.new("count", count!)])

count! : Reducer.Ctx(Db), {} => Try({}, Str)
count! = |ctx, {}| if (ctx.db.tallies.count!() > 0) Ok({}) else Err("none")
