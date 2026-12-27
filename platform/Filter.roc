## Roc functions as the platform reads them when the app is compiled: which column `|p| p.age`
## names, and what `|p| p.age >= 18` is in SpacetimeDB's SQL.
Filter := [].{

	## The column a function reads: `|p| p.age` is "age".
	column : Code(_row -> _column) -> Str
	column = |code| {
		row = code.graph().root_row()
		match row.body.end {
			Value([Node(at)]) => {
				node = row.node(at)
				match (node.op, node.args) {
					(Field(name), [Param(0)]) => name
					_ => code.refuse_or({ row: row.id, node: at }, "a column is named by reading one field of the row, as in |row| row.id", |_| "")
				}
			}
			_ => {
				crash "a column is named by reading one field of the row, as in |row| row.id"
			}
		}
	}

	## The rows of `table` that `keep` is true of, as SQL. What SpacetimeDB cannot work out
	## stops the build, where the app says it.
	sql : Str, Code.Inlined(_row -> Bool) -> Str
	sql = |table, keep| {
		row = keep.inline().root_row()
		match row.body.end {
			Value([value]) =>
				match condition(table, row, value) {
					Ok(kept) => "SELECT * FROM ${quoted(table)} WHERE ${kept}"
					Err({ node, why }) => keep.refuse_or({ row: row.id, node }, why, |_| "")
				}
			_ => {
				crash "a view's filter must be one expression"
			}
		}
	}
}

Refusal : { node : U32, why : Str }

condition : Str, Code.Row, Code.Val -> Try(Str, Refusal)
condition = |table, row, value|
	match value {
		Node(at) => {
			node = row.node(at)
			match (node.op, node.args) {
				(Prim({ owner: "Bool", method: "not", .. }), [Node(inner)]) => {
					compared = row.node(inner)
					match (compared.op, compared.args) {
						(Prim({ method: "is_eq", .. }), [a, b]) => comparison(table, row, inner, "<>", a, b)
						_ => Ok("(NOT ${condition(table, row, Node(inner))?})")
					}
				}
				(Prim({ method: "is_eq", .. }), [a, b]) => comparison(table, row, at, "=", a, b)
				(Prim({ method: "is_lt", .. }), [a, b]) => comparison(table, row, at, "<", a, b)
				(Prim({ method: "is_lte", .. }), [a, b]) => comparison(table, row, at, "<=", a, b)
				(And(rest), [first]) => joined(table, row, at, "AND", first, rest)
				(Or(rest), [first]) => joined(table, row, at, "OR", first, rest)
				(Field(_), _) => Ok("(${operand(table, row, at, value)?} = TRUE)")
				(Prim({ method, .. }), _) => Err({ node: at, why: "SpacetimeDB's SQL has no `${method}`" })
				_ => Err({ node: at, why: "SpacetimeDB's SQL has no form for this" })
			}
		}
		_ => Err({ node: 0, why: "a view's filter must depend on the row" })
	}

joined : Str, Code.Row, U32, Str, Code.Val, List(Code.Region) -> Try(Str, Refusal)
joined = |table, row, at, word, first, rest| {
	var $parts = [condition(table, row, first)?]
	for region in rest {
		match region.end {
			Value([value]) => {
				$parts = $parts.append(condition(table, row, value)?)
			}
			_ => {
				return Err({ node: at, why: "SpacetimeDB's SQL has no form for this" })
			}
		}
	}
	Ok("(${Str.join_with($parts, " ${word} ")})")
}

comparison : Str, Code.Row, U32, Str, Code.Val, Code.Val -> Try(Str, Refusal)
comparison = |table, row, at, sign, a, b| Ok("(${operand(table, row, at, a)?} ${sign} ${operand(table, row, at, b)?})")

## A column or a literal, of a type that is compared in SQL as it is in Roc.
operand : Str, Code.Row, U32, Code.Val -> Try(Str, Refusal)
operand = |table, row, reader, value|
	match value {
		Node(at) => {
			node = row.node(at)
			if !same_in_sql(node.ty) {
				return Err({ node: at, why: "a view's filter compares integers, strings and booleans, and this is ${node.ty.name()}" })
			}
			match (node.op, node.args) {
				(Field(name), [Param(0)]) => Ok("${quoted(table)}.${quoted(name)}")
				(Lit(Int(number, _)), _) => Ok(number.to_str())
				(Lit(Str(text)), _) => Ok("'${text.replace_each("'", "''")}'")
				(Lit(Bool(is)), _) => Ok(if (is) "TRUE" else "FALSE")
				(Prim({ method, .. }), _) => Err({ node: at, why: "SpacetimeDB's SQL has no `${method}`" })
				_ => Err({ node: at, why: "a view's filter compares a column with a column or a literal" })
			}
		}
		_ => Err({ node: reader, why: "a view's filter compares a column with a column or a literal" })
	}

## Not the fractions: SpacetimeDB puts a NaN in order, and Roc does not.
same_in_sql : Code.Ty -> Bool
same_in_sql = |ty|
	match ty {
		I8 | U8 | I16 | U16 | I32 | U32 | I64 | U64 | I128 | U128 | Str | Bool => True
		_ => False
	}

quoted : Str -> Str
quoted = |name| "\"${name.replace_each("\"", "\"\"")}\""

Player : { name : Str, score : U64, rank : U8, online : Bool }

pick : Code(Player -> _column) -> Str
pick = |code| Filter.column(code)

query : Code.Inlined(Player -> Bool) -> Str
query = |keep| Filter.sql("player", keep)

is_human : Player -> Bool
is_human = |p| p.name != "BOT"

is_good : Player -> Bool
is_good = |p| p.score >= 1000 and is_human(p)

expect pick(|p| p.score) == "score"
expect query(is_human) == "SELECT * FROM \"player\" WHERE (\"player\".\"name\" <> 'BOT')"
expect query(is_good) == "SELECT * FROM \"player\" WHERE ((1000 <= \"player\".\"score\") AND (\"player\".\"name\" <> 'BOT'))"
expect query(|p| p.name == "it's") == "SELECT * FROM \"player\" WHERE (\"player\".\"name\" = 'it''s')"
expect query(|p| p.online or !(p.rank < 3)) == "SELECT * FROM \"player\" WHERE ((\"player\".\"online\" = TRUE) OR (3 <= \"player\".\"rank\"))"
expect is_good({ name: "Ada", score: 1000, rank: 1, online: True })
