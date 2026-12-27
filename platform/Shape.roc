## A SpacetimeDB type, as the platform follows it to read and write a value. It is made from
## the type's description when the app is compiled, and holds what Roc's types do not: where
## each column and each tag goes.
##
## `Plain` is the BSATN of a type with no union in it. Its values need no such help, so they
## are read and written without a look at their shape.
Shape := [
	Plain(List(U8)),
	Items(Shape),
	Product(List({ name : Str, shape : Shape })),
	Sum(List({ name : Str, shape : Shape })),
].{
	is_eq : _

	Part : { name : Str, shape : Shape }

	plain : Shape
	plain = Shape.Plain([])

	## From a type as `Bsatn.describe` wrote it.
	of : List(U8) -> Shape
	of = |bytes| read(bytes, 0).shape

	## The fields of a record's type, or none for another type.
	fields : List(U8) -> List(Part)
	fields = |bytes| if (bytes.first() == Ok(2)) read_parts(bytes, 1).parts else []

	to_type : Shape -> List(U8)
	to_type = |shape|
		match shape {
			Plain(bytes) => bytes
			Items(inner) => [3].concat(Shape.to_type(inner))
			Product(parts) => write_parts(2, parts)
			Sum(parts) => write_parts(1, parts)
		}

	part : Shape, U64 -> Shape
	part = |shape, at|
		match shape {
			Product(parts) => shape_at(parts, at)
			_ => Shape.plain
		}

	item : Shape -> Shape
	item = |shape|
		match shape {
			Items(inner) => inner
			_ => Shape.plain
		}

	## The value a tag holds: the payload, or a record of them when there are many.
	variant : Shape, U64 -> Shape
	variant = |shape, at|
		match shape {
			Sum(parts) => shape_at(parts, at)
			_ => Shape.plain
		}

	tags : Shape -> List(Str)
	tags = |shape|
		match shape {
			Sum(parts) => parts.map(|{ name, .. }| name)
			_ => []
		}

	## A record of these fields, in this order.
	record : List(Part) -> Shape
	record = |parts| {
		names = parts.map(|{ name, .. }| name)
		if (parts.all(|{ shape, .. }| is_plain(shape)) and sorted(names)) Shape.Plain(write_parts(2, parts)) else Shape.Product(parts)
	}

	## `shape` with this order for the union in it that has just these tags. When there is no
	## such union the build stops, and says so of `what`.
	in_order : { what : Str, call : Str }, Shape, List(Str) -> Shape
	in_order = |{ what, call }, shape, order| {
		done = Shape.reorder(shape, order)
		if done.found == 0 {
			crash "${what}: ${no_such_union(Shape.unions(shape), order, call)}"
		}
		done.shape
	}

	## Gives every union in `shape` that has just these tags this order of them, and says how
	## many there were.
	reorder : Shape, List(Str) -> { shape : Shape, found : U64 }
	reorder = |shape, order|
		match shape {
			Plain(_) => { shape, found: 0 }
			Items(inner) => {
				done = Shape.reorder(inner, order)
				{ shape: Shape.Items(done.shape), found: done.found }
			}
			Product(parts) => {
				done = reorder_parts(parts, order)
				{ shape: Shape.Product(done.parts), found: done.found }
			}
			Sum(parts) => {
				done = reorder_parts(parts, order)
				if parts.len() == order.len() and parts.all(|{ name, .. }| order.contains(name)) {
					placed = order.join_map(|tag| done.parts.keep_if(|{ name, .. }| name == tag))
					{ shape: Shape.Sum(placed), found: done.found + 1 }
				} else {
					{ shape: Shape.Sum(done.parts), found: done.found }
				}
			}
		}

	## The tags of each union in `shape`, the outermost first.
	unions : Shape -> List(List(Str))
	unions = |shape|
		match shape {
			Plain(_) => []
			Items(inner) => Shape.unions(inner)
			Product(parts) => parts.join_map(|inner| Shape.unions(inner.shape))
			Sum(parts) => {
				names = parts.map(|{ name, .. }| name)
				inner = parts.join_map(|found| Shape.unions(found.shape))
				# An `Option` is a union to SpacetimeDB, and has its own order.
				if (names == ["some", "none"]) inner else [names].concat(inner)
			}
		}
}

shape_at : List(Shape.Part), U64 -> Shape
shape_at = |parts, at|
	match parts.get(at) {
		Ok({ shape, .. }) => shape
		Err(_) => Shape.plain
	}

reorder_parts : List(Shape.Part), List(Str) -> { parts : List(Shape.Part), found : U64 }
reorder_parts = |parts, order| {
	var $parts = []
	var $found = 0
	for { name, shape } in parts {
		done = Shape.reorder(shape, order)
		$parts = $parts.append({ name, shape: done.shape })
		$found = $found + done.found
	}
	{ parts: $parts, found: $found }
}

