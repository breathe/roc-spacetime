import Bsatn

## The order of a union's tags. SpacetimeDB writes a tag as its position, and lets a type that
## has rows be given new tags only after the ones it has; to Roc a union has no order. So a
## union in a row or an argument is a type of its own, and says it:
##
##     Status := [Active, Away(Timestamp), Banned(Str)].{
##         parser_for = |encoding| Variants.parser_for(encoding, tags, |tag| Status.(tag))
##         encoder_for = |encoding| Variants.encoder_for(encoding, tags, |Status.(tag)| tag)
##     }
##
##     tags = ["Active", "Away", "Banned"]
##
## A name that is not a tag stops the build. A tag that is not named does not, since Roc does
## not tell an encoding what tags there are: writing a value that has it crashes.
Variants := [].{

	parser_for : Bsatn, List(Str), (tags -> union) -> (Bsatn.State -> Try({ value : union, rest : Bsatn.State }, Bsatn.Problem))
		where [tags.parser_for : Bsatn -> (Bsatn.State -> Try({ value : tags, rest : Bsatn.State }, Bsatn.Problem))]
	parser_for = |encoding, order, wrap| {
		Tags : tags
		parse = Tags.parser_for(encoding)
		|state| {
			parsed = parse(Bsatn.parse_tags(order, state))?
			Ok({ value: wrap(parsed.value), rest: parsed.rest })
		}
	}

	encoder_for : Bsatn, List(Str), (union -> tags) -> (union, Bsatn.Out -> Try(Bsatn.Out, []))
		where [tags.encoder_for : Bsatn -> (tags, Bsatn.Out -> Try(Bsatn.Out, []))]
	encoder_for = |encoding, order, unwrap| {
		Tags : tags
		encode = Tags.encoder_for(encoding)
		|value, out| encode(unwrap(value), Bsatn.encode_tags(order, out))
	}
}

Shape := [Dot, Box(U8, U16), Circle(U8), Named({ name : Str, inner : Colour })].{
	is_eq : _
	parser_for = |encoding| Variants.parser_for(encoding, ["Dot", "Circle", "Box", "Named"], |tag| Shape.(tag))
	encoder_for = |encoding| Variants.encoder_for(encoding, ["Dot", "Circle", "Box", "Named"], |Shape.(tag)| tag)
}

Colour := [Blue, Red].{
	is_eq : _
	parser_for = |encoding| Variants.parser_for(encoding, ["Red", "Blue"], |tag| Colour.(tag))
	encoder_for = |encoding| Variants.encoder_for(encoding, ["Red", "Blue"], |Colour.(tag)| tag)
}

expect Bsatn.to_bytes(Shape.Dot, []) == [0]
expect Bsatn.to_bytes(Shape.Circle(9), []) == [1, 9]
expect Bsatn.to_bytes([Colour.Blue, Colour.Red], []) == [2, 0, 0, 0, 1, 0]
expect {
	row : { a : Shape, b : List(Shape), c : Colour }
	row = { a: Shape.Box(1, 2), b: [Shape.Named({ name: "x", inner: Colour.Blue }), Shape.Dot], c: Colour.Red }
	Bsatn.from_bytes(Bsatn.to_bytes(row, ["c", "a", "b"]), ["c", "a", "b"]) == Ok(row)
}
expect {
	unknown : Try(Colour, Bsatn.Problem)
	unknown = Bsatn.from_bytes([2], [])
	unknown == Err(BadTag(2))
}

type_of : a -> List(U8)
	where [a.parser_for : Bsatn -> (Bsatn.State -> Try({ value : a, rest : Bsatn.State }, Bsatn.Problem))]
type_of = |_| {
	A : a
	parse = A.parser_for(Bsatn.Bsatn)
	Bsatn.describe({ what: "it", part: "field" }, parse).type
}

expect type_of(Colour.Red) == [1, 2, 0, 0, 0, 0, 3, 0, 0, 0, 82, 101, 100, 2, 0, 0, 0, 0, 0, 4, 0, 0, 0, 66, 108, 117, 101, 2, 0, 0, 0, 0]
