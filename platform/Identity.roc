## Who called: 32 bytes that name a user or a database.
Identity := { low : U128, high : U128 }.{
	is_eq : _
	to_hash : _

	## As SpacetimeDB writes an identity, in hexadecimal.
	to_str : Identity -> Str
	to_str = |{ low, high }| hex(high).concat(hex(low))

	parser_for : encoding -> (state -> Try({ value : Identity, rest : state }, err))
		where [encoding.parse_identity : encoding, state -> Try({ value : { low : U128, high : U128 }, rest : state }, err)]
	parser_for = |encoding| {
		Encoding : encoding
		|state| {
			parsed = Encoding.parse_identity(encoding, state)?
			Ok({ value: Identity.{ low: parsed.value.low, high: parsed.value.high }, rest: parsed.rest })
		}
	}

	encoder_for : encoding -> (Identity, state -> Try(state, err))
		where [encoding.encode_identity : { low : U128, high : U128 }, state -> Try(state, err)]
	encoder_for = |_| {
		Encoding : encoding
		|{ low, high }, state| Encoding.encode_identity({ low, high }, state)
	}
}

hex : U128 -> Str
hex = |number| {
	var $digits = []
	var $left = number
	while $digits.len() < 32 {
		digit = ($left % 16).to_u8_wrap()
		$digits = $digits.append(if (digit < 10) digit + 48 else digit + 87)
		$left = $left // 16
	}
	Str.from_utf8($digits.rev()) ?? ""
}

expect Identity.{ low: 255, high: 1 }.to_str() == "00000000000000000000000000000001000000000000000000000000000000ff"
