platform "roc-spacetime"
	requires {
		database : Database
	}
	exposes [Bsatn, Database, Filter, Identity, Key, Log, Option, Reducer, Rows, Shape, Table, Tables, Timestamp, UniqueKey, View]
	packages {}
	provides {
		"roc_call_reducer": call_reducer_for_host!,
		"roc_describe_module": describe_for_host,
		"roc_view_sql": view_sql_for_host,
	}
	hosted {
		"roc_stdb_index_delete": Host.index_delete!,
		"roc_stdb_index_scan": Host.index_scan!,
		"roc_stdb_index_update": Host.index_update!,
		"roc_stdb_log": Host.log!,
		"roc_stdb_table_count": Host.table_count!,
		"roc_stdb_table_insert": Host.table_insert!,
		"roc_stdb_table_scan": Host.table_scan!,
	}
	targets: {
		inputs_dir: "targets/",
		wasm32: {
			inputs: ["libhost.a", app],
			output: Shared,
			exports: ["__describe_module__", "__call_reducer__", "__call_view_anon__"],
			# What Rust gives a module. Every instance the server keeps has a stack of its own.
			initial_stack_size: 1048576,
		},
	}

import Bsatn
import Database
import Filter
import Host
import Identity
import Key
import Log
import Option
import Reducer
import Rows
import Shape
import Table
import Tables
import Timestamp
import UniqueKey
import View

## The module, as BSATN of the host's `ModuleDesc`.
describe_for_host : () -> List(U8)
describe_for_host = || described

## A constant and not in the function, so that Roc makes it when it checks the app: a table or
## a reducer that cannot be described is an error then, whether or not the app annotates it.
described : List(U8)
described = Bsatn.to_bytes({ reducers: database.reducers.map(Reducer.def), tables: database.tables, views: database.views.map(View.def) }, Shape.plain)

## The query of a view, by its place in the module's list.
view_sql_for_host : U32 -> Str
view_sql_for_host = |number|
	match database.views.get(number.to_u64()) {
		Ok(view) => View.sql(view)
		Err(OutOfBounds) => ""
	}

Call : { at : Timestamp, connection : Option(U128), reducer : U32, sender : Identity }

## `call` is BSATN of a `Call`, and `args` the reducer's arguments as the client sent them.
call_reducer_for_host! : List(U8), List(U8) => Try({}, Str)
call_reducer_for_host! = |call_bytes, args| {
	# Its `Option` is of a number, so there is no union to look up.
	call : Try(Call, Bsatn.Problem)
	call = Bsatn.from_bytes(call_bytes, Shape.plain)
	match call {
		Ok({ at, connection, reducer, sender }) =>
			match database.reducers.get(reducer.to_u64()) {
				Ok(found) => Reducer.call!(found, { at, connection, db: {}, sender }, args)
				Err(OutOfBounds) => Err("the module has no reducer number ${reducer.to_str()}")
			}
		Err(_) => Err("the host's call could not be read")
	}
}
