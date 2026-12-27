import Shape

## BSATN, the binary format SpacetimeDB keeps rows and reducer arguments in, as a Roc
## encoding: a type made of the shapes below gets its codec, and its SpacetimeDB type, from
## the compiler, so a row is said once, as a Roc record.
##
## A shape with no method here (`Dec`, a tuple) is refused when the module is compiled. A tag
## union's tags are in the alphabetical order of their names until `Table.tags` or
## `Reducer.tags` gives them another.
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

		## The shape of the value that comes next. Reading a value leaves it as it was.
		shape : Shape,

		## The records, unions and lists being parsed, and the position in each.
		frames : List(Frame),

		## How many unions what is described is in.
		depth : U64,
	}

	Frame : { shape : Shape, at : U64, count : U64 }

	## What has been written, and the shape of the value that is written next.
	Out : { bytes : List(U8), shape : Shape }

	## A record being written. When it has a shape, its fields are kept until all are there.
	Fields : { bytes : List(U8), shape : Shape, kept : List({ name : Str, bytes : List(U8) }) }

	## A list or a tag's payloads being written: the shape of each, and how many are.
	Items : { bytes : List(U8), shape : Shape, count : U64, written : U64 }

	Problem : [Truncated, BadUtf8, BadTag(U8), TrailingBytes, MissingField(Str), Endless]

	a.Value :
		where [
			a.encoder_for : Bsatn -> (a, Out -> Try(Out, [])),
			a.parser_for : Bsatn -> (State -> Try({ value : a, rest : State }, Problem)),
		]

	begin : List(U8), Shape, Bool -> State
	begin = |bytes, shape, describing| { describing, bytes, at: 0, shape, frames: [], depth: 0 }

	to_bytes : a, Shape -> List(U8)
		where [a.encoder_for : Bsatn -> (a, Out -> Try(Out, []))]
	to_bytes = |value, shape| {
		Kind : a
		encode = Kind.encoder_for(Bsatn.Bsatn)
		match encode(value, { bytes: [], shape }) {
			Ok(out) => out.bytes
		}
	}

	## One value that is all of `bytes`.
	from_bytes : List(U8), Shape -> Try(a, Problem)
		where [a.parser_for : Bsatn -> (State -> Try({ value : a, rest : State }, Problem))]
	from_bytes = |bytes, shape| {
		Kind : a
		parse = Kind.parser_for(Bsatn.Bsatn)
		parsed = parse(Bsatn.begin(bytes, shape, False))?
		if (parsed.rest.at == bytes.len()) Ok(parsed.value) else Err(TrailingBytes)
	}

	## Every value in `bytes`, laid end to end: how a scan gives its rows.
	all_from_bytes : List(U8), Shape -> Try(List(a), Problem)
		where [a.parser_for : Bsatn -> (State -> Try({ value : a, rest : State }, Problem))]
	all_from_bytes = |bytes, shape| {
		Kind : a
		parse = Kind.parser_for(Bsatn.Bsatn)
		var $values = []
		var $state = Bsatn.begin(bytes, shape, False)
		while $state.at < bytes.len() {
			parsed = parse($state)?
			$values = $values.append(parsed.value)
			$state = parsed.rest
		}
		Ok($values)
	}

	## The type a parser is for. When it cannot be described the build stops, and says so of
	## `what`.
	describe : Str, (State -> Try({ value : a, rest : State }, Problem)) -> List(U8)
	describe = |what, parse|
		match parse(Bsatn.begin([], Shape.plain, True)) {
			Ok({ rest, .. }) => rest.bytes
			Err(Endless) => {
				crash "${what} cannot be described: a type in it contains itself"
			}
			Err(_) => {
				crash "${what} cannot be described: its parser refused an empty value"
			}
		}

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
	encode_record = |out, _, write_fields|
		match out.shape {
			Product(parts) => {
				written = write_fields(
					{ bytes: out.bytes, shape: out.shape, kept: [] },
					|state, name, write_value| {
						shape = match parts.find_first(|found| found.name == name) {
							Ok(found) => found.shape
							Err(NotFound) => Shape.plain
						}
						value = write_value({ bytes: [], shape })?
						Ok({ ..state, kept: state.kept.append({ name, bytes: value.bytes }) })
					},
				)?
				bytes = parts.fold(
					written.bytes,
					|all, part|
						match written.kept.find_first(|{ name, .. }| name == part.name) {
							Ok(field) => all.concat(field.bytes)
							Err(NotFound) => all
						},
				)
				Ok({ ..out, bytes })
			}
			_ => {
				written = write_fields(
					{ bytes: out.bytes, shape: Shape.plain, kept: [] },
					|state, _, write_value| Ok({ ..state, bytes: write_value({ bytes: state.bytes, shape: Shape.plain })?.bytes }),
				)?
				Ok({ ..out, bytes: written.bytes })
			}
		}

	encode_list : Out, U64, (Items, (Items, (Out -> Try(Out, err)) -> Try(Items, err)) -> Try(Items, err)) -> Try(Out, err)
	encode_list = |out, count, write_items| {
		written = write_items(
			{ bytes: append_u32(out.bytes, count.to_u32_wrap()), shape: Shape.item(out.shape), count, written: 0 },
			|state, write_value| Ok({ ..state, bytes: write_value({ bytes: state.bytes, shape: state.shape })?.bytes }),
		)?
		Ok({ ..out, bytes: written.bytes })
	}

	encode_tag : Out, Str, U64, (Items, (Items, (Out -> Try(Out, err)) -> Try(Items, err)) -> Try(Items, err)) -> Try(Out, err)
	encode_tag = |out, tag, count, write_payloads|
		match Shape.tags(out.shape).find_first_index(|name| name == tag) {
			Ok(position) => {
				written = write_payloads(
					{ bytes: out.bytes.append(position.to_u8_wrap()), shape: Shape.variant(out.shape, position), count, written: 0 },
					|state, write_value| {
						shape = if (state.count == 1) state.shape else Shape.part(state.shape, state.written)
						Ok({ ..state, bytes: write_value({ bytes: state.bytes, shape })?.bytes, written: state.written + 1 })
					},
				)?
				Ok({ ..out, bytes: written.bytes })
			}
			Err(NotFound) => {
				crash "the tag ${tag} is written where the platform knows of no such tag"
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
		Ok(Uncounted({ ..state, bytes, frames: state.frames.append({ shape: state.shape, at: 0, count: 0 }) }))
	}

	## Fields are not named in BSATN, so the next is the next by position.
	parse_record_field : Bsatn, Encoding.FieldName.FieldNames(shape), State -> Try([Field({ field : Encoding.FieldName(shape), rest : State }), TryField({ name : Str, rest : State }), TryFieldCaseless({ name : Str, rest : State }), Continue(State), Done(State)], Problem)
	parse_record_field = |_, names, state| {
		{ shape, at, count } = innermost(state)
		fields = Encoding.FieldName.FieldNames.iter(names)
		counted =
			if state.describing and at == 0 {
				append_u32(state.bytes, fields.fold(0, |n, _| n + 1))
			} else {
				state.bytes
			}
		next =
			match shape {
				Product(parts) =>
					match parts.get(at) {
						Ok({ name, .. }) => fields.keep_if(|field| Encoding.FieldName.name(field) == name).first()
						Err(_) => fields.drop_first(at).first()
					}
				_ => fields.drop_first(at).first()
			}
		match next {
			Ok(field) => {
				bytes = if (state.describing) append_name(counted, Encoding.FieldName.name(field)) else counted
				frames = state.frames.drop_last(1).append({ shape, at: at + 1, count })
				Ok(Field({ field, rest: { ..state, bytes, frames, shape: Shape.part(shape, at) } }))
			}
			Err(_) => Ok(Done({ ..state, bytes: counted, shape, frames: state.frames.drop_last(1) }))
		}
	}

	parse_record_after_field : Bsatn, State -> Try([Continue(State), Done(State)], Problem)
	parse_record_after_field = |_, state| Ok(Continue(state))

	skip_record_field : Bsatn, State -> Try(State, Problem)
	skip_record_field = |_, state| Ok(state)

	invalid_value : Bsatn, State -> Problem
	invalid_value = |_, _| Truncated

	## Describing asks for one item, which says what every item is.
	parse_list_start : Bsatn, State -> Try([Counted({ len : U64, rest : State }), Uncounted(State)], Problem)
	parse_list_start = |encoding, state|
		if state.describing {
			Ok(Uncounted({ ..state, bytes: state.bytes.append(3), frames: state.frames.append({ shape: state.shape, at: 0, count: 1 }) }))
		} else {
			len = Bsatn.parse_u32(encoding, state)?
			match state.shape {
				Items(_) => Ok(Uncounted({ ..len.rest, frames: state.frames.append({ shape: state.shape, at: 0, count: len.value.to_u64() }) }))
				# The shape is the same before and after each item, so there is nothing to keep.
				_ => Ok(Counted({ len: len.value.to_u64(), rest: len.rest }))
			}
		}

	## Asked only of a list whose length was not given above.
	parse_list_next : Bsatn, State -> Try([Item(State), Done(State)], Problem)
	parse_list_next = |_, state| {
		{ shape, at, count } = innermost(state)
		frames = state.frames.drop_last(1)
		if at == count {
			Ok(Done({ ..state, shape, frames }))
		} else {
			Ok(Item({ ..state, shape: Shape.item(shape), frames: frames.append({ shape, at: at + 1, count }) }))
		}
	}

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

	## Describing asks for each tag in turn, and answers with the last.
	parse_tag_union : Bsatn, Encoding.ParseTagUnionSpec(a, Bsatn, State, Problem), State -> Try({ value : a, rest : State }, Problem)
	parse_tag_union = |encoding, spec, state| {
		read = |tag, payload, from|
			Encoding.ParseTagUnionSpec.parse(
				spec,
				{
					tag,
					encoding,
					state: { ..from, shape: payload },
					start_payloads: Bsatn.start_payloads,
					next_payload: Bsatn.next_payload,
					finish_payloads: Bsatn.finish_payloads,
					missing: Truncated,
				},
			)
		if state.describing {
			if state.depth == 32 {
				return Err(Endless)
			}
			union : Code.Proxy(a)
			union = Code.proxy()
			tags = union_tags(Code.ty_of(union))
			first = tags.first().map_err(|_| Truncated)?
			var $last = read(first, Shape.plain, { ..state, depth: state.depth + 1, bytes: append_name(append_u32(state.bytes.append(1), tags.len().to_u32_wrap()), first) })?
			for tag in tags.drop_first(1) {
				$last = read(tag, Shape.plain, { ..$last.rest, bytes: append_name($last.rest.bytes, tag) })?
			}
			Ok({ value: $last.value, rest: { ..$last.rest, depth: state.depth } })
		} else {
			position = Bsatn.parse_u8(encoding, state)?
			at = position.value.to_u64()
			match Shape.tags(state.shape).get(at) {
				Ok(tag) => {
					found = read(tag, Shape.variant(state.shape, at), position.rest)?
					Ok({ value: found.value, rest: { ..found.rest, shape: state.shape } })
				}
				Err(_) => Err(BadTag(position.value))
			}
		}
	}

	## A tag has one value in SpacetimeDB: nothing, the payload, or a record of the payloads.
	start_payloads : State, U64 -> Try(State, Problem)
	start_payloads = |state, count| {
		frames = state.frames.append({ shape: state.shape, at: 0, count })
		if count == 1 {
			Ok({ ..state, frames })
		} else if state.describing {
			record = append_u32(state.bytes.append(2), count.to_u32_wrap())
			Ok({ ..state, frames, bytes: if (count == 0) record else append_name(record, "_0") })
		} else {
			Ok({ ..state, frames, shape: Shape.part(state.shape, 0) })
		}
	}

	next_payload : State, U64, U64 -> Try(State, Problem)
	next_payload = |state, index, _|
		if state.describing {
			Ok({ ..state, bytes: append_name(state.bytes, "_${index.to_str()}") })
		} else {
			Ok({ ..state, shape: Shape.part(innermost(state).shape, index) })
		}

	finish_payloads : State, U64 -> Try(State, Problem)
	finish_payloads = |state, _| Ok({ ..state, shape: innermost(state).shape, frames: state.frames.drop_last(1) })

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
	encode_option = |is_some, out| Ok({ bytes: out.bytes.append(if (is_some) 0 else 1), shape: Shape.variant(out.shape, 0) })

	## Whether a value follows.
	parse_option_start : Bsatn, State -> Try({ value : Bool, rest : State }, Problem)
	parse_option_start = |encoding, state|
		if state.describing {
			Ok({ value: True, rest: { ..state, bytes: append_name(append_u32(state.bytes.append(1), 2), "some") } })
		} else {
			variant = Bsatn.parse_u8(encoding, state)?
			match variant.value {
				0 => Ok({ value: True, rest: { ..variant.rest, shape: Shape.variant(state.shape, 0), frames: state.frames.append({ shape: state.shape, at: 0, count: 1 }) } })
				1 => Ok({ value: False, rest: variant.rest })
				other => Err(BadTag(other))
			}
		}

	parse_option_end : Bsatn, State -> Try(State, Problem)
	parse_option_end = |_, state|
		if state.describing {
			Ok({ ..state, bytes: append_u32(append_name(state.bytes, "none").append(2), 0) })
		} else {
			Ok({ ..state, shape: innermost(state).shape, frames: state.frames.drop_last(1) })
		}
}

