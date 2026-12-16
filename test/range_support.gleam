//// Range codecs over a plain `Int` or `Number`, for tests whose subject is
//// decoding or schemas. A plain type owns no range, so encoding a value
//// outside it panics; application code maps to a type that owns the range.

import json/blueprint/codec.{type Codec}
import json/blueprint/codegen
import json/blueprint/number.{type Number}

pub fn integer_between(minimum: Int, maximum: Int) -> Codec(Int) {
  codec.integer_between(minimum, maximum, decode: Ok, encode: fn(n) { n })
}

pub fn number_between(minimum: Number, maximum: Number) -> Codec(Number) {
  codec.number_between(minimum, maximum, decode: Ok, encode: fn(n) { n })
}

/// The identity refinement, named so generated modules can call it.
pub fn int_from(item: Int) -> Result(Int, String) {
  Ok(item)
}

pub fn int_to(item: Int) -> Int {
  item
}

/// A generated range definition over a plain `Int`.
pub fn definition_between(
  minimum: Int,
  maximum: Int,
) -> codegen.Definition(Int) {
  let assert Ok(refinement) =
    codegen.named_refinement(
      int_from,
      "range_support.int_from",
      int_to,
      "range_support.int_to",
    )
  let assert Ok(definition) =
    codegen.integer_between(minimum, maximum, "Int", refinement)
  definition
}
