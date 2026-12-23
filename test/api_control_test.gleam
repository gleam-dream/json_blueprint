//// Mapping, explicit limits and integer projection.

import gleeunit/should
import json/blueprint/codec.{DecodeError}
import json/blueprint/contract
import json/blueprint/number
import json/blueprint/value

@external(erlang, "number_test_ffi", "float_from_hex")
@external(javascript, "./number_test_ffi.mjs", "float_from_hex")
fn float_from_hex(hex: String) -> Float

pub fn explicit_limits_and_exact_float_defaults_test() {
  let assert Ok(smallest) =
    number.from_float_exact(float_from_hex("0000000000000001"))
  codec.decode_json(codec.number(), number.to_string(smallest))
  |> should.equal(Ok(smallest))
  let assert Ok(largest) =
    number.from_float_exact(float_from_hex("7fefffffffffffff"))
  codec.decode_json(codec.number(), number.to_string(largest))
  |> should.equal(Ok(largest))

  let assert Ok(num) = number.from_float_exact(0.1)
  let tight =
    value.default_limits()
    |> value.with_max_bytes(8)
  let assert Error(error) =
    codec.decode_json_with_limits(codec.number(), number.to_string(num), tight)
  codec.is_limit_exceeded(error) |> should.be_true
  let assert Ok(quarter) = number.parse("0.25", number.default_limits())
  codec.decode_json_with_limits(codec.number(), "0.25", tight)
  |> should.equal(Ok(quarter))

  let short = value.default_limits() |> value.with_max_bytes(4)
  let assert Error(DecodeError(
    [],
    codec.InvalidJson(value.ParseError(_, value.ByteLimitExceeded(4))),
  )) =
    codec.decode_json_with_limits(codec.number(), number.to_string(num), short)

  // A bound below 1 rejects every input.
  let closed = value.default_limits() |> value.with_max_bytes(0)
  let assert Error(error) =
    codec.decode_json_with_limits(codec.number(), "1", closed)
  codec.is_limit_exceeded(error) |> should.be_true
}

pub fn bounded_integer_projection_matches_document_test() {
  let large = 999_999_999_999_999
  let bounded = codec.integer_between(-large, large)
  let assert Ok(raw) = codec.encode(bounded, -large)
  codec.decode(bounded, raw) |> should.equal(Ok(-large))
  let assert Ok(runtime_contract) = contract.from_codec(bounded)
  contract.validate(runtime_contract, raw) |> should.be_ok
  let assert Ok(description) = codec.schema(bounded)
  let assert Ok(loaded) = contract.load(codec.schema_document(description))
  contract.validate(loaded, raw) |> should.be_ok
  contract.same_schema(runtime_contract, loaded) |> should.be_true
}

@target(erlang)
pub fn bounded_25_digit_integer_projection_matches_document_test() {
  let large = 1_234_567_890_123_456_789_012_345
  let bounded = codec.integer_between(0, large)
  let assert Ok(raw) = codec.encode(bounded, large)
  codec.decode(bounded, raw) |> should.equal(Ok(large))
  // `int()` reads 800 digits, so it reads this value too.
  codec.decode(codec.int(), raw) |> should.equal(Ok(large))
  let assert Ok(runtime_contract) = contract.from_codec(bounded)
  contract.validate(runtime_contract, raw) |> should.be_ok
  let assert Ok(description) = codec.schema(bounded)
  let assert Ok(loaded) = contract.load(codec.schema_document(description))
  contract.validate(loaded, raw) |> should.be_ok
  contract.same_schema(runtime_contract, loaded) |> should.be_true
}
