## A value that may be absent, as SpacetimeDB and its clients have it.
Option(a) := [Some(a), None].{
	is_eq : _

	parser_for : encoding -> (state -> Try({ value : Option(a), rest : state }, err))
		where [
			a.parser_for : encoding -> (state -> Try({ value : a, rest : state }, err)),
			encoding.parse_option_start : encoding, state -> Try({ value : Bool, rest : state }, err),
			encoding.parse_option_end : encoding, state -> Try(state, err),
		]
	parser_for = |encoding| {
		Encoding : encoding
		Item : a
		parse_item = Item.parser_for(encoding)
		|state| {
			started = Encoding.parse_option_start(encoding, state)?
			if started.value {
				item = parse_item(started.rest)?
				Ok({ value: Option.Some(item.value), rest: Encoding.parse_option_end(encoding, item.rest)? })
			} else {
				Ok({ value: Option.None, rest: started.rest })
			}
		}
	}

	encoder_for : encoding -> (Option(a), state -> Try(state, err))
		where [
			a.encoder_for : encoding -> (a, state -> Try(state, err)),
			encoding.encode_option : Bool, state -> Try(state, err),
		]
	encoder_for = |encoding| {
		Encoding : encoding
		Item : a
		encode_item = Item.encoder_for(encoding)
		|option, state|
			match option {
				Some(value) => encode_item(value, Encoding.encode_option(True, state)?)
				None => Encoding.encode_option(False, state)
			}
	}
}
