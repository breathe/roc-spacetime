## Rows clients can read and subscribe to, that SpacetimeDB finds with a query. Made by
## `Table.view`, and given to the app by `Database.with_views`.
View :: { name : Str, sql : Str, table : Str }.{

	## `table` is the one whose rows these are.
	Def : { name : Str, table : Str }

	## For the platform's own modules.
	new : { name : Str, sql : Str, table : Str } -> View
	new = |{ name, sql: query, table }| { name, sql: query, table }

	def : View -> Def
	def = |{ name, table, .. }| { name, table }

	sql : View -> Str
	sql = |view| view.sql
}
