//// A codec publishes the shape it enforces. A record whose later codec is
//// built from a decoded value describes that codec with a placeholder, so its
//// schema can refuse documents that it decodes. `check` cannot see it.

import gleam/result
import gleeunit/should
import json/blueprint/codec.{type Codec}
import json/blueprint/contract
import json/blueprint/value

type Limited {
  Limited(max: Int, n: Int)
}

fn limited() -> Codec(Limited) {
  use max <- codec.field("max", codec.int(), get: fn(l: Limited) { l.max })
  use n <- codec.field("n", codec.integer_between(0, max), get: fn(l: Limited) {
    l.n
  })
  codec.success(Limited(max:, n:))
}

pub fn the_schema_accepts_what_the_codec_decodes_test() {
  let text = "{\"max\":5,\"n\":3}"
  codec.check(limited()) |> result.is_ok |> should.be_true
  codec.decode_json(limited(), text) |> should.equal(Ok(Limited(5, 3)))

  let assert Ok(schema) = codec.schema(limited())
  let published = contract.from_schema(schema)
  let assert Ok(document) = value.parse(text, value.default_limits())
  contract.validate(published, document) |> result.is_ok |> should.be_true
}
