## BSATN, the binary format SpacetimeDB keeps rows and reducer arguments in, as a Roc
## encoding: a type made of the shapes below gets its codec, and its SpacetimeDB type, from
## the compiler, so a row is said once, as a Roc record.
##
## A shape with no method here (`Dec`, a tuple) is refused when the module is compiled. A tag
## union is read and written once its type says the order of its tags: see `Variants`.
Bsatn := [Bsatn].{

	## Where a parser is. It either reads a value from `bytes`, or, when `describing`,
	## reads nothing: each step appends to `bytes` what it was asked for and answers with an
	## empty value, which leaves the type there, as BSATN of SpacetimeDB's `AlgebraicType`.
	##
	## One state serves both because a type has one `parser_for` constraint, not two.
	State : {
		describing : Bool,
		bytes : List(U8),
		at : U64,

		## The columns of the outermost record, in their order, when that is not the alphabetical.
		order : List(Str),

		## The tags of the union that comes next, in their order, and how many unions it is in.
		tags : List(Str),
		depth : U64,

		## For each record being parsed, the position of its next field.
		fields : List(U64),

		## Of the outermost record, when describing: each finished field, and the one begun.
		columns : List(Column),
		begun : { name : Str, start : U64 },
	}

	## What has been written. `order` and `tags` are as in `State`.
	Out : { bytes : List(U8), order : List(Str), tags : List(Str) }

	## A record being written: with an order, its fields are kept until all are there.
	Fields : { out : Out, order : List(Str), kept : List({ name : Str, bytes : List(U8) }) }

	Column : { name : Str, type : List(U8) }

	Problem : [Truncated, BadUtf8, BadTag(U8), TrailingBytes, MissingField(Str), BadOrder({ column : Str, order : List(Str), fault : OrderFault }), Endless]

	## What is wrong with the order given for a union's tags.
	OrderFault : [Unordered, NoTag(Str), TagTwice(Str)]

	a.Value :
		where [
			a.encoder_for : Bsatn -> (a, Out -> Try(Out, [])),
			a.parser_for : Bsatn -> (State -> Try({ value : a, rest : State }, Problem)),
		]

	begin : List(U8), List(Str), Bool -> State
	begin = |bytes, order, describing| { describing, bytes, at: 0, order, tags: [], depth: 0, fields: [], columns: [], begun: { name: "", start: 0 } }

	## `order` is the order of the columns, or empty for the alphabetical.
	to_bytes : a, List(Str) -> List(U8)
		where [a.encoder_for : Bsatn -> (a, Out -> Try(Out, []))]
	to_bytes = |value, order| {
		Shape : a
		encode = Shape.encoder_for(Bsatn.Bsatn)
		match encode(value, { bytes: [], order, tags: [] }) {
			Ok(out) => out.bytes
		}
	}

	## One value that is all of `bytes`.
	from_bytes : List(U8), List(Str) -> Try(a, Problem)
		where [a.parser_for : Bsatn -> (State -> Try({ value : a, rest : State }, Problem))]
	from_bytes = |bytes, order| {
		Shape : a
		parse = Shape.parser_for(Bsatn.Bsatn)
		parsed = parse(Bsatn.begin(bytes, order, False))?
		if (parsed.rest.at == bytes.len()) Ok(parsed.value) else Err(TrailingBytes)
	}

	## Every value in `bytes`, laid end to end: how a scan gives its rows.
	all_from_bytes : List(U8), List(Str) -> Try(List(a), Problem)
		where [a.parser_for : Bsatn -> (State -> Try({ value : a, rest : State }, Problem))]
	all_from_bytes = |bytes, order| {
		Shape : a
		parse = Shape.parser_for(Bsatn.Bsatn)
		var $values = []
		var $state = Bsatn.begin(bytes, order, False)
		while $state.at < bytes.len() {
			parsed = parse($state)?
			$values = $values.append(parsed.value)
			$state = parsed.rest
		}
		Ok($values)
	}

	## The type a parser is for, and its columns when that is a record. When it cannot be
	## described the build stops, and says so of `what`; a `part` is what a column of it is called.
	describe : { what : Str, part : Str }, (State -> Try({ value : a, rest : State }, Problem)) -> { type : List(U8), columns : List(Column) }
	describe = |{ what, part }, parse|
		match parse(Bsatn.begin([], [], True)) {
			Ok({ rest, .. }) => { type: rest.bytes, columns: rest.columns }
			Err(BadOrder({ column, order, fault })) => {
				place = if (column.is_empty()) what else "${what}, ${part} `${column}`"
				crash "${place}: ${order_fault(fault, order)}"
			}
			Err(Endless) => {
				crash "${what} cannot be described: a type in it contains itself"
			}
			Err(_) => {
				crash "${what} cannot be described: its parser refused an empty value"
			}
		}

	## The type of a record with these fields, in this order.
	record_type : List(Column) -> List(U8)
	record_type = |columns|
		columns.fold(append_u32([2], columns.len().to_u32_wrap()), |out, { name, type }| append_name(out, name).concat(type))

	## A value with no parts: read by `read`, or described as the type numbered `variant`.
	scalar : State, U8, a, (State -> Try({ value : a, rest : State }, Problem)) -> Try({ value : a, rest : State }, Problem)
	scalar = |state, variant, empty, read|
		if state.describing {
			Ok({ value: empty, rest: { ..state, bytes: state.bytes.append(variant) } })
		} else {
			read(state)
		}

	## `len` bytes from where the state is, as `convert` has them.
	fixed : State, U64, (List(U8), U64 -> Try(a, [OutOfBounds])) -> Try({ value : a, rest : State }, Problem)
	fixed = |state, len, convert|
		match convert(state.bytes, state.at) {
			Ok(value) => Ok({ value, rest: { ..state, at: state.at + len } })
			Err(OutOfBounds) => Err(Truncated)
		}

	take : State, U64 -> Try({ value : List(U8), rest : State }, Problem)
	take = |state, len|
		if state.bytes.len() - state.at < len {
			Err(Truncated)
		} else {
			Ok({ value: state.bytes.sublist({ start: state.at, len }), rest: { ..state, at: state.at + len } })
		}

	## Writing

	rename_field : Bsatn, Str -> Str
	rename_field = |_, name| name

	encode_record : Out, U64, (Fields, (Fields, Str, (Out -> Try(Out, err)) -> Try(Fields, err)) -> Try(Fields, err)) -> Try(Out, err)
	encode_record = |out, _, write_fields| {
		order = out.order
		written = write_fields(
			{ out: { ..out, order: [] }, order, kept: [] },
			|state, name, write_value|
				if state.order.is_empty() {
					Ok({ ..state, out: write_value(state.out)? })
				} else {
					value = write_value({ bytes: [], order: [], tags: [] })?
					Ok({ ..state, kept: state.kept.append({ name, bytes: value.bytes }) })
				},
		)?
		bytes = order.fold(
			written.out.bytes,
			|all, column|
				match written.kept.find_first(|{ name, .. }| name == column) {
					Ok(field) => all.concat(field.bytes)
					Err(NotFound) => all
				},
		)
		Ok({ ..written.out, bytes })
	}

	encode_list : Out, U64, (Out, (Out, (Out -> Try(Out, err)) -> Try(Out, err)) -> Try(Out, err)) -> Try(Out, err)
	encode_list = |out, count, write_items|
		write_items({ ..out, bytes: append_u32(out.bytes, count.to_u32_wrap()) }, |state, write_value| write_value(state))

	## What `Variants` calls before the encoder Roc derived for the union.
	encode_tags : List(Str), Out -> Out
	encode_tags = |tags, out| { ..out, tags }

	encode_tag : Out, Str, U64, (Out, (Out, (Out -> Try(Out, err)) -> Try(Out, err)) -> Try(Out, err)) -> Try(Out, err)
	encode_tag = |out, tag, _, write_payloads|
		match out.tags.find_first_index(|name| name == tag) {
			Ok(position) => write_payloads({ ..out, bytes: out.bytes.append(position.to_u8_wrap()), tags: [] }, |state, write_value| write_value(state))
			Err(NotFound) => {
				crash "the tag ${tag} is not in the order of its union's tags"
			}
		}
	encode_str : Str, Out -> Try(Out, _never)
	encode_str = |value, out| {
		bytes = value.to_utf8()
		Ok({ ..out, bytes: append_u32(out.bytes, bytes.len().to_u32_wrap()).concat(bytes) })
	}

	encode_bool : Bool, Out -> Try(Out, _never)
	encode_bool = |value, out| Ok({ ..out, bytes: out.bytes.append(if (value) 1 else 0) })

	encode_u8 : U8, Out -> Try(Out, _never)
	encode_u8 = |value, out| Ok({ ..out, bytes: out.bytes.append(value) })

	encode_i8 : I8, Out -> Try(Out, _never)
	encode_i8 = |value, out| Ok({ ..out, bytes: out.bytes.append(value.to_u8_wrap()) })

	encode_u16 : U16, Out -> Try(Out, _never)
	encode_u16 = |value, out| Ok({ ..out, bytes: append_le(out.bytes, value.to_u128(), 2) })

	encode_i16 : I16, Out -> Try(Out, _never)
	encode_i16 = |value, out| Ok({ ..out, bytes: append_le(out.bytes, value.to_u128_wrap(), 2) })

	encode_u32 : U32, Out -> Try(Out, _never)
	encode_u32 = |value, out| Ok({ ..out, bytes: append_le(out.bytes, value.to_u128(), 4) })

	encode_i32 : I32, Out -> Try(Out, _never)
	encode_i32 = |value, out| Ok({ ..out, bytes: append_le(out.bytes, value.to_u128_wrap(), 4) })

	encode_u64 : U64, Out -> Try(Out, _never)
	encode_u64 = |value, out| Ok({ ..out, bytes: append_le(out.bytes, value.to_u128(), 8) })

	encode_i64 : I64, Out -> Try(Out, _never)
	encode_i64 = |value, out| Ok({ ..out, bytes: append_le(out.bytes, value.to_u128_wrap(), 8) })

	encode_u128 : U128, Out -> Try(Out, _never)
	encode_u128 = |value, out| Ok({ ..out, bytes: append_le(out.bytes, value.to_u128_wrap(), 16) })

	encode_i128 : I128, Out -> Try(Out, _never)
	encode_i128 = |value, out| Ok({ ..out, bytes: append_le(out.bytes, value.to_u128_wrap(), 16) })

	encode_f32 : F32, Out -> Try(Out, _never)
	encode_f32 = |value, out| Ok({ ..out, bytes: append_le(out.bytes, value.to_bits().to_u128(), 4) })

	encode_f64 : F64, Out -> Try(Out, _never)
	encode_f64 = |value, out| Ok({ ..out, bytes: append_le(out.bytes, value.to_bits().to_u128(), 8) })

	## Reading

	missing_field : Bsatn, Str -> Problem
	missing_field = |_, name| MissingField(name)

	parse_record_start : Bsatn, State -> Try([Counted({ len : U64, rest : State }), Uncounted(State)], Problem)
	parse_record_start = |_, state| {
		bytes = if (state.describing) state.bytes.append(2) else state.bytes
		Ok(Uncounted({ ..state, bytes, fields: state.fields.append(0) }))
	}

	## Fields are not named in BSATN, so the next is the next by position.
	parse_record_field : Bsatn, Encoding.FieldName.FieldNames(shape), State -> Try([Field({ field : Encoding.FieldName(shape), rest : State }), TryField({ name : Str, rest : State }), TryFieldCaseless({ name : Str, rest : State }), Continue(State), Done(State)], Problem)
	parse_record_field = |_, names, state| {
		position = state.fields.last() ?? 0
		outer = state.fields.drop_last(1)
		counted =
			if state.describing and position == 0 {
				append_u32(state.bytes, Encoding.FieldName.FieldNames.iter(names).fold(0, |n, _| n + 1))
			} else {
				state.bytes
			}
		fields = Encoding.FieldName.FieldNames.iter(names)
		next =
			if outer.is_empty() and !state.order.is_empty() {
				column = state.order.get(position) ?? ""
				fields.keep_if(|field| Encoding.FieldName.name(field) == column).first()
			} else {
				fields.drop_first(position).first()
			}
		match next {
			Ok(field) => {
				passed = outer.append(position + 1)
				if state.describing {
					name = Encoding.FieldName.name(field)
					bytes = append_name(counted, name)
					begun = if (outer.is_empty()) { name, start: bytes.len() } else state.begun
					Ok(Field({ field, rest: { ..state, bytes, fields: passed, begun } }))
				} else {
					Ok(Field({ field, rest: { ..state, fields: passed } }))
				}
			}
			Err(_) => Ok(Done({ ..state, bytes: counted, fields: outer }))
		}
	}

	parse_record_after_field : Bsatn, State -> Try([Continue(State), Done(State)], Problem)
	parse_record_after_field = |_, state|
		if state.describing and state.fields.len() == 1 {
			{ name, start } = state.begun
			type = state.bytes.sublist({ start, len: state.bytes.len() - start })
			Ok(Continue({ ..state, columns: state.columns.append({ name, type }) }))
		} else {
			Ok(Continue(state))
		}

	skip_record_field : Bsatn, State -> Try(State, Problem)
	skip_record_field = |_, state| Ok(state)

	invalid_value : Bsatn, State -> Problem
	invalid_value = |_, _| Truncated

	## Describing asks for one item, which says what every item is.
	parse_list_start : Bsatn, State -> Try([Counted({ len : U64, rest : State }), Uncounted(State)], Problem)
	parse_list_start = |encoding, state|
		if state.describing {
			# Inside a list no field is a column, whatever records its items are.
			Ok(Counted({ len: 1, rest: { ..state, bytes: state.bytes.append(3) } }))
		} else {
			len = Bsatn.parse_u32(encoding, state)?
			Ok(Counted({ len: len.value.to_u64(), rest: len.rest }))
		}

	parse_list_next : Bsatn, State -> Try([Item(State), Done(State)], Problem)
	parse_list_next = |_, state| Ok(Item(state))

	parse_list_after_item : Bsatn, State -> Try([Continue(State), Done(State)], Problem)
	parse_list_after_item = |_, state| Ok(Continue(state))

	parse_str : Bsatn, State -> Try({ value : Str, rest : State }, Problem)
	parse_str = |encoding, described|
		Bsatn.scalar(
			described,
			4,
			"",
			|state| {
				len = Bsatn.parse_u32(encoding, state)?
				bytes = Bsatn.take(len.rest, len.value.to_u64())?
				match Str.from_utf8(bytes.value) {
					Ok(value) => Ok({ value, rest: bytes.rest })
					Err(_) => Err(BadUtf8)
				}
			},
		)

	parse_bool : Bsatn, State -> Try({ value : Bool, rest : State }, Problem)
	parse_bool = |encoding, described|
		Bsatn.scalar(
			described,
			5,
			False,
			|state| {
				byte = Bsatn.parse_u8(encoding, state)?
				match byte.value {
					0 => Ok({ value: False, rest: byte.rest })
					1 => Ok({ value: True, rest: byte.rest })
					other => Err(BadTag(other))
				}
			},
		)

	parse_i8 : Bsatn, State -> Try({ value : I8, rest : State }, Problem)
	parse_i8 = |_, described| Bsatn.scalar(described, 6, 0, |state| Bsatn.fixed(state, 1, |bytes, at| Ok(bytes.get(at)?.to_i8_wrap())))

	parse_u8 : Bsatn, State -> Try({ value : U8, rest : State }, Problem)
	parse_u8 = |_, described| Bsatn.scalar(described, 7, 0, |state| Bsatn.fixed(state, 1, List.get))

	parse_i16 : Bsatn, State -> Try({ value : I16, rest : State }, Problem)
	parse_i16 = |_, described| Bsatn.scalar(described, 8, 0, |state| Bsatn.fixed(state, 2, I16.from_le_bytes))

	parse_u16 : Bsatn, State -> Try({ value : U16, rest : State }, Problem)
	parse_u16 = |_, described| Bsatn.scalar(described, 9, 0, |state| Bsatn.fixed(state, 2, U16.from_le_bytes))

	parse_i32 : Bsatn, State -> Try({ value : I32, rest : State }, Problem)
	parse_i32 = |_, described| Bsatn.scalar(described, 10, 0, |state| Bsatn.fixed(state, 4, I32.from_le_bytes))

	parse_u32 : Bsatn, State -> Try({ value : U32, rest : State }, Problem)
	parse_u32 = |_, described| Bsatn.scalar(described, 11, 0, |state| Bsatn.fixed(state, 4, U32.from_le_bytes))

	parse_i64 : Bsatn, State -> Try({ value : I64, rest : State }, Problem)
	parse_i64 = |_, described| Bsatn.scalar(described, 12, 0, |state| Bsatn.fixed(state, 8, I64.from_le_bytes))

	parse_u64 : Bsatn, State -> Try({ value : U64, rest : State }, Problem)
	parse_u64 = |_, described| Bsatn.scalar(described, 13, 0, |state| Bsatn.fixed(state, 8, U64.from_le_bytes))

	parse_i128 : Bsatn, State -> Try({ value : I128, rest : State }, Problem)
	parse_i128 = |_, described| Bsatn.scalar(described, 14, 0, |state| Bsatn.fixed(state, 16, I128.from_le_bytes))

	parse_u128 : Bsatn, State -> Try({ value : U128, rest : State }, Problem)
	parse_u128 = |_, described| Bsatn.scalar(described, 15, 0, |state| Bsatn.fixed(state, 16, U128.from_le_bytes))

	parse_f32 : Bsatn, State -> Try({ value : F32, rest : State }, Problem)
	parse_f32 = |_, described| Bsatn.scalar(described, 18, 0, |state| Bsatn.fixed(state, 4, |bytes, at| Ok(F32.from_bits(U32.from_le_bytes(bytes, at)?))))

	parse_f64 : Bsatn, State -> Try({ value : F64, rest : State }, Problem)
	parse_f64 = |_, described| Bsatn.scalar(described, 19, 0, |state| Bsatn.fixed(state, 8, |bytes, at| Ok(F64.from_bits(U64.from_le_bytes(bytes, at)?))))

	## What `Variants` calls before the parser Roc derived for the union.
	parse_tags : List(Str), State -> State
	parse_tags = |tags, state| { ..state, tags }

	## Describing asks for each tag in turn, and answers with the last.
	parse_tag_union : Bsatn, Encoding.ParseTagUnionSpec(a, Bsatn, State, Problem), State -> Try({ value : a, rest : State }, Problem)
	parse_tag_union = |encoding, spec, before| {
		tags = before.tags
		state = { ..before, tags: [] }
		bad_order = |fault| BadOrder({ column: before.begun.name, order: tags, fault })
		read = |tag, from|
			Encoding.ParseTagUnionSpec.parse(
				spec,
				{
					tag,
					encoding,
					state: from,
					start_payloads: Bsatn.start_payloads,
					next_payload: Bsatn.next_payload,
					finish_payloads: |rest, _| Ok(rest),
					missing: bad_order(NoTag(tag)),
				},
			)
		if state.describing {
			if state.depth == 32 {
				return Err(Endless)
			}
			first = tags.first().map_err(|_| bad_order(Unordered))?
			var $seen = [first]
			var $last = read(first, { ..state, depth: state.depth + 1, bytes: append_name(append_u32(state.bytes.append(1), tags.len().to_u32_wrap()), first) })?
			for tag in tags.drop_first(1) {
				if $seen.contains(tag) {
					return Err(bad_order(TagTwice(tag)))
				}
				$seen = $seen.append(tag)
				$last = read(tag, { ..$last.rest, bytes: append_name($last.rest.bytes, tag) })?
			}
			Ok({ value: $last.value, rest: { ..$last.rest, depth: state.depth } })
		} else {
			position = Bsatn.parse_u8(encoding, state)?
			match tags.get(position.value.to_u64()) {
				Ok(tag) => read(tag, position.rest)
				Err(_) => Err(BadTag(position.value))
			}
		}
	}

	## A tag has one value in SpacetimeDB: nothing, the payload, or a record of the payloads.
	start_payloads : State, U64 -> Try(State, Problem)
	start_payloads = |state, count|
		if !state.describing or count == 1 {
			Ok(state)
		} else {
			record = append_u32(state.bytes.append(2), count.to_u32_wrap())
			Ok({ ..state, bytes: if (count == 0) record else append_name(record, "_0") })
		}

	next_payload : State, U64, U64 -> Try(State, Problem)
	next_payload = |state, index, _|
		if state.describing {
			Ok({ ..state, bytes: append_name(state.bytes, "_${index.to_str()}") })
		} else {
			Ok(state)
		}

	## What the platform's own types are made of. SpacetimeDB knows an identity and a time by
	## a record with one field of a reserved name, and an optional value by its variants' names.

	encode_identity : { low : U128, high : U128 }, Out -> Try(Out, _never)
	encode_identity = |{ low, high }, out| Ok({ ..out, bytes: append_le(append_le(out.bytes, low, 16), high, 16) })

	parse_identity : Bsatn, State -> Try({ value : { low : U128, high : U128 }, rest : State }, Problem)
	parse_identity = |encoding, state|
		if state.describing {
			Ok({ value: { low: 0, high: 0 }, rest: { ..state, bytes: append_wrapped(state.bytes, "__identity__", 17) } })
		} else {
			low = Bsatn.parse_u128(encoding, state)?
			high = Bsatn.parse_u128(encoding, low.rest)?
			Ok({ value: { low: low.value, high: high.value }, rest: high.rest })
		}

	parse_timestamp : Bsatn, State -> Try({ value : I64, rest : State }, Problem)
	parse_timestamp = |encoding, state|
		if state.describing {
			Ok({ value: 0, rest: { ..state, bytes: append_wrapped(state.bytes, "__timestamp_micros_since_unix_epoch__", 12) } })
		} else {
			Bsatn.parse_i64(encoding, state)
		}

	encode_option : Bool, Out -> Try(Out, _never)
	encode_option = |is_some, out| Ok({ ..out, bytes: out.bytes.append(if (is_some) 0 else 1) })

	## Whether a value follows.
	parse_option_start : Bsatn, State -> Try({ value : Bool, rest : State }, Problem)
	parse_option_start = |encoding, state|
		if state.describing {
			Ok({ value: True, rest: { ..state, bytes: append_name(append_u32(state.bytes.append(1), 2), "some") } })
		} else {
			variant = Bsatn.parse_u8(encoding, state)?
			match variant.value {
				0 => Ok({ value: True, rest: variant.rest })
				1 => Ok({ value: False, rest: variant.rest })
				other => Err(BadTag(other))
			}
		}

	parse_option_end : Bsatn, State -> Try(State, Problem)
	parse_option_end = |_, state|
		if state.describing {
			Ok({ ..state, bytes: append_u32(append_name(state.bytes, "none").append(2), 0) })
		} else {
			Ok(state)
		}
}

