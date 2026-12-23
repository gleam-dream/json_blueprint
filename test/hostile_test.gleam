import gleam/int
import gleam/list
import gleam/result
import gleam/string
import gleeunit/should
import json/blueprint/codec.{Field}
import json/blueprint/contract
import json/blueprint/number
import json/blueprint/value

fn default_test_limits() -> value.Limits {
  value.default_limits()
  |> value.with_max_bytes(1_000_000)
}

pub fn string_edge_cases_round_trip_through_value_and_text_test() {
  list.each(
    [
      "",
      "with spaces and tabs\t\t",
      "newlines\r\nand\nlines",
      "quotes \"and\" \\backslashes\\",
      "unicode: 雪猫 🚀 àéîôù",
      "json-like: {\"key\": [1, true, null]}",
      "control: \u{0001}\u{001F}",
    ],
    fn(text) {
      let assert Ok(encoded) = codec.encode(codec.string(), text)
      codec.decode(codec.string(), encoded) |> should.equal(Ok(text))
      let assert Ok(json) = codec.encode_json(codec.string(), text)
      codec.decode_json(codec.string(), json) |> should.equal(Ok(text))
    },
  )
}

pub fn enum_labels_are_matched_exactly_test() {
  let color = codec.string_enum([#("red", 1), #("blue", 2)])
  list.each(["", "RED", "red\n", " blue", "blue "], fn(label) {
    let raw = value.String(label)
    let refused = Error(codec.DecodeError([], codec.UnknownEnumLabel))
    codec.decode(color, raw) |> should.equal(refused)
    codec.decode_json(color, value.to_string(raw)) |> should.equal(refused)
  })
}

pub fn union_refuses_a_prototype_member_test() {
  let empty =
    codec.union({
      use empty <- codec.unit_variant("empty", Nil)
      codec.match(fn(_) { empty })
    })
  codec.decode(
    empty,
    value.Object([#("tag", value.String("empty")), #("__proto__", value.Null)]),
  )
  |> should.equal(
    Error(codec.DecodeError([Field("__proto__")], codec.UnknownField)),
  )
}

pub fn hostile_wide_document_test() {
  let limits = default_test_limits()

  // Construct a wide JSON object with 100 distinct properties
  let pairs =
    list.index_map(list.repeat(Nil, 100), fn(_, i) {
      let idx = int.to_string(i + 1)
      "\"prop_" <> idx <> "\": " <> idx
    })
  let wide_json = "{" <> string.join(pairs, ", ") <> "}"

  let assert Ok(val) = value.parse(wide_json, limits)
  case val {
    value.Object(entries) -> list.length(entries) |> should.equal(100)
    _ -> panic as "expected object with 100 entries"
  }
}

pub fn hostile_validation_test() {
  // Validation walks only parsed values, so its work follows the parse bounds;
  // a long list fails at the first bad element with its index
  let assert Ok(ints) = contract.from_codec(codec.list(codec.int()))
  let items =
    list.repeat(value.Number(int_num(1)), 10_000)
    |> list.append([value.String("x")])
  contract.validate(ints, value.Array(items))
  |> should.equal(
    Error(contract.ValidationError([codec.Index(10_000)], codec.ExpectedInt)),
  )

  // Huge integers validate against an integer schema without conversion
  let assert Ok(huge) = number.parse("1e900", number.default_limits())
  let assert Ok(any_int) = contract.from_codec(codec.int())
  contract.validate(any_int, value.Number(huge)) |> should.be_ok
  let assert Ok(bounded) = contract.from_codec(codec.integer_between(0, 10))
  contract.validate(bounded, value.Number(huge))
  |> should.equal(
    Error(contract.ValidationError([], codec.IntegerOutsideRange(0, 10))),
  )
}

fn int_num(n: Int) -> number.Number {
  let assert Ok(num) = number.from_int(n)
  num
}

fn enum_document(count: Int) -> String {
  let labels =
    list.repeat(Nil, count)
    |> list.index_map(fn(_, i) { "\"l" <> int.to_string(i) <> "\"" })
    |> string.join(",")
  "{\"$schema\":\"https://json-schema.org/draft/2020-12/schema\","
  <> "\"type\":\"string\",\"enum\":["
  <> labels
  <> "]}"
}

pub fn hostile_repeated_label_document_test() {
  // A repeated label far into a long enum is found, with its index
  let text = string.replace(enum_document(2000), "\"l1999\"]", "\"l7\"]")
  contract.parse(text, value.default_limits())
  |> should.equal(
    Error(
      contract.InvalidDocument(contract.InvalidDefinition(
        [Field("enum"), codec.Index(1999)],
        codec.DuplicateEnumLabel("l7"),
      )),
    ),
  )
}

// A large enum from a remote schema loads and validates in linear time: the
// duplicate checks use sets, and a custom codec does not re-check its schema
// on each use.
pub fn hostile_large_enum_document_test() {
  let assert Ok(remote) =
    contract.parse(enum_document(100_000), value.default_limits())
  codec.decode(contract.value_codec(remote), value.String("l99999"))
  |> result.map(contract.value)
  |> should.equal(Ok(value.String("l99999")))
}

// Node 24 before 24.22.1 reads an escaped key as a key of an earlier document
// (V8 commit 93cd21e8254b fixes it), so the first document changes the second.
pub fn escaped_keys_do_not_depend_on_an_earlier_document_test() {
  let keys = fn(text) {
    let assert Ok(value.Object(members)) =
      value.parse(text, default_test_limits())
    list.map(members, fn(member) { member.0 }) |> list.sort(string.compare)
  }
  let assert Ok(_) =
    value.parse(
      "[{\"\":{\"\\uE000\":\"\",\"\\u005C\":0}}]",
      default_test_limits(),
    )
  keys("{\"\u{E000}\":true,\"\\u00A0\":3}")
  |> should.equal(["\u{00A0}", "\u{E000}"])

  keys("{\"\\r\":\"\",\"\\\\\":\"\"}") |> should.equal(["\r", "\\"])
  keys("{\"\\r\":\"\",\"\\f\":\"\"}") |> should.equal(["\u{000C}", "\r"])
}
