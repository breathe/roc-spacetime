import Reducer

## What an app is: its tables, and the reducers that change them. `Tables.reducers` makes it,
## so its tables are the ones its reducers can reach.
Database := { tables : List(Def), reducers : List(Reducer({})) }.{

	Default : { column : Str, value : List(U8) }

	Def : {
		name : Str,
		is_public : Bool,
		type : List(U8),
		defaults : List(Default),
		primary_key : List(Str),
		auto_inc : List(Str),
		unique : List(Str),
		indexed : List(Str),
	}
}
