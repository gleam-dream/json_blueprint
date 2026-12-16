//// The dynamic Value codec encodes only validated values: the contract's
//// checks run when a value is validated or decoded, so encoding is total.
//// All fixtures use the public codec, contract, number, and value modules.

import gleam/option.{None, Some}
import gleeunit/should
import json/blueprint/codec.{Field, Index}
import json/blueprint/contract
import json/blueprint/number
import json/blueprint/value
import range_support

fn parsed(text: String) -> value.Value {
  let assert Ok(raw) = value.parse(text, value.default_limits())
  raw
}

fn bound(native: codec.Codec(a)) -> contract.Contract {
  let assert Ok(bound) = contract.from_codec(native)
  bound
}

fn refused(
  contract: contract.Contract,
  raw: value.Value,
) -> contract.ValidationError {
  let assert Error(error) = contract.validate(contract, raw)
  error
}

fn validated(
  contract: contract.Contract,
  raw: value.Value,
) -> contract.ValidatedValue {
  let assert Ok(validated) = contract.validate(contract, raw)
  validated
}

pub fn value_codec_has_no_out_of_range_value_to_encode_test() {
  let payload = bound(range_support.integer_between(1, 10))
  let invalid = parsed("99")

  refused(payload, invalid)
  |> should.equal(contract.ValidationError([], codec.IntegerOutsideRange(1, 10)))
  codec.decode(contract.value_codec(payload), invalid)
  |> should.equal(
    Error(codec.DecodeError([], codec.IntegerOutsideRange(1, 10))),
  )
  let accepted = validated(payload, parsed("7"))
  codec.encode(contract.value_codec(payload), accepted)
  |> should.equal(parsed("7"))
  codec.encode_json(contract.value_codec(payload), accepted)
  |> should.equal("7")
}

pub fn value_codec_checks_structure_when_validating_test() {
  let payload = bound(codec.list(codec.string()))
  refused(payload, parsed("[\"valid\", false]"))
  |> should.equal(contract.ValidationError([Index(1)], codec.ExpectedString))

  let record =
    bound({
      use name <- codec.field("name", codec.string(), get: fn(item) { item })
      codec.success(name)
    })
  refused(record, parsed("{}"))
  |> should.equal(contract.ValidationError([Field("name")], codec.MissingField))
  // Member checks precede a wrong value in a declared field.
  refused(record, parsed("{\"name\":false,\"extra\":true}"))
  |> should.equal(contract.ValidationError([Field("extra")], codec.UnknownField))
  refused(
    record,
    value.Object([
      #("name", value.Bool(False)),
      #("name", value.String("again")),
    ]),
  )
  |> should.equal(contract.ValidationError(
    [Field("name")],
    codec.DuplicateField,
  ))
}

pub fn value_codec_preserves_exact_numbers_and_member_order_test() {
  let assert Ok(minimum) = number.parse("1e399", number.default_limits())
  let assert Ok(maximum) = number.parse("1e401", number.default_limits())
  let assert Ok(huge) = number.parse("1e400", number.default_limits())
  let payload =
    bound({
      use amount <- codec.field(
        "amount",
        range_support.number_between(minimum, maximum),
        get: fn(item) { item.0 },
      )
      use note <- codec.field("note", codec.string(), get: fn(item) { item.1 })
      codec.success(#(amount, note))
    })
  let dynamic = contract.value_codec(payload)
  let raw = parsed("{\"note\":\"retained order\",\"amount\":1e400}")
  let valid = validated(payload, raw)
  codec.encode(dynamic, valid) |> should.equal(raw)
  codec.encode_json(dynamic, valid)
  |> should.equal(value.to_string(raw))
  codec.to_json(dynamic, valid)
  |> should.equal(Error(codec.UnrepresentableNumber([Field("amount")], huge)))
  refused(payload, parsed("{\"note\":\"too large\",\"amount\":1e402}"))
  |> should.equal(contract.ValidationError(
    [Field("amount")],
    codec.NumberOutsideRange(minimum, maximum),
  ))

  // Mathematical integer acceptance does not invoke native Int conversion.
  let integers = bound(codec.int())
  codec.encode(
    contract.value_codec(integers),
    validated(integers, value.Number(huge)),
  )
  |> should.equal(value.Number(huge))
}

pub fn value_codec_nullable_preserves_null_and_checks_present_value_test() {
  let payload = bound(codec.nullable(range_support.integer_between(1, 10)))
  let dynamic = contract.value_codec(payload)
  codec.encode(dynamic, validated(payload, value.Null))
  |> should.equal(value.Null)
  codec.encode(dynamic, validated(payload, parsed("3")))
  |> should.equal(parsed("3"))
  refused(payload, parsed("0"))
  |> should.equal(contract.ValidationError([], codec.IntegerOutsideRange(1, 10)))
  // The typed nullable path keeps its native Option interface.
  codec.encode(codec.nullable(codec.int()), None)
  |> should.equal(value.Null)
  codec.encode(codec.nullable(codec.int()), Some(3))
  |> should.equal(parsed("3"))
}

pub fn value_codec_any_retains_raw_duplicate_objects_test() {
  let raw =
    value.Object([
      #("same", value.String("first")),
      #("same", value.Bool(False)),
    ])
  let payload = bound(codec.value())
  let dynamic = contract.value_codec(payload)
  codec.encode(dynamic, validated(payload, raw)) |> should.equal(raw)
  codec.decode(dynamic, raw)
  |> should.equal(Ok(validated(payload, raw)))
}
