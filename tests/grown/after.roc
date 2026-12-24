app [database] { stdb: platform "../../platform/main.roc" }

# `before.roc` with columns and a tag more, all of them last, though not in the alphabet.
import stdb.Key
import stdb.Log
import stdb.Option
import stdb.Reducer
import stdb.Table
import stdb.UniqueKey
import stdb.Variants

Task : { id : U64, name : Str, state : State, asker : Option(Str), effort : U32 }

State := [Open, Waiting(U32), Closed(Str)].{
	is_eq : _
	parser_for = |encoding| Variants.parser_for(encoding, states, |tag| State.(tag))
	encoder_for = |encoding| Variants.encoder_for(encoding, states, |State.(tag)| tag)
}

states : List(Str)
states = ["Waiting", "Open", "Closed"]

tasks : Table(Task)
tasks = Table.public("task").columns(["name", "id", "state", "effort", "asker"]).default("effort", 3.U32).default("asker", nobody).primary_key("id").index("name")

by_id : UniqueKey(Task, U64)
by_id = tasks.unique_key("id")

by_name : Key(Task, Str)
by_name = tasks.key("name")

database = { tables: [tasks.def()], reducers: [Reducer.new("put", put!), Reducer.new("say", say!)] }

put! : Reducer.Ctx, { id : U64, state : State } => Try({}, Str)
put! = |_, { id, state }| {
	_ = by_id.delete!(id)
	tasks.insert!({ id, name: "a task", state, effort: 5, asker: Option.Some("Ada") }).map_ok(|_| {}).map_err(|_| "taken")
}

say! : Reducer.Ctx, {} => Try({}, Str)
say! = |_, {}| {
	for task in by_name.filter!("a task") {
		Log.info!(told(task))
	}
	Ok({})
}

told : Task -> Str
told = |task| {
	state = match task.state {
		Open => "open"
		Waiting(days) => "waiting ${days.to_str()} days"
		Closed(why) => "closed as ${why}"
	}
	asker = match task.asker {
		Some(name) => name
		None => "nobody"
	}
	"${task.id.to_str()} is ${state}, effort ${task.effort.to_str()}, asked by ${asker}"
}

nobody : Option(Str)
nobody = Option.None