innermost : Bsatn.State -> Bsatn.Frame
innermost = |state| state.frames.last() ?? { shape: Shape.plain, at: 0, count: 0 }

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

expect Bsatn.to_bytes({ name: "Al", age: 7.U8 }, Shape.plain) == [7, 2, 0, 0, 0, 65, 108]
expect Bsatn.to_bytes(-2.I32, Shape.plain) == [254, 255, 255, 255]
expect {
	row : { id : U64, tags : List(Str), at : { x : F32, y : I16 }, ok : Bool }
	row = { id: 300, tags: ["a", ""], at: { x: 1.5, y: -3 }, ok: True }
	Bsatn.from_bytes(Bsatn.to_bytes(row, Shape.plain), Shape.plain) == Ok(row)
}
expect {
	rows : List({ a : U8, b : Str })
	rows = [{ a: 1, b: "x" }, { a: 2, b: "yy" }]
	Bsatn.all_from_bytes(rows.join_map(|row| Bsatn.to_bytes(row, Shape.plain)), Shape.plain) == Ok(rows)
}
expect {
	short : Try({ a : U32 }, Bsatn.Problem)
	short = Bsatn.from_bytes([1, 2], Shape.plain)
	short == Err(Truncated)
}

type_of : a -> List(U8)
	where [a.parser_for : Bsatn -> (Bsatn.State -> Try({ value : a, rest : Bsatn.State }, Bsatn.Problem))]
