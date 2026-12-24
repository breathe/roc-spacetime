import Bsatn
import Host
import Key
import UniqueKey

## A table whose rows are the record `row`, so its columns are said once, as a Roc type.
##
## A table is a constant, and Roc works constants out when it compiles: a column that is not
## there, or a key of another type than its column, stops the build.
##
## Columns are in the alphabetical order of their names, since a Roc record has no order, until
## `columns` gives them another.
Table(row) := {
	name : Str,
	is_public : Bool,
	type : List(U8),
	columns : List(Bsatn.Column),
	order : List(Str),
	defaults : List(Default),
	primary_key : List(Str),
	auto_inc : List(Str),
	unique : List(Str),
	indexed : List(Str),
}.{

	Default : { column : Str, value : List(U8) }

	## What the platform is told of a table: the same, without its row's type.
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

	## A table only the module and the database's owner can read.
	private : Str -> Table(row)
		where [row.parser_for : Bsatn -> (Bsatn.State -> Try({ value : row, rest : Bsatn.State }, Bsatn.Problem))]
	private = |name| {
		Row : row
		parse = Row.parser_for(Bsatn.Bsatn)
		row = Bsatn.describe({ what: "Table `${name}`", part: "column" }, parse)
		if row.columns.is_empty() {
			crash "the rows of ${name} must be a record with at least one field"
		}
		{ name, is_public: False, type: row.type, columns: row.columns, order: [], defaults: [], primary_key: [], auto_inc: [], unique: [], indexed: [] }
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
			type = Table.column_type(table, name)
			if $columns.any(|column| column.name == name) {
				crash "${table.name}.columns names ${name} twice"
			}
			$columns = $columns.append({ name, type })
		}
		match table.columns.find_first(|{ name, .. }| !names.contains(name)) {
			Ok({ name, .. }) => {
				crash "${table.name}.columns does not say where ${name} goes: a new column goes last"
			}
			Err(NotFound) => {}
		}
		{ ..table, columns: $columns, type: Bsatn.record_type($columns), order: names }
	}

	## What this column is in rows that were stored before there was such a column.
	default : Table(row), Str, column -> Table(row)
		where [
			column.encoder_for : Bsatn -> (column, Bsatn.Out -> Try(Bsatn.Out, [])),
			column.parser_for : Bsatn -> (Bsatn.State -> Try({ value : column, rest : Bsatn.State }, Bsatn.Problem)),
		]
	default = |table, column, value| {
		Column : column
		parse = Column.parser_for(Bsatn.Bsatn)
		if Table.column_type(table, column) != Bsatn.describe({ what: "The default of `${table.name}.${column}`", part: "field" }, parse).type {
			crash "the default of ${table.name}.${column} is not of the column's type"
		}
		{ ..table, defaults: table.defaults.append({ column, value: Bsatn.to_bytes(value, []) }) }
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
		type = Table.column_type(table, column)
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
		_ = Table.column_type(table, column)
		{ ..table, indexed: table.indexed.append(column) }
	}

	## Finds rows by an indexed column. Its type is the annotation's, and is held to the row's.
	key : Table(row), Str -> Key(row, column)
		where [column.parser_for : Bsatn -> (Bsatn.State -> Try({ value : column, rest : Bsatn.State }, Bsatn.Problem))]
	key = |table, column| {
		Column : column
		parse = Column.parser_for(Bsatn.Bsatn)
		if !table.indexed.contains(column) {
			crash "${table.name}.${column} has no index: declare it with `index`, `unique` or `primary_key`"
		}
		if Table.column_type(table, column) != Bsatn.describe({ what: "The key of `${table.name}.${column}`", part: "field" }, parse).type {
			crash "the key of ${table.name}.${column} is not of the column's type"
		}
		{ table: table.name, index: "${table.name}_${column}_idx_btree", order: table.order }
	}

	unique_key : Table(row), Str -> UniqueKey(row, column)
		where [column.parser_for : Bsatn -> (Bsatn.State -> Try({ value : column, rest : Bsatn.State }, Bsatn.Problem))]
	unique_key = |table, column| {
		if !table.unique.contains(column) {
			crash "${table.name}.${column} is not unique: declare it with `unique` or `primary_key`"
		}
		{ key: Table.key(table, column), table: table.name, index: "${table.name}_${column}_idx_btree", order: table.order }
	}

	## The row as it was stored, with what `auto_inc` gave it.
	insert! : Table(row), row => Try(row, [AlreadyExists])
		where [
			row.encoder_for : Bsatn -> (row, Bsatn.Out -> Try(Bsatn.Out, [])),
			row.parser_for : Bsatn -> (Bsatn.State -> Try({ value : row, rest : Bsatn.State }, Bsatn.Problem)),
		]
	insert! = |table, row| {
		positions = table.columns.map_with_index(|{ name, .. }, at| if (table.auto_inc.contains(name)) [at.to_u8_wrap()] else []).join()
		stored = Host.table_insert!(table.name, Bsatn.to_bytes(row, table.order), table.type, positions)
		if stored.code == 0 {
			match Bsatn.from_bytes(stored.row, table.order) {
				Ok(value) => Ok(value)
				Err(_) => {
					crash "the row stored in ${table.name} is not of its type"
				}
			}
		} else {
			Err(AlreadyExists)
		}
	}

	## Every row, in no promised order.
	all! : Table(row) => List(row)
		where [row.parser_for : Bsatn -> (Bsatn.State -> Try({ value : row, rest : Bsatn.State }, Bsatn.Problem))]
	all! = |table|
		match Bsatn.all_from_bytes(Host.table_scan!(table.name), table.order) {
			Ok(rows) => rows
			Err(_) => {
				crash "the rows of ${table.name} are not of its type"
			}
		}

	count! : Table(row) => U64
	count! = |table| Host.table_count!(table.name)

	## For the module's list of tables, whose items must be of one type.
	def : Table(row) -> Def
	def = |table| {
		match table.defaults.find_first(|{ column, .. }| table.unique.contains(column) or table.auto_inc.contains(column)) {
			Ok({ column, .. }) => {
				crash "${table.name}.${column} is unique or auto_inc, so it cannot have a default"
			}
			Err(NotFound) => {}
		}
		{
			name: table.name,
			is_public: table.is_public,
			type: table.type,
			defaults: table.defaults,
			primary_key: table.primary_key,
			auto_inc: table.auto_inc,
			unique: table.unique,
			indexed: table.indexed,
		}
	}

	column_type : Table(row), Str -> List(U8)
	column_type = |table, column|
		match table.columns.find_first(|{ name, .. }| name == column) {
			Ok({ type, .. }) => type
			Err(NotFound) => {
				crash "${table.name} has no column ${column}"
			}
		}
}
