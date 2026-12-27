import Bsatn
import Host
import Shape

## An index on one column of a table: how rows are found without reading them all. Made by
## `Table.key` or `Table.unique_key`.
Key(row, column) :: { index : Str, row : Shape, column : Shape }.{

	## For the platform's own modules.
	new : { index : Str, row : Shape, column : Shape } -> Key(row, column)
	new = |{ index, row, column }| { index, row, column }

	## Every row whose column is `value`.
	filter! : Key(row, column), column => List(row)
		where [
			row.parser_for : Bsatn -> (Bsatn.State -> Try({ value : row, rest : Bsatn.State }, Bsatn.Problem)),
			column.encoder_for : Bsatn -> (column, Bsatn.Out -> Try(Bsatn.Out, [])),
		]
	filter! = |{ index, row, column }, value| {
		match Bsatn.all_from_bytes(Host.index_scan!(index, Bsatn.to_bytes(value, column)), row) {
			Ok(rows) => rows
			Err(_) => {
				crash "rows found by ${index} are not of the table's type"
			}
		}
	}

	## The first row whose column is `value`: the only one, when the key is unique.
	find! : Key(row, column), column => Try(row, [NotFound])
		where [
			row.parser_for : Bsatn -> (Bsatn.State -> Try({ value : row, rest : Bsatn.State }, Bsatn.Problem)),
			column.encoder_for : Bsatn -> (column, Bsatn.Out -> Try(Bsatn.Out, [])),
		]
	find! = |key, value| Key.filter!(key, value).first().map_err(|_| NotFound)

	## Deletes every row whose column is `value`, and says how many there were.
	delete! : Key(row, column), column => U32
		where [column.encoder_for : Bsatn -> (column, Bsatn.Out -> Try(Bsatn.Out, []))]
	delete! = |{ index, column, .. }, value| Host.index_delete!(index, Bsatn.to_bytes(value, column))
}
