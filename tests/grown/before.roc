app [database] { stdb: platform "../../platform/main.roc" }

# The module as it is first published.
import stdb.Key
import stdb.Log
import stdb.Reducer
import stdb.Rows
import stdb.Table
import stdb.Tables
import stdb.UniqueKey

Task : { id : U64, name : Str, state : State, kind : [Feature, Chore], log : List(Change) }

State : [Open, Waiting(U32)]

Change : [Moved(State), Named(Str)]

tasks : Table(Task)
tasks = Table.public("task").columns(["name", "id", "state", "kind", "log"]).primary_key(|row| row.id).index(|row| row.name).index(|row| row.kind)

Db : { tasks : Rows(Task), by_id : UniqueKey(Task, U64), by_name : Key(Task, Str), by_kind : Key(Task, [Chore, Feature]) }

Ctx : Reducer.Ctx(Db)

tables : Tables(Db)
tables = { tasks: tasks.rows(), by_id: tasks.unique_key(|row| row.id), by_name: tasks.key(|row| row.name), by_kind: tasks.key(|row| row.kind) }.Tables

database = tables.reducers([Reducer.new("put", put!), Reducer.new("say", say!)])

put! : Ctx, { id : U64, state : State } => Try({}, Str)
put! = |ctx, { id, state }| {
	_ = ctx.db.by_id.delete!(id)
	ctx.db.tasks.insert!({ id, name: "a task", state, kind: if (id == 1) Feature else Chore, log: [Named("x"), Moved(state)] }).map_ok(|_| {}).map_err(|_| "taken")
}

say! : Ctx, {} => Try({}, Str)
say! = |ctx, {}| {
	for task in ctx.db.by_name.filter!("a task") {
		Log.info!(told(task))
	}
	Log.info!("features: ${Str.join_with(ctx.db.by_kind.filter!(Feature).map(|{ id, .. }| id.to_str()), ", ")}")
	Log.info!("moves: ${Str.join_with(ctx.db.tasks.all!().join_map(|{ log, .. }| log).keep_if(|change| change != Named("x")).map(moved), ", ")}")
	Ok({})
}

told : Task -> Str
told = |task|
	match task.state {
		Open => "${task.id.to_str()} is open"
		Waiting(days) => "${task.id.to_str()} waits ${days.to_str()} days"
	}

moved : Change -> Str
moved = |change|
	match change {
		Moved(Open) => "to open"
		Moved(Waiting(days)) => "to wait ${days.to_str()}"
		Named(name) => name
	}
