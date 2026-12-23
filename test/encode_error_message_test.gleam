//// An encode error names the path and the rule, never the value: values
//// can hold personal or secret data, and error text ends up in logs. Each
//// case encodes a value that carries a marker and checks that the error
//// and its description keep the marker out.

import gleam/option.{None, Some}
import gleam/string
import json/blueprint/codec
import json/blueprint/contract
import json/blueprint/number
import json/blueprint/value

fn exact(text: String) -> number.Number {
  let assert Ok(found) = number.parse(text, number.default_limits())
  found
}

fn refused_without(
  outcome: Result(a, codec.EncodeError),
  marker: String,
) -> codec.EncodeError {
  let assert Error(error) = outcome
  assert !string.contains(codec.describe_encode_error(error), marker)
  assert !string.contains(string.inspect(error), marker)
  error
}

pub fn an_unlisted_enum_value_is_not_described_test() {
  let roles = codec.string_enum([#("admin", 1), #("member", 2)])
  let error = refused_without(codec.encode(roles, 4_242_424), "4242424")
  assert error == codec.EncodeError([], codec.UnknownEnumValue)
  assert codec.describe_encode_error(error) == "$: value is not in the enum"
}

pub fn an_integer_outside_its_range_is_not_described_test() {
  let digit = {
    use <- codec.record
    use digit <- codec.field("digit", codec.integer_between(0, 9), get: fn(x) {
      x
    })
    codec.build(fn(row) { digit(row) })
  }
  let error = refused_without(codec.encode(digit, 7_654_321), "7654321")
  assert codec.describe_encode_error(error)
    == "$[\"digit\"]: integer outside range 0 to 9"
}

pub fn a_number_outside_its_range_is_not_described_test() {
  let unit = codec.number_between(exact("0"), exact("1"))
  let _ = refused_without(codec.encode(unit, exact("31415.9265")), "31415")
  Nil
}

pub fn a_value_refused_by_value_codec_is_not_described_test() {
  let assert Ok(flags) = contract.from_codec(codec.list(codec.bool()))
  let assert Ok(any) = contract.from_codec(codec.value())
  let secret = value.Array([value.String("secret-token-917")])
  let assert Ok(validated) = contract.validate(any, secret)
  let error =
    refused_without(
      codec.encode(contract.value_codec(flags), validated),
      "secret-token-917",
    )
  assert error == codec.EncodeError([codec.Index(0)], codec.ExpectedBool)
}

pub fn a_null_inside_nullable_is_not_described_test() {
  let writes_null =
    codec.custom(
      encode: fn(_: String) { Ok(value.Null) },
      decode: fn(_) { Ok("") },
      schema: None,
      placeholder: "",
    )
  let _ =
    refused_without(
      codec.encode(codec.nullable(writes_null), Some("secret-token-917")),
      "secret-token-917",
    )
  Nil
}