append_le : List(U8), U128, U64 -> List(U8)
append_le = |out, value, len| {
	var $out = out
	var $left = value
	var $count = 0
	while $count < len {
		$out = $out.append($left.to_u8_wrap())
		$left = $left // 256
		$count = $count + 1
	}
	$out
}

append_u32 : List(U8), U32 -> List(U8)
append_u32 = |out, value| append_le(out, value.to_u128(), 4)

## A name in a type is optional: variant 0 is "there is one".
append_name : List(U8), Str -> List(U8)
append_name = |out, name| {
	bytes = name.to_utf8()
	append_u32(out.append(0), bytes.len().to_u32_wrap()).concat(bytes)
}

append_wrapped : List(U8), Str, U8 -> List(U8)
append_wrapped = |out, name, variant| append_name(append_u32(out.append(2), 1), name).append(variant)

expect Bsatn.to_bytes({ name: "Al", age: 7.U8 }, []) == [7, 2, 0, 0, 0, 65, 108]
expect Bsatn.to_bytes(-2.I32, []) == [254, 255, 255, 255]
expect {
	row : { id : U64, tags : List(Str), at : { x : F32, y : I16 }, ok : Bool }
	row = { id: 300, tags: ["a", ""], at: { x: 1.5, y: -3 }, ok: True }
	Bsatn.from_bytes(Bsatn.to_bytes(row, []), []) == Ok(row)
}
expect {
	rows : List({ a : U8, b : Str })
	rows = [{ a: 1, b: "x" }, { a: 2, b: "yy" }]
	Bsatn.all_from_bytes(rows.join_map(|row| Bsatn.to_bytes(row, [])), []) == Ok(rows)
}
expect {
	short : Try({ a : U32 }, Bsatn.Problem)
	short = Bsatn.from_bytes([1, 2], [])
	short == Err(Truncated)
}

