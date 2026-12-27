import Bsatn
import Database
import Rows
import Shape
import Key
import Tables
import UniqueKey

## A table whose rows are the record `row`, so its columns are said once, as a Roc type.
##
## A table is a constant, and Roc works constants out when it compiles: a column that is not
## there, or a key of another type than its column, stops the build.
##
## Columns are in the alphabetical order of their names, since a Roc record has no order, until
## `columns` gives them another. So are the tags of a union, until `tags` does.
Table(row) := {
	name : Str,
	is_public : Bool,
	columns : List(Column),
	defaults : List(Database.Default),
	primary_key : List(Str),
	auto_inc : List(Str),
	unique : List(Str),
	indexed : List(Str),
}.{

	## `type` is what Roc says it is, and `shape` where its tags go.
	Column : { name : Str, type : List(U8), shape : Shape }

	## A table only the module and the database's owner can read.
	private : Str -> Table(row)
		where [row.parser_for : Bsatn -> (Bsatn.State -> Try({ value : row, rest : Bsatn.State }, Bsatn.Problem))]
	private = |name| {
		Row : row
		parts = Shape.fields(Bsatn.describe("Table `${name}`", Row.parser_for(Bsatn.Bsatn))).map(|{ name: field, shape }| { name: field, type: Shape.to_type(shape), shape })
		if parts.is_empty() {
			crash "the rows of ${name} must be a record with at least one field"
		}
		{ name, is_public: False, columns: parts, defaults: [], primary_key: [], auto_inc: [], unique: [], indexed: [] }
	}

	## A table clients can read and subscribe to.
	public : Str -> Table(row)
		where [row.parser_for : Bsatn -> (Bsatn.State -> Try({ value : row, rest : Bsatn.State }, Bsatn.Problem))]
	public = |name| { ..Table.private(name), is_public: True }

	## Puts the columns in this order, which has to name each of them once. SpacetimeDB keeps
	## the columns of a table that has rows where they are, and lets a new one come only after
	## them, with a `default`. So once a table is published its order grows at the end.
	columns : Table(row), List(Str) -> Table(row)
	columns = |table, names| {
		var $columns = []
		for name in names {
			found = Table.find_column(table, name)
			if $columns.any(|column| column.name == name) {
				crash "${table.name}.columns names ${name} twice"
			}
			$columns = $columns.append(found)
		}
		match table.columns.find_first(|{ name, .. }| !names.contains(name)) {
			Ok({ name, .. }) => {
				crash "${table.name}.columns does not say where ${name} goes: a new column goes last"
			}
			Err(NotFound) => {}
		}
		{ ..table, columns: $columns }
	}

	## Gives the tags of the union in this column this order, which has to name each of them
	## once. SpacetimeDB keeps the tags of a table that has rows where they are, and lets a new
	## one come only after them. So a union needs this once it is published and a tag is added
	## that is not the last in the alphabet.
	##
	## A union may be deeper in the column: it is known by its tags.
	tags : Table(row), Str, List(Str) -> Table(row)
	tags = |table, column, names| {
		found = Table.find_column(table, column)
		if table.defaults.any(|given| given.column == column) {
			crash "${table.name}.${column} has a default from before its tags had an order: put `tags` before `default`"
		}
		shape = Shape.in_order({ what: "Table `${table.name}`, column `${column}`", call: ".tags(\"${column}\", ...)" }, found.shape, names)
		{ ..table, columns: table.columns.map(|other| if (other.name == column) { ..other, shape } else other) }
	}

	## What this column is in rows that were stored before there was such a column.
	default : Table(row), Str, column -> Table(row)
		where [
			column.encoder_for : Bsatn -> (column, Bsatn.Out -> Try(Bsatn.Out, [])),
			column.parser_for : Bsatn -> (Bsatn.State -> Try({ value : column, rest : Bsatn.State }, Bsatn.Problem)),
		]
	default = |table, column, value| {
		Value : column
		found = Table.find_column(table, column)
		if found.type != Bsatn.describe("The default of `${table.name}.${column}`", Value.parser_for(Bsatn.Bsatn)) {
			crash "the default of ${table.name}.${column} is not of the column's type"
		}
		{ ..table, defaults: table.defaults.append({ column, value: Bsatn.to_bytes(value, found.shape) }) }
	}

	## No two rows share this column, clients know a row by it, and it is indexed.
	primary_key : Table(row), Str -> Table(row)
	primary_key = |table, column| {
		if !table.primary_key.is_empty() {
			crash "${table.name} has two primary keys"
		}
		{ ..Table.unique(table, column), primary_key: [column] }
	}

	## A row inserted with 0 in this column is given the next number there.
	auto_inc : Table(row), Str -> Table(row)
	auto_inc = |table, column| {
		type = Table.find_column(table, column).type
		# The integer types, I8 to U128.
		is_integer = match type {
			[number] => number >= 6 and number <= 15
			_ => False
		}
		if !is_integer {
			crash "${table.name}.${column} is not an integer, so it cannot be auto_inc"
		}
		{ ..table, auto_inc: table.auto_inc.append(column) }
	}

	## No two rows share this column, and it is indexed.
	unique : Table(row), Str -> Table(row)
	unique = |table, column| { ..Table.index(table, column), unique: table.unique.append(column) }

	## Rows can be found by this column without reading them all.
	index : Table(row), Str -> Table(row)
	index = |table, column| {
		_ = Table.find_column(table, column)
		{ ..table, indexed: table.indexed.append(column) }
	}

	## All of the table, for reducers to read and insert into.
	rows : Table(row) -> Tables(Rows(row))
	rows = |table| {
		filled = table.columns.map_with_index(|{ name, .. }, at| if (table.auto_inc.contains(name)) [at.to_u8_wrap()] else []).join()
		Tables.one(Rows.new({ name: table.name, shape: shape_of(table), auto_inc: filled }), def_of(table))
	}

	## Finds rows by an indexed column. Its type is the annotation's, and is held to the row's.
	key : Table(row), Str -> Tables(Key(row, column))
		where [column.parser_for : Bsatn -> (Bsatn.State -> Try({ value : column, rest : Bsatn.State }, Bsatn.Problem))]
	key = |table, column| Tables.one(key_of(table, column), def_of(table))

	unique_key : Table(row), Str -> Tables(UniqueKey(row, column))
		where [column.parser_for : Bsatn -> (Bsatn.State -> Try({ value : column, rest : Bsatn.State }, Bsatn.Problem))]
	unique_key = |table, column| {
		if !table.unique.contains(column) {
			crash "${table.name}.${column} is not unique: declare it with `unique` or `primary_key`"
		}
		found = key_of(table, column)
		Tables.one(UniqueKey.new({ key: found, table: table.name, index: "${table.name}_${column}_idx_btree", shape: shape_of(table) }), def_of(table))
	}

	find_column : Table(row), Str -> Column
	find_column = |table, wanted|
		match table.columns.find_first(|{ name, .. }| name == wanted) {
			Ok(found) => found
			Err(NotFound) => {
				crash "${table.name} has no column ${wanted}"
			}
		}
}

