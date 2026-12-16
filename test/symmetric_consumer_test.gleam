//// A separate package exercises the public runtime contract API.
//// This consumer needs no generator or internal runtime modules.

import gleam/list
import gleeunit/should
import json/blueprint/codec.{Field, Index}
import json/blueprint/contract
import json/blueprint/value
import range_support

pub fn main() {
  ordinary_dynamic_encoding_test()
  native_envelope_validates_before_building_and_allows_recovery_test()
  loaded_tagged_contract_preserves_exact_payload_and_locates_errors_test()
}

type Envelope {
  Envelope(id: String, results: List(contract.ValidatedValue))
}

fn parsed(text: String) -> value.Value {
  let assert Ok(raw) = value.parse(text, value.default_limits())
  raw
}

pub fn ordinary_dynamic_encoding_test() {
  let assert Ok(schema) = contract.from_codec(codec.string())
  let payload = contract.value_codec(schema)
  let assert Ok(ready) = contract.validate(schema, value.String("ready"))
  codec.encode_json(payload, ready)
  |> should.equal("\"ready\"")
  contract.validate(schema, value.Bool(True))
  |> should.equal(Error(contract.ValidationError([], codec.ExpectedString)))
  codec.schema(payload) |> should.equal(Ok(contract.schema(schema)))
  codec.decode(payload, value.Bool(True))
  |> should.equal(Error(codec.DecodeError([], codec.ExpectedString)))
}

pub fn native_envelope_validates_before_building_and_allows_recovery_test() {
  let assert Ok(schema) =
    contract.from_codec(range_support.integer_between(1, 10))
  let envelope = {
    use id <- codec.field("id", codec.string(), get: fn(e: Envelope) { e.id })
    use results <- codec.field(
      "results",
      codec.list(contract.value_codec(schema)),
      get: fn(e) { e.results },
    )
    codec.success(Envelope(id, results))
  }
  // The contract's check runs before an envelope exists.
  list.try_map([parsed("3"), parsed("99")], contract.validate(schema, _))
  |> should.equal(
    Error(contract.ValidationError([], codec.IntegerOutsideRange(1, 10))),
  )

  // The application recognizes a repairable value and supplies corrected data.
  let results = case
    list.try_map([parsed("3"), parsed("99")], contract.validate(schema, _))
  {
    Ok(results) -> results
    Error(contract.ValidationError([], codec.IntegerOutsideRange(1, 10))) -> {
      let assert Ok(results) =
        list.try_map([parsed("3"), parsed("10")], contract.validate(schema, _))
      results
    }
    Error(_) -> panic as "unexpected validation error"
  }
  let text = codec.encode_json(envelope, Envelope("request-1", results))
  text |> should.equal("{\"id\":\"request-1\",\"results\":[3,10]}")
  codec.decode_json(envelope, text)
  |> should.equal(Ok(Envelope("request-1", results)))
  // Decoding locates a contract failure inside the envelope.
  codec.decode_json(envelope, "{\"id\":\"request-1\",\"results\":[3,99]}")
  |> should.equal(
    Error(codec.DecodeError(
      [Field("results"), Index(1)],
      codec.IntegerOutsideRange(1, 10),
    )),
  )
}

pub fn loaded_tagged_contract_preserves_exact_payload_and_locates_errors_test() {
  let document =
    "{\"$schema\":\"https://json-schema.org/draft/2020-12/schema\","
    <> "\"type\":\"object\",\"oneOf\":["
    <> "{\"type\":\"object\",\"properties\":{\"tag\":{\"const\":\"measured\"},"
    <> "\"value\":{\"type\":\"number\",\"minimum\":1e399,\"maximum\":1e401}},"
    <> "\"required\":[\"tag\",\"value\"],\"additionalProperties\":false},"
    <> "{\"type\":\"object\",\"properties\":{\"tag\":{\"const\":\"absent\"}},"
    <> "\"required\":[\"tag\"],\"additionalProperties\":false}]}"
  let assert Ok(schema) = contract.parse(document, value.default_limits())
  let payload = contract.value_codec(schema)
  let raw = parsed("{\"value\":1e400,\"tag\":\"measured\"}")
  let assert Ok(measured) = contract.validate(schema, raw)
  codec.encode(payload, measured) |> should.equal(raw)
  codec.encode_json(payload, measured)
  |> should.equal(value.to_string(raw))
  let assert Ok(absent) =
    contract.validate(schema, parsed("{\"tag\":\"absent\"}"))
  codec.encode_json(payload, absent)
  |> should.equal("{\"tag\":\"absent\"}")
  contract.validate(schema, parsed("{\"tag\":\"measured\",\"value\":false}"))
  |> should.equal(
    Error(contract.ValidationError([Field("value")], codec.ExpectedNumber)),
  )
  contract.validate(schema, parsed("{\"tag\":\"unknown\"}"))
  |> should.equal(
    Error(contract.ValidationError([Field("tag")], codec.UnknownTag)),
  )
}
