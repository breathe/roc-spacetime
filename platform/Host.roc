## What the host does for the platform's own modules. An app imports those and not this.
##
## Rows, keys and types cross as BSATN. Whatever can only be a mistake in the module (no
## such table, a row SpacetimeDB cannot read) stops the reducer in the host, with a message
## in the log, so what is returned here is what a module may want to act on.
Host := [].{

	## The table, the row, the row's type, and the positions of the columns SpacetimeDB may
	## fill in. The code is 0, or SpacetimeDB's number for why not; the row is as stored.
	table_insert! : Str, List(U8), List(U8), List(U8) => { code : U16, row : List(U8) }
	table_scan! : Str => List(U8)
	table_count! : Str => U64
	index_scan! : Str, List(U8) => List(U8)
	index_delete! : Str, List(U8) => U32
	index_update! : Str, Str, List(U8) => U16
	log! : U8, Str => {}
}
