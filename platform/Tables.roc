import Database
import Reducer

## An app's tables. `db` is what its reducers have as `ctx.db`, and `defs` describes every
## table that something in `db` belongs to. The two are only built together, so a reducer
## cannot use a table the module does not have.
##
## Made of what `Table.rows`, `Table.key` and `Table.unique_key` give, by Roc's record builder:
## `{ people: people.rows(), person_by_id: people.unique_key("id") }.Tables`. A builder needs
## two fields. It can hold others, for an app that wants its keys under their tables.
Tables(db) :: { db : db, defs : List(Database.Def) }.{

	## For an app that has no tables.
	none : Tables({})
	none = { db: {}, defs: [] }

	## For the platform's own modules: one table's rows, or a key of it.
	one : db, Database.Def -> Tables(db)
	one = |db, def| { db, defs: [def] }

	## What the record builder calls.
	map2 : Tables(a), Tables(b), (a, b -> c) -> Tables(c)
	map2 = |a, b, combine| {
		var $defs = a.defs
		for def in b.defs {
			match $defs.find_first(|{ name, .. }| name == def.name) {
				Ok(same) => {
					if same != def {
						crash "table ${def.name} is defined in two ways: define it once, and take its rows and keys from that"
					}
				}
				Err(NotFound) => {
					$defs = $defs.append(def)
				}
			}
		}
		{ db: combine(a.db, b.db), defs: $defs }
	}

	## The app's database: these tables, and the reducers that change them.
	reducers : Tables(db), List(Reducer(db)) -> Database
	reducers = |tables, list| { tables: tables.defs, reducers: list.map(|reducer| Reducer.bind(reducer, tables.db)), views: [] }
}

# A builder in a builder, and two parts of one table, which is described once.
expect {
	def = |name| { name, is_public: True, type: [], defaults: [], primary_key: [], auto_inc: [], unique: [], indexed: [] }
	made = {
		notes: { rows: Tables.one(1.U8, def("note")), by_id: Tables.one(2.U8, def("note")) }.Tables,
		tallies: Tables.one(3.U8, def("tally")),
	}.Tables
	made.db == { notes: { rows: 1, by_id: 2 }, tallies: 3 } and made.defs == [def("note"), def("tally")]
}
