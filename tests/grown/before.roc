app [database] { stdb: platform "../../platform/main.roc" }

# The module as it is first published.
import stdb.Key
import stdb.Log
import stdb.Reducer
import stdb.Rows
import stdb.Table
import stdb.Tables
import stdb.UniqueKey
import stdb.Variants

Task : { id : U64, name : Str, state : State }

State := [Open, Waiting(U32)].{
	is_eq : _
	parser_for = |encoding| Variants.parser_for(encoding, states, |tag| State.(tag))
	encoder_for = |encoding| Variants.encoder_for(encoding, states, |State.(tag)| tag)
}

states : List(Str)
states = ["Waiting", "Open"]

tasks : Table(Task)
tasks = Table.public("task").columns(["name", "id", "state"]).primary_key("id").index("name")

Db : { tasks : Rows(Task), by_id : UniqueKey(Task, U64), by_name : Key(Task, Str) }

Ctx : Reducer.Ctx(Db)

tables : Tables(Db)
tables = { tasks: tasks.rows(), by_id: tasks.unique_key("id"), by_name: tasks.key("name") }.Tables

database = tables.reducers([Reducer.new("put", put!), Reducer.new("say", say!)])

put! : Ctx, { id : U64, state : State } => Try({}, Str)
put! = |ctx, { id, state }| {
	_ = ctx.db.by_id.delete!(id)
	ctx.db.tasks.insert!({ id, name: "a task", state }).map_ok(|_| {}).map_err(|_| "taken")
}

say! : Ctx, {} => Try({}, Str)
say! = |ctx, {}| {
	for task in ctx.db.by_name.filter!("a task") {
		Log.info!(told(task))
	}
	Ok({})
}

told : Task -> Str
told = |task|
	match task.state {
		Open => "${task.id.to_str()} is open"
		Waiting(days) => "${task.id.to_str()} waits ${days.to_str()} days"
	}
