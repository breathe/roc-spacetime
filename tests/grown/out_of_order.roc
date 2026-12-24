app [database] { stdb: platform "../../platform/main.roc" }

# `before.roc` with a column more that is not last, which SpacetimeDB refuses.
import stdb.Key
import stdb.Log
import stdb.Reducer
import stdb.Table
import stdb.UniqueKey
import stdb.Variants

Task : { id : U64, name : Str, state : State, effort : U32 }

State := [Open, Waiting(U32)].{
	is_eq : _
	parser_for = |encoding| Variants.parser_for(encoding, states, |tag| State.(tag))
	encoder_for = |encoding| Variants.encoder_for(encoding, states, |State.(tag)| tag)
}

states : List(Str)
states = ["Waiting", "Open"]

tasks : Table(Task)
tasks = Table.public("task").columns(["name", "effort", "id", "state"]).default("effort", 3.U32).primary_key("id").index("name")

by_id : UniqueKey(Task, U64)
by_id = tasks.unique_key("id")

by_name : Key(Task, Str)
by_name = tasks.key("name")

database = { tables: [tasks.def()], reducers: [Reducer.new("put", put!), Reducer.new("say", say!)] }

put! : Reducer.Ctx, { id : U64, state : State } => Try({}, Str)
put! = |_, { id, state }| {
	_ = by_id.delete!(id)
	tasks.insert!({ id, name: "a task", state, effort: 5 }).map_ok(|_| {}).map_err(|_| "taken")
}

say! : Reducer.Ctx, {} => Try({}, Str)
say! = |_, {}| {
	for task in by_name.filter!("a task") {
		Log.info!(told(task))
	}
	Ok({})
}

told : Task -> Str
told = |task| task.name
