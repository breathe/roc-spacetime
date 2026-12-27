import Bsatn
import Host
import Shape

## All the rows of a table. Made by `Table.rows`, and a reducer has it in `ctx.db`.
Rows(row) :: { name : Str, shape : Shape, auto_inc : List(U8) }.{

	## For the platform's own modules.
	new : { name : Str, shape : Shape, auto_inc : List(U8) } -> Rows(row)
	new = |{ name, shape, auto_inc }| { name, shape, auto_inc }

	## The row as it was stored, with what `auto_inc` gave it.
	insert! : Rows(row), row => Try(row, [AlreadyExists])
		where [
			row.encoder_for : Bsatn -> (row, Bsatn.Out -> Try(Bsatn.Out, [])),
			row.parser_for : Bsatn -> (Bsatn.State -> Try({ value : row, rest : Bsatn.State }, Bsatn.Problem)),
		]
	insert! = |table, row| {
		stored = Host.table_insert!(table.name, Bsatn.to_bytes(row, table.shape), Shape.to_type(table.shape), table.auto_inc)
		if stored.code == 0 {
			match Bsatn.from_bytes(stored.row, table.shape) {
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
	all! : Rows(row) => List(row)
		where [row.parser_for : Bsatn -> (Bsatn.State -> Try({ value : row, rest : Bsatn.State }, Bsatn.Problem))]
	all! = |table|
		match Bsatn.all_from_bytes(Host.table_scan!(table.name), table.shape) {
			Ok(rows) => rows
			Err(_) => {
				crash "the rows of ${table.name} are not of its type"
			}
		}

	count! : Rows(row) => U64
	count! = |table| Host.table_count!(table.name)

}
