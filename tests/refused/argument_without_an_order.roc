app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Reducer

# Refused: the tags of `state` have no order. Nothing here is annotated but the reducer's
# body, so it is the platform that has Roc look.
database = { tables: [], reducers: [Reducer.new("close_task", close_task!)] }

close_task! : Reducer.Ctx, { state : [Open, Done] } => Try({}, Str)
close_task! = |_, _| Ok({})