read : List(U8), U64 -> { shape : Shape, end : U64 }
read = |bytes, start|
	match bytes.get(start) {
		Ok(1) => {
			{ parts, end } = read_parts(bytes, start + 1)
			names = parts.map(|{ name, .. }| name)
			if names == ["some", "none"] and parts.all(|{ shape, .. }| is_plain(shape)) {
				plain_from(bytes, start, end)
			} else {
				{ shape: Shape.Sum(parts), end }
			}
		}
		Ok(2) => {
			{ parts, end } = read_parts(bytes, start + 1)
			if (parts.all(|{ shape, .. }| is_plain(shape))) plain_from(bytes, start, end) else { shape: Shape.Product(parts), end }
		}
		Ok(3) => {
			{ shape, end } = read(bytes, start + 1)
			if (is_plain(shape)) plain_from(bytes, start, end) else { shape: Shape.Items(shape), end }
		}
		Ok(_) => plain_from(bytes, start, start + 1)
		Err(_) => {
			crash "a type's description ends too soon"
		}
	}

plain_from : List(U8), U64, U64 -> { shape : Shape, end : U64 }
plain_from = |bytes, start, end| { shape: Shape.Plain(bytes.sublist({ start, len: end - start })), end }

is_plain : Shape -> Bool
is_plain = |shape|
	match shape {
		Plain(_) => True
		_ => False
	}

read_parts : List(U8), U64 -> { parts : List(Shape.Part), end : U64 }
read_parts = |bytes, start| {
	count = u32_at(bytes, start)
	var $parts = []
	var $at = start + 4
	while $parts.len() < count {
		# Every name is there: a 0, its length and its text.
		len = u32_at(bytes, $at + 1)
		name = Str.from_utf8(bytes.sublist({ start: $at + 5, len })) ?? ""
		{ shape, end } = read(bytes, $at + 5 + len)
		$parts = $parts.append({ name, shape })
		$at = end
	}
	{ parts: $parts, end: $at }
}

u32_at : List(U8), U64 -> U64
u32_at = |bytes, at|
	match U32.from_le_bytes(bytes, at) {
		Ok(value) => value.to_u64()
		Err(_) => {
			crash "a type's description ends too soon"
		}
	}

write_parts : U8, List(Shape.Part) -> List(U8)
write_parts = |kind, parts|
	parts.fold(
		[kind].concat(le_u32(parts.len())),
		|out, { name, shape }| {
			text = name.to_utf8()
			out.append(0).concat(le_u32(text.len())).concat(text).concat(Shape.to_type(shape))
		},
	)

le_u32 : U64 -> List(U8)
le_u32 = |value| [value.to_u8_wrap(), (value // 256).to_u8_wrap(), (value // 65536).to_u8_wrap(), (value // 16777216).to_u8_wrap()]

two : List(U8)
two = [1, 2, 0, 0, 0, 0, 1, 0, 0, 0, 65, 7, 0, 1, 0, 0, 0, 66, 2, 0, 0, 0, 0]

expect Shape.to_type(Shape.of(two)) == two
expect Shape.tags(Shape.of(two)) == ["A", "B"]
expect Shape.tags(Shape.reorder(Shape.of(two), ["B", "A"]).shape) == ["B", "A"]
expect Shape.reorder(Shape.of([3].concat(two)), ["B", "A"]).found == 1
expect Shape.reorder(Shape.of(two), ["B"]).found == 0
expect Shape.of([3, 7]) == Shape.Plain([3, 7])

## In the order of a Roc record's fields.
sorted : List(Str) -> Bool
sorted = |names| {
	bytes = names.map(|name| name.to_utf8())
	bytes.map_with_index(|name, at| at == 0 or before(bytes.get(at - 1) ?? [], name)).all(|is| is)
}

before : List(U8), List(U8) -> Bool
before = |a, b| {
	var $at = 0
	while $at < a.len() and $at < b.len() {
		x = a.get($at) ?? 0
		y = b.get($at) ?? 0
		if x != y {
			return x < y
		}
		$at = $at + 1
	}
	a.len() < b.len()
}

no_such_union : List(List(Str)), List(Str), Str -> Str
no_such_union = |unions, order, call| {
	given = "\n\n    Order given to ${call}:  ${Str.join_with(order, ", ")}"
	shared = |tags| tags.count_if(|tag| order.contains(tag))
	# The one that was most likely meant.
	meant = unions.fold([], |best, tags| if (best.is_empty() or shared(tags) > shared(best)) tags else best)
	if meant.is_empty() {
		"there is no union here to give an order.${given}"
	} else {
		both = "\n\n    Tags in the union:  ${Str.join_with(meant, ", ")}${given}"
		twice = order.keep_if(|tag| order.count_if(|other| other == tag) > 1)
		missing = meant.keep_if(|tag| !order.contains(tag))
		unknown = order.keep_if(|tag| !meant.contains(tag))
		match (twice, missing, unknown) {
			([tag, ..], _, _) => "the tag ${tag} is given two places in its union's order.${both}"
			(_, _, [tag, ..]) => "${tag} is given a place in a union's order, but the union has no such tag.${both}"
			(_, [tag, ..], _) => "the tag ${tag} is missing from its union's order.${both}\n\nSpacetimeDB stores a tag as its place in that order. Add ${tag}, at the end if the\ntable is already published."
			_ => "a union's order does not fit it.${both}"
		}
	}
}
