import Bsatn
import Host
import Key
import Shape

## A `Key` on a column no two rows share, so it can also say which row to replace.
UniqueKey(row, column) :: { key : Key(row, column), table : Str, index : Str, shape : Shape }.{

	## For the platform's own modules.
	new : { key : Key(row, column), table : Str, index : Str, shape : Shape } -> UniqueKey(row, column)
	new = |{ key, table, index, shape }| { key, table, index, shape }

	find! : UniqueKey(row, column), column => Try(row, [NotFound])
		where [
			row.parser_for : Bsatn -> (Bsatn.State -> Try({ value : row, rest : Bsatn.State }, Bsatn.Problem)),
			column.encoder_for : Bsatn -> (column, Bsatn.Out -> Try(Bsatn.Out, [])),
		]
	find! = |{ key, .. }, value| Key.find!(key, value)

	## Whether there was such a row to delete.
	delete! : UniqueKey(row, column), column => Bool
		where [column.encoder_for : Bsatn -> (column, Bsatn.Out -> Try(Bsatn.Out, []))]
	delete! = |{ key, .. }, value| Key.delete!(key, value) > 0

	## Puts `row` in the place of the row that has the same value in this column.
	update! : UniqueKey(row, column), row => Try({}, [NotFound, AlreadyExists])
		where [row.encoder_for : Bsatn -> (row, Bsatn.Out -> Try(Bsatn.Out, []))]
	update! = |{ table, index, shape, .. }, row|
		match Host.index_update!(table, index, Bsatn.to_bytes(row, shape)) {
			0 => Ok({})
			12 => Err(AlreadyExists)
			_ => Err(NotFound)
		}
}
