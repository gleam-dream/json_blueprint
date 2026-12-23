//// Public-consumer regressions for finite-profile admission diagnostics.

import gleam/list
import gleam/string
import gleeunit/should
import json/blueprint/codec.{Field}
import json/blueprint/contract
import json/blueprint/number
import json/blueprint/value

@external(erlang, "readme_test_ffi", "read_file_to_string")
@external(javascript, "./readme_test_ffi.mjs", "read_file_to_string")
fn read_file(path: String) -> Result(String, String)

type Fixture {
  Fixture(name: String, schema: value.Value, kind: String, path: String)
}

fn fixture_codec() -> codec.Codec(Fixture) {
  use <- codec.record
  use name <- codec.field("name", codec.string(), get: fn(f) { f.name })
  use schema <- codec.field("schema", codec.value(), get: fn(f) { f.schema })
  use kind <- codec.field("kind", codec.string(), get: fn(f) { f.kind })
  use path <- codec.field("path", codec.string(), get: fn(f) { f.path })
  codec.build(fn(row) { Fixture(name(row), schema(row), kind(row), path(row)) })
}

pub fn profile_fixture_classification_test() {
  let assert Ok(text) = read_file("test/contract_profile_cases.json")
  let assert Ok(fixtures) = codec.decode_json(codec.list(fixture_codec()), text)
  list.each(fixtures, fn(fixture) {
    let outcome = contract.load(fixture.schema)
    let kind = case outcome {
      Ok(_) -> "accepted"
      Error(contract.UnsupportedDocument(..)) -> "unsupported"
      Error(contract.MalformedDocument(..)) -> "malformed"
      Error(_) -> "other"
    }
    #(fixture.name, kind) |> should.equal(#(fixture.name, fixture.kind))
    case outcome {
      Error(error) -> {
        let diagnostic = contract.describe_document_error(error)
        #(fixture.name, string.starts_with(diagnostic, fixture.path <> ":"))
        |> should.equal(#(fixture.name, True))
      }
      Ok(_) -> Nil
    }
  })
}

/// A `ValidatedValue` always passed its contract, the placeholder included.
pub fn the_placeholder_of_every_contract_is_valid_test() {
  let labels = list.map(string.to_graphemes("klmnopqrstab"), fn(c) { #(c, c) })
  let assert Ok(minimum) = number.parse("1.5", number.default_limits())
  let assert Ok(maximum) = number.parse("2.5", number.default_limits())
  let either =
    codec.union({
      use number <- codec.variant("number", codec.integer_between(3, 4), Ok)
      use nothing <- codec.unit_variant("nothing", Error(Nil))
      codec.match(fn(item) {
        case item {
          Ok(found) -> number(found)
          Error(Nil) -> nothing
        }
      })
    })
  let formats =
    codec.formats({
      use text <- codec.format(codec.string_enum(labels), Ok)
      use count <- codec.format(codec.int(), Error)
      codec.format_of(fn(item) {
        case item {
          Ok(found) -> text(found)
          Error(found) -> count(found)
        }
      })
    })
  use found <- list.each([
    contract.from_codec(codec.string()),
    contract.from_codec(codec.bool()),
    contract.from_codec(codec.int()),
    contract.from_codec(codec.number()),
    contract.from_codec(codec.value()),
    contract.from_codec(codec.nullable(codec.int())),
    contract.from_codec(codec.list(codec.int())),
    contract.from_codec(codec.string_enum(labels)),
    contract.from_codec(codec.number_between(minimum, maximum)),
    contract.from_codec(codec.pair(either, codec.describe(formats, "x"))),
  ])
  let assert Ok(found) = found
  let placeholder =
    contract.value(codec.placeholder(contract.value_codec(found)))
  let assert Ok(_) = contract.validate(found, placeholder)
}

pub fn a_placeholder_holds_the_required_fields_at_their_lower_bounds_test() {
  let assert Ok(found) =
    contract.parse(
      document(
        "\"type\":\"object\",\"properties\":{"
        <> "\"limit\":{\"type\":\"integer\",\"minimum\":5,\"maximum\":9},"
        <> "\"kind\":{\"type\":\"string\",\"enum\":[\"b\",\"a\"]},"
        <> "\"note\":{\"type\":\"string\"}},"
        <> "\"required\":[\"limit\",\"kind\"],\"additionalProperties\":false",
      ),
      value.default_limits(),
    )
  let values = contract.value_codec(found)
  assert codec.encode_json(values, codec.placeholder(values))
    == Ok("{\"kind\":\"a\",\"limit\":5}")
}

fn document(members: String) -> String {
  "{\"$schema\":\"https://json-schema.org/draft/2020-12/schema\","
  <> members
  <> "}"
}

@target(javascript)
pub fn integer_bound_outside_native_representation_is_unsupported_test() {
  contract.parse(
    document("\"type\":\"integer\",\"minimum\":0,\"maximum\":9007199254740993"),
    value.default_limits(),
  )
  |> should.equal(
    Error(
      contract.InvalidDocument(contract.UnsupportedDocument(
        [Field("maximum")],
        contract.UnsupportedSchemaForm,
      )),
    ),
  )
}

@target(erlang)
pub fn erlang_keeps_large_integer_bound_acceptance_test() {
  contract.parse(
    document("\"type\":\"integer\",\"minimum\":0,\"maximum\":9007199254740993"),
    value.default_limits(),
  )
  |> should.be_ok
}

pub fn nonnative_tuple_length_is_unsupported_test() {
  let assert Error(contract.InvalidDocument(contract.UnsupportedDocument(..))) =
    contract.parse(
      document(
        "\"type\":\"array\",\"prefixItems\":[{},{}],\"minItems\":2,\"maxItems\":9007199254740993",
      ),
      value.default_limits(),
    )
}

pub fn negative_tuple_length_remains_malformed_before_native_projection_test() {
  contract.parse(
    document(
      "\"type\":\"array\",\"prefixItems\":[{},{}],\"minItems\":-9007199254740993,\"maxItems\":2",
    ),
    value.default_limits(),
  )
  |> should.equal(
    Error(
      contract.InvalidDocument(contract.MalformedDocument(
        [Field("minItems")],
        contract.InvalidTupleShape,
      )),
    ),
  )
}
