//// A definition mistake stops the program where it is made: in the call that
//// makes it, before any value or document is seen. So a codec that exists is
//// valid, except a record, whose block runs when the record is used.

import gleam/list
import gleam/option.{type Option}
import gleam/string
import json/blueprint/codec.{type Codec}
import json/blueprint/codegen
import json/blueprint/contract
import json/blueprint/number
import json/blueprint/value

@external(erlang, "codec_test_ffi", "panic_message")
@external(javascript, "./codec_test_ffi.mjs", "panic_message")
fn panic_message(run: fn() -> a) -> Result(String, Nil)

fn stops(make: fn() -> a, because: String) -> Nil {
  let assert Ok(message) = panic_message(make)
  assert string.contains(message, because)
}

pub type Shape {
  Circle(Int)
  Label(String)
}

pub fn an_enum_stops_test() {
  stops(fn() { codec.string_enum([]) }, "no labels")
  stops(fn() { codec.string_enum([#("a", 1), #("a", 2)]) }, "\"a\" appears")
  stops(fn() { codec.string_enum([#("a", 1), #("b", 1)]) }, "\"b\" repeats")
  let many =
    list.repeat(Nil, 20)
    |> list.index_map(fn(_, index) { #(string.repeat("x", index % 19), index) })
  stops(fn() { codec.string_enum(many) }, "appears twice")
}

pub fn reversed_bounds_stop_test() {
  stops(fn() { codec.integer_between(5, 1) }, "are reversed")
  let assert Ok(low) = number.parse("0.5", number.default_limits())
  let assert Ok(high) = number.parse("1.5", number.default_limits())
  stops(fn() { codec.number_between(high, low) }, "are reversed")
}

pub fn a_union_stops_test() {
  stops(
    fn() { codec.union(codec.match(fn(_: Shape) { panic })) },
    "no variants",
  )
  stops(
    fn() {
      codec.union({
        use circle <- codec.variant("x", codec.int(), Circle)
        use label <- codec.variant("x", codec.string(), Label)
        codec.match(fn(shape) {
          case shape {
            Circle(n) -> circle(n)
            Label(s) -> label(s)
          }
        })
      })
    },
    "\"x\" appears twice",
  )
}

pub fn a_format_set_stops_test() {
  stops(
    fn() { codec.formats(codec.format_of(fn(_: Shape) { panic })) },
    "no format",
  )
  stops(
    fn() {
      codec.formats({
        use circle <- codec.format(codec.int(), Circle)
        use _ <- codec.format(codec.integer_between(0, 1), Circle)
        codec.format_of(fn(shape) {
          case shape {
            Circle(n) -> circle(n)
            Label(_) -> panic
          }
        })
      })
    },
    "can match the same document",
  )
}

pub fn a_nullable_of_a_nullable_stops_test() {
  let stopped = fn(inner: Codec(a)) {
    stops(fn() { codec.nullable(inner) }, "already be null")
  }
  stopped(codec.nullable(codec.int()))
  stopped(codec.value())
  stopped(codec.describe(codec.nullable(codec.int()), "x"))
  stopped(codec.map(codec.nullable(codec.int()), fn(x) { x }, fn(x) { x }))
  stopped(codec.try_map(codec.nullable(codec.int()), Ok, Ok, option.None))
  let assert Ok(or_null) = codec.schema(codec.nullable(codec.int()))
  stopped(without_input(option.Some(or_null)))
}

fn without_input(schema: Option(codec.Schema)) -> Codec(Nil) {
  codec.custom(
    encode: fn(_) { Ok(value.Null) },
    decode: fn(_) { Ok(Nil) },
    schema:,
    placeholder: Nil,
  )
}

/// The set has no schema that could tell. The format itself knows.
pub fn a_nullable_of_a_set_with_a_nullable_format_stops_test() {
  let set =
    codec.formats({
      use one <- codec.format(codec.nullable(without_input(option.None)), fn(x) {
        x
      })
      codec.format_of(one)
    })
  assert codec.schema(set) == Error(codec.UnknownSchema)
  assert codec.try_nullable(set) == Error(codec.NestedNullable)
}

/// `recursive` opens its codec too late for `nullable` to see a `null`.
pub fn a_nullable_inside_recursive_is_refused_on_encoding_test() {
  let maybe = codec.recursive(fn() { codec.nullable(codec.int()) })
  let assert Ok(twice) = codec.try_nullable(maybe)
  assert codec.encode(twice, option.Some(option.None))
    == Error(codec.EncodeError([], codec.NullInsideNullable))
  assert codec.decode_json(twice, "null") == Ok(option.None)
}

pub type Order {
  Order(id: Int, kind: Option(Int), items: List(Int))
}

/// The mistake is in the last field. Each document here never reaches it:
/// the field is absent, or its list is empty, or an earlier field failed.
fn order() -> Codec(Order) {
  let kind = fn() { codec.string_enum([#("a", 1), #("a", 2)]) }
  use <- codec.record
  use id <- codec.field("id", codec.int(), get: fn(o: Order) { o.id })
  use items <- codec.field("items", codec.list(codec.int()), get: fn(o: Order) {
    o.items
  })
  use found <- codec.optional_field("kind", kind(), get: fn(o: Order) { o.kind })
  codec.build(fn(row) {
    Order(id: id(row), kind: found(row), items: items(row))
  })
}

pub fn a_record_stops_whatever_the_document_reaches_test() {
  list.each(
    ["{\"id\":1,\"items\":[]}", "{\"id\":\"wrong\",\"items\":[]}", "[]"],
    fn(document) {
      stops(fn() { codec.decode_json(order(), document) }, "\"a\" appears")
    },
  )
  stops(
    fn() { codec.encode(order(), Order(1, option.None, [])) },
    "\"a\" appears",
  )
}

pub fn loaded_labels_and_bounds_give_an_error_test() {
  assert codec.try_string_enum([#("a", 1), #("a", 2)])
    == Error(codec.DuplicateEnumLabel("a"))
  assert codec.try_integer_between(5, 1)
    == Error(codec.ReversedIntegerBounds(5, 1))
  let assert Ok(low) = number.parse("0.5", number.default_limits())
  let assert Ok(high) = number.parse("1.5", number.default_limits())
  assert codec.try_number_between(high, low)
    == Error(codec.ReversedNumberBounds(high, low))
  let assert Ok(labels) = codec.try_string_enum([#("a", 1), #("b", 2)])
  assert codec.decode_json(labels, "\"b\"") == Ok(2)
}

/// The codec of a contract loaded from a document with these members.
fn loaded(members: String) -> Codec(contract.ValidatedValue) {
  let dialect = "\"$schema\":\"https://json-schema.org/draft/2020-12/schema\""
  let assert Ok(found) =
    contract.parse("{" <> dialect <> members <> "}", value.default_limits())
  contract.value_codec(found)
}

fn either(
  one: Codec(a),
  other: Codec(b),
) -> Result(Codec(Bool), codec.DefinitionError) {
  codec.try_formats({
    use _ <- codec.format(one, fn(_) { True })
    use _ <- codec.format(other, fn(_) { False })
    codec.format_of(fn(_) { panic })
  })
}

/// The codec of a loaded contract is loaded data too.
pub fn a_loaded_contract_gives_an_error_test() {
  let or_null = loaded(",\"anyOf\":[{\"type\":\"null\"},{\"type\":\"string\"}]")
  assert codec.try_nullable(or_null) == Error(codec.NestedNullable)
  assert codec.try_nullable(loaded("")) == Error(codec.NestedNullable)
  let assert Ok(text) = codec.try_nullable(loaded(",\"type\":\"string\""))
  assert codec.decode_json(text, "null") == Ok(option.None)

  assert either(codec.string(), or_null)
    == Error(codec.OverlappingFormats(0, 1))
  assert codec.try_formats(codec.format_of(fn(_: Int) { panic }))
    == Error(codec.EmptyFormats)
  let assert Ok(set) = either(codec.int(), or_null)
  assert codec.decode_json(set, "1") == Ok(True)
  assert codec.decode_json(set, "null") == Ok(False)
}

fn repeated() -> Codec(Int) {
  use <- codec.record
  use a <- codec.field("a", codec.int(), get: fn(n: Int) { n })
  use _ <- codec.field("a", codec.int(), get: fn(n: Int) { n })
  codec.build(a)
}

/// A record's own mistakes stop as soon as anything that holds the record is
/// used, whatever the document reaches.
pub fn a_record_inside_a_codec_stops_whatever_the_document_reaches_test() {
  let because = "\"a\" appears twice"
  stops(fn() { codec.decode_json(codec.list(repeated()), "[]") }, because)
  stops(fn() { codec.decode_json(codec.nullable(repeated()), "null") }, because)
  let holder = {
    use <- codec.record
    use a <- codec.optional_field("x", repeated(), get: fn(n) { n })
    codec.build(a)
  }
  stops(fn() { codec.decode_json(holder, "{}") }, because)
  stops(fn() { codec.encode(holder, option.None) }, because)
}

pub fn a_check_placed_at_no_field_stops_test() {
  let misplaced =
    codec.record(fn() {
      codec.field(
        "total",
        codec.int(),
        get: fn(n: Int) { n },
        then: codec.build,
      )
      |> codec.verify(at: "totl", check: fn(_) { Ok(Nil) })
    })
  stops(fn() { codec.decode_json(codec.list(misplaced), "[]") }, "\"totl\"")
}

/// Asking for the schema is how a program finds a record's mistake at startup,
/// so it walks the whole codec, past the parts that have no schema.
pub fn the_schema_finds_a_bad_record_behind_an_unknown_schema_test() {
  let unknown =
    codec.custom(
      encode: Ok,
      decode: Ok,
      schema: option.None,
      placeholder: value.Null,
    )
  let because = "\"a\" appears twice"
  stops(fn() { codec.schema(codec.pair(unknown, repeated())) }, because)
  let union =
    codec.union({
      use first <- codec.variant("first", unknown, fn(_) { Circle(0) })
      use second <- codec.variant("second", repeated(), Circle)
      codec.match(fn(shape) {
        case shape {
          Circle(n) -> second(n)
          Label(_) -> first(value.Null)
        }
      })
    })
  stops(fn() { codec.schema(union) }, because)
  let set =
    codec.record(fn() {
      use a <- codec.field("a", unknown, get: fn(_: Int) { value.Null })
      use b <- codec.field("b", repeated(), get: fn(n: Int) { n })
      codec.build(fn(row) {
        let _ = a(row)
        b(row)
      })
    })
  stops(fn() { codec.schema(set) }, because)
}

/// Text that is not JSON is refused before the record is opened.
pub fn a_wrong_record_is_not_opened_for_text_that_is_not_json_test() {
  let assert Error(codec.DecodeError([], codec.InvalidJson(_))) =
    codec.decode_json(repeated(), "{")
}

/// A library that asks for the schema of a type that contains itself gets an
/// error it can handle.
pub fn a_recursive_codec_answers_that_it_has_no_schema_test() {
  let tree = codec.list(codec.recursive(fn() { codec.int() }))
  assert codec.schema(tree) == Error(codec.UnknownSchema)
  assert codec.schema_json(tree) == Error(codec.UnknownSchema)
  let assert Error(codec.UnknownSchema) = contract.from_codec(tree)
}

/// A mistake in a record names the record by its fields, because the panic
/// comes from the first use and not from the line that made it.
pub fn a_wrong_record_is_named_by_its_fields_test() {
  let stopped = "json_blueprint: invalid codec definition: "
  let person = {
    use <- codec.record
    use id <- codec.field("id", codec.int(), get: fn(n: Int) { n })
    use _ <- codec.field("name", codec.string(), get: fn(_) { "" })
    use _ <- codec.field("id", codec.int(), get: fn(n) { n })
    codec.build(id)
  }
  assert panic_message(fn() { codec.schema(codec.list(person)) })
    == Ok(
      stopped
      <> "field \"id\" appears twice; the record has the fields "
      <> "\"id\", \"name\", \"id\"",
    )
  let empty =
    codec.record(fn() {
      codec.build(fn(_) { Nil })
      |> codec.verify(at: "id", check: fn(_) { Ok(Nil) })
    })
  assert panic_message(fn() { codec.schema(empty) })
    == Ok(
      stopped
      <> codec.describe_definition_error(codec.CheckAtNoField("id"))
      <> "; the record has no fields",
    )
  let twice = fn() {
    let a = codegen.required("a", codegen.int())
    codegen.object(codegen.combine(a, a))
  }
  stops(twice, "; the record has the fields \"a\", \"a\"")
}
