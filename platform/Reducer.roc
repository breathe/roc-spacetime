import Bsatn
import Identity
import Option
import Shape
import Timestamp

## A function clients call to change the database, in one transaction: `Ok` commits all it
## did, and `Err` or a crash undoes it and gives the caller the message. `db` is the type of
## the app's tables, which a reducer reaches only as `ctx.db`.
Reducer(db) := {
	name : Str,
	lifecycle : U8,
	params : Shape,
	run! : Ctx(db), Shape, List(U8) => Try({}, Str),
}.{

	## The tables, who called, when, and by which connection, if by one.
	Ctx(db) : { db : db, sender : Identity, at : Timestamp, connection : Option(U128) }

	Def : { name : Str, lifecycle : U8, params : List(U8) }

	## `args` is a record, a parameter for each field, in the alphabetical order of their names.
	new : Str, (Ctx(db), args => Try({}, Str)) -> Reducer(db)
		where [args.parser_for : Bsatn -> (Bsatn.State -> Try({ value : args, rest : Bsatn.State }, Bsatn.Problem))]
	new = |name, body!| {
		Args : args
		{
			name,
			lifecycle: 0,
			params: Shape.record(Shape.fields(Bsatn.describe("Reducer `${name}`", Args.parser_for(Bsatn.Bsatn)))),
			run!: |ctx, shape, bytes|
				match Bsatn.from_bytes(bytes, shape) {
					Ok(args) => body!(ctx, args)
					Err(_) => Err("the arguments of ${name} could not be read")
				},
		}
	}

	## Gives the tags of the union in this argument this order, as `Table.tags` does.
	tags : Reducer(db), Str, List(Str) -> Reducer(db)
	tags = |reducer, argument, names| {
		what = "Reducer `${reducer.name}`, argument `${argument}`"
		fields = match reducer.params {
			Product(parts) => parts
			_ => []
		}
		if !fields.any(|{ name, .. }| name == argument) {
			crash "${what}: there is no such argument with a union in it"
		}
		{
			..reducer,
			params: Shape.Product(
				fields.map(
					|field|
						if field.name == argument {
							{ ..field, shape: Shape.in_order({ what, call: ".tags(\"${argument}\", ...)" }, field.shape, names) }
						} else {
							field
						},
				),
			),
		}
	}

	## Runs once, when the module is first published.
	init : (Ctx(db) => Try({}, Str)) -> Reducer(db)
	init = |body!| on_event("init", 1, body!)

	on_connect : (Ctx(db) => Try({}, Str)) -> Reducer(db)
	on_connect = |body!| on_event("on_connect", 2, body!)

	on_disconnect : (Ctx(db) => Try({}, Str)) -> Reducer(db)
	on_disconnect = |body!| on_event("on_disconnect", 3, body!)

	## The same reducer, given its tables.
	bind : Reducer(db), db -> Reducer({})
	bind = |{ name, lifecycle, params, run! }, db| { name, lifecycle, params, run!: |{ at, connection, sender, .. }, shape, bytes| run!({ at, connection, db, sender }, shape, bytes) }

	def : Reducer(db) -> Def
	def = |reducer| { name: reducer.name, lifecycle: reducer.lifecycle, params: Shape.to_type(reducer.params) }

	call! : Reducer({}), Ctx({}), List(U8) => Try({}, Str)
	call! = |{ params, run!, .. }, ctx, bytes| run!(ctx, params, bytes)
}

# The type of a record with no fields.
on_event : Str, U8, (Reducer.Ctx(db) => Try({}, Str)) -> Reducer(db)
on_event = |name, number, body!| { name, lifecycle: number, params: Shape.record([]), run!: |ctx, _, _| body!(ctx) }
