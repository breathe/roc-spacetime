app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Table
import stdb.Tables

# Refused: one definition of the table has an index that the other does not.
Note : { id : U64, text : Str }

notes : Table(Note)
notes = Table.public("note").primary_key(|row| row.id)

database = { notes: notes.rows(), others: notes.index(|row| row.text).rows() }.Tables.reducers([])