type_of = |_| {
	Kind : a
	Bsatn.describe("it", Kind.parser_for(Bsatn.Bsatn))
}

expect type_of(0.U64) == [13]
expect type_of(["a"]) == [3, 4]
expect type_of({ b: "", a: 1.U8 }) == [2, 2, 0, 0, 0, 0, 1, 0, 0, 0, 97, 7, 0, 1, 0, 0, 0, 98, 4]

Dot : [Dot, Circle(U8), Box(U8, [Red, Blue]), Named({ name : Str, inner : [Red, Blue] })]

Row : { a : Dot, b : List(Dot), c : [Red, Blue], d : List(List([Red, Blue])), e : U8 }

sample : Row
sample = { a: Box(1, Blue), b: [Named({ name: "x", inner: Red }), Dot, Circle(9), Box(7, Red)], c: Red, d: [[Red, Blue], [], [Blue]], e: 5 }

row_shape : Shape
row_shape = Shape.of(type_of(sample))

expect Shape.unions(Shape.of(type_of(sample.a))) == [["Box", "Circle", "Dot", "Named"], ["Blue", "Red"], ["Blue", "Red"]]
expect Bsatn.to_bytes(sample.d, Shape.of(type_of(sample.d))) == [3, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0]
expect Bsatn.from_bytes(Bsatn.to_bytes(sample, row_shape), row_shape) == Ok(sample)
expect Bsatn.all_from_bytes(Bsatn.to_bytes(sample, row_shape).concat(Bsatn.to_bytes(sample, row_shape)), row_shape) == Ok([sample, sample])
expect {
	other = Shape.reorder(Shape.reorder(row_shape, ["Red", "Blue"]).shape, ["Dot", "Circle", "Box", "Named"])
	bytes = Bsatn.to_bytes(sample, other.shape)
	other.found == 2 and bytes != Bsatn.to_bytes(sample, row_shape) and bytes.first() == Ok(2) and Bsatn.from_bytes(bytes, other.shape) == Ok(sample)
}
expect {
	unknown : Try([Red, Blue], Bsatn.Problem)
	unknown = Bsatn.from_bytes([2], Shape.of(type_of(sample.c)))
	unknown == Err(BadTag(2))
}

## A union's tags, in the alphabetical order of their names.
union_tags : Code.Ty -> List(Str)
union_tags = |ty|
	match ty {
		TagUnion(tags) => tags.map(|{ name, .. }| name)
		Named(_, _, backing) => union_tags(backing)
		_ => []
	}