type_of : a -> { type : List(U8), columns : List(Bsatn.Column) }
	where [a.parser_for : Bsatn -> (Bsatn.State -> Try({ value : a, rest : Bsatn.State }, Bsatn.Problem))]
type_of = |_| {
	Shape : a
	parse = Shape.parser_for(Bsatn.Bsatn)
	Bsatn.describe({ what: "it", part: "field" }, parse)
}

expect type_of(0.U64) == { type: [13], columns: [] }
expect type_of(["a"]) == { type: [3, 4], columns: [] }
expect type_of({ b: "", a: 1.U8 }) == {
	type: [2, 2, 0, 0, 0, 0, 1, 0, 0, 0, 97, 7, 0, 1, 0, 0, 0, 98, 4],
	columns: [{ name: "a", type: [7] }, { name: "b", type: [4] }],
}
expect type_of({ a: { c: Bool.True } }).columns == [{ name: "a", type: [2, 1, 0, 0, 0, 0, 1, 0, 0, 0, 99, 5] }]

order_fault : Bsatn.OrderFault, List(Str) -> Str
order_fault = |fault, order| {
	given = "    Order given to Variants:  ${Str.join_with(order, ", ")}"
	match fault {
		Unordered => "a union here has no tag order.\n\nSpacetimeDB stores a tag as its position in that order. Give the union its own named\ntype, and list its tags in order with `Variants`."
		NoTag(tag) => "\"${tag}\" is in a union's tag order, but the union has no such tag.\n\n${given}"
		TagTwice(tag) => "\"${tag}\" is listed twice in a union's tag order.\n\n${given}"
	}
}