# Of a row, whose columns are where the table has them.
shape_of : Table(row) -> Shape
shape_of = |table| Shape.record(table.columns.map(|{ name, shape, .. }| { name, shape }))

# Outside the type, so that an app cannot call it: a key reaches a reducer only by `ctx.db`.
key_of : Table(row), Str -> Key(row, column)
	where [column.parser_for : Bsatn -> (Bsatn.State -> Try({ value : column, rest : Bsatn.State }, Bsatn.Problem))]
key_of = |table, column| {
	Column : column
	found = Table.find_column(table, column)
	if !table.indexed.contains(column) {
		crash "${table.name}.${column} has no index: declare it with `index`, `unique` or `primary_key`"
	}
	if found.type != Bsatn.describe("The key of `${table.name}.${column}`", Column.parser_for(Bsatn.Bsatn)) {
		crash "the key of ${table.name}.${column} is not of the column's type"
	}
	Key.new({ index: "${table.name}_${column}_idx_btree", row: shape_of(table), column: found.shape })
}

# What the platform is told of a table: the same, without its row's type.
def_of : Table(row) -> Database.Def
def_of = |table| {
	match table.defaults.find_first(|{ column, .. }| table.unique.contains(column) or table.auto_inc.contains(column)) {
		Ok({ column, .. }) => {
			crash "${table.name}.${column} is unique or auto_inc, so it cannot have a default"
		}
		Err(NotFound) => {}
	}
	{
		name: table.name,
		is_public: table.is_public,
		type: Shape.to_type(shape_of(table)),
		defaults: table.defaults,
		primary_key: table.primary_key,
		auto_inc: table.auto_inc,
		unique: table.unique,
		indexed: table.indexed,
	}
}
