app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Reducer
import stdb.Tables

# Refused: the order does not say where "Done" goes.
database = Tables.none.reducers([Reducer.new("close_task", close!).tags("state", ["Open"])])

close! : Reducer.Ctx({}), { state : [Open, Done] } => Try({}, Str)
close! = |_, _| Ok({})
