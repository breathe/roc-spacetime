## A moment, in microseconds since 1970 began, UTC.
Timestamp := { micros : I64 }.{
	is_eq : _
	to_hash : _

	from_micros : I64 -> Timestamp
	from_micros = |micros| { micros: micros }

	to_micros : Timestamp -> I64
	to_micros = |{ micros }| micros

	parser_for : encoding -> (state -> Try({ value : Timestamp, rest : state }, err))
		where [encoding.parse_timestamp : encoding, state -> Try({ value : I64, rest : state }, err)]
	parser_for = |encoding| {
		Encoding : encoding
		|state| {
			parsed = Encoding.parse_timestamp(encoding, state)?
			Ok({ value: Timestamp.{ micros: parsed.value }, rest: parsed.rest })
		}
	}

	encoder_for : encoding -> (Timestamp, state -> Try(state, err))
		where [encoding.encode_i64 : I64, state -> Try(state, err)]
	encoder_for = |_| {
		Encoding : encoding
		|{ micros }, state| Encoding.encode_i64(micros, state)
	}
}
