//// A codec over a set of formats reads every format it lists and writes a
//// value back in the format it was read in. These tests follow one record
//// that gains a field, `{"id"}` to `{"id", "note"}`, through a readers-first
//// rollout: release 1 reads and writes v1, release 2 reads v1 and v2 and
//// builds new values in v1, release 3 builds them in v2.

import gleam/option.{type Option, None, Some}
import gleam/string
import json/blueprint/codec.{type Codec}
import json/blueprint/contract
import json/blueprint/value
import stopping

@external(erlang, "codec_test_ffi", "panic_message")
@external(javascript, "./codec_test_ffi.mjs", "panic_message")
fn panic_message(run: fn() -> a) -> Result(String, Nil)

pub type V1 {
  V1(id: String)
}

pub type V2 {
  V2(id: String, note: String)
}

fn v1_codec() -> Codec(V1) {
  use <- codec.record
  use id <- codec.field("id", codec.string(), get: fn(r: V1) { r.id })
  codec.build(fn(row) { V1(id: id(row)) })
}

fn v2_codec() -> Codec(V2) {
  use <- codec.record
  use id <- codec.field("id", codec.string(), get: fn(r: V2) { r.id })
  use note <- codec.field("note", codec.string(), get: fn(r: V2) { r.note })
  codec.build(fn(row) { V2(id: id(row), note: note(row)) })
}

/// What releases 2 and 3 hold: a value in one of the formats they read.
pub type Record {
  RecordV1(V1)
  RecordV2(V2)
}

fn record_codec() -> Codec(Record) {
  codec.formats({
    use v1 <- codec.format(v1_codec(), RecordV1)
    use v2 <- codec.format(v2_codec(), RecordV2)
    codec.format_of(fn(record) {
      case record {
        RecordV1(record) -> v1(record)
        RecordV2(record) -> v2(record)
      }
    })
  })
}

const v1_document = "{\"id\":\"a\"}"

const v2_document = "{\"id\":\"a\",\"note\":\"n\"}"

// --- the data loss this codec removes -----------------------------------------

pub type GetterTrick {
  GetterTrick(id: String, note: Option(String))
}

/// Release 2 as the guide used to teach it: read the note, never write it.
fn getter_trick_codec() -> Codec(GetterTrick) {
  use <- codec.record
  use id <- codec.field("id", codec.string(), get: fn(r: GetterTrick) { r.id })
  use note <- codec.optional_field("note", codec.string(), get: fn(_) { None })
  codec.build(fn(row) { GetterTrick(id: id(row), note: note(row)) })
}

/// Why the guide changed: the getter trick reads the note and drops it when
/// it writes the record back.
pub fn the_getter_trick_drops_the_note_test() {
  let assert Ok(read) = codec.decode_json(getter_trick_codec(), v2_document)
  assert read == GetterTrick("a", Some("n"))
  assert codec.encode_json(getter_trick_codec(), read) == Ok(v1_document)
}

/// A release-2 service reads a release-3 document and writes it back: the
/// note survives.
pub fn release_2_writes_back_what_it_read_test() {
  let assert Ok(read) = codec.decode_json(record_codec(), v2_document)
  assert read == RecordV2(V2("a", "n"))
  assert codec.encode_json(record_codec(), read) == Ok(v2_document)
}

// --- each format --------------------------------------------------------------

pub fn each_format_round_trips_test() {
  let assert Ok(RecordV1(V1("a")) as old) =
    codec.decode_json(record_codec(), v1_document)
  assert codec.encode_json(record_codec(), old) == Ok(v1_document)
  assert codec.encode(record_codec(), old)
    == Ok(value.Object([#("id", value.String("a"))]))
  let assert Ok(written) = codec.encode(record_codec(), RecordV2(V2("a", "n")))
  let assert Ok(RecordV2(V2("a", "n")) as new) =
    codec.decode(record_codec(), written)
  assert codec.encode_json(record_codec(), new) == Ok(v2_document)
}

/// Release 2 builds new values in v1, so release 1 still reads what it
/// writes; release 3 builds them in v2.
pub fn a_new_value_is_written_in_the_format_it_was_built_in_test() {
  let assert Ok(release_2_writes) =
    codec.encode_json(record_codec(), RecordV1(V1("b")))
  let assert Ok(V1("b")) = codec.decode_json(v1_codec(), release_2_writes)
  let assert Ok(release_3_writes) =
    codec.encode_json(record_codec(), RecordV2(V2("b", "m")))
  let assert Ok(RecordV2(V2("b", "m"))) =
    codec.decode_json(record_codec(), release_3_writes)
}

pub fn a_document_in_no_format_is_refused_with_each_failure_test() {
  let assert Error(error) =
    codec.decode_json(record_codec(), "{\"id\":\"a\",\"tag\":\"x\"}")
  assert error
    == codec.DecodeError(
      [],
      codec.NoMatchingFormat([
        codec.DecodeError([codec.Field("tag")], codec.UnknownField),
        codec.DecodeError([codec.Field("note")], codec.MissingField),
      ]),
    )
  assert codec.describe_decode_error(error)
    == "$: in none of the formats (format 0: $: unknown field; "
    <> "format 1: $[\"note\"]: missing field)"
  // The same failure from a `Value`, and at the path of an enclosing field.
  let assert Ok(parsed) = value.parse("[1]", value.default_limits())
  let assert Error(codec.DecodeError(
    [codec.Index(0)],
    codec.NoMatchingFormat([
      codec.DecodeError([], codec.ExpectedObject),
      codec.DecodeError([], codec.ExpectedObject),
    ]),
  )) = codec.decode(codec.list(record_codec()), parsed)
}

// --- the schema a partner validates against ------------------------------------

pub fn the_schema_is_the_union_of_the_formats_test() {
  let assert Ok(text) = codec.schema_json(record_codec())
  assert text
    == "{\"$schema\":\"https://json-schema.org/draft/2020-12/schema\","
    <> "\"anyOf\":[{\"type\":\"object\",\"properties\":{\"id\":{\"type\":\"string\"}},"
    <> "\"required\":[\"id\"],\"additionalProperties\":false},"
    <> "{\"type\":\"object\",\"properties\":{\"id\":{\"type\":\"string\"},"
    <> "\"note\":{\"type\":\"string\"}},\"required\":[\"id\",\"note\"],"
    <> "\"additionalProperties\":false}]}"
  let assert Ok(schema) = codec.schema(record_codec())
  let assert codec.OtherSchema(_) = codec.view(schema)
}

/// The published release-2 schema, loaded by a partner, accepts documents
/// in both formats and refuses one in neither, as the codec does.
pub fn a_contract_of_the_published_schema_accepts_both_formats_test() {
  let assert Ok(text) = codec.schema_json(record_codec())
  let assert Ok(published) = contract.parse(text, value.default_limits())
  let assert Ok(own) = contract.from_codec(record_codec())
  assert contract.same_schema(published, own)
  [v1_document, v2_document]
  |> list_each(fn(document) {
    let assert Ok(parsed) = value.parse(document, value.default_limits())
    let assert Ok(validated) = contract.validate(published, parsed)
    let assert Ok(read) = contract.decode(record_codec(), validated)
    assert codec.encode_json(record_codec(), read) == Ok(document)
  })
  let assert Ok(neither) =
    value.parse("{\"id\":\"a\",\"tag\":\"x\"}", value.default_limits())
  // Validation names unknown members before missing ones, as it does for
  // any closed object.
  let assert Error(contract.ValidationError(
    [],
    codec.NoMatchingFormat([
      codec.DecodeError([codec.Field("tag")], codec.UnknownField),
      codec.DecodeError([codec.Field("tag")], codec.UnknownField),
    ]),
  )) = contract.validate(published, neither)
}

fn list_each(items: List(a), run: fn(a) -> Nil) -> Nil {
  case items {
    [] -> Nil
    [item, ..rest] -> {
      run(item)
      list_each(rest, run)
    }
  }
}

pub fn the_order_of_formats_does_not_affect_matching_test() {
  let reversed =
    codec.formats({
      use v2 <- codec.format(v2_codec(), RecordV2)
      use v1 <- codec.format(v1_codec(), RecordV1)
      codec.format_of(fn(record) {
        case record {
          RecordV1(record) -> v1(record)
          RecordV2(record) -> v2(record)
        }
      })
    })
  let assert Ok(left) = contract.from_codec(reversed)
  let assert Ok(right) = contract.from_codec(record_codec())
  assert contract.same_schema(left, right)
}

pub fn a_document_loads_disjoint_alternatives_as_formats_test() {
  let assert Ok(loaded) =
    contract.parse(
      "{\"$schema\":\"https://json-schema.org/draft/2020-12/schema\","
        <> "\"anyOf\":[{\"type\":\"string\"},{\"type\":\"integer\"}]}",
      value.default_limits(),
    )
  let either =
    codec.formats({
      use text <- codec.format(codec.string(), Text)
      use count <- codec.format(codec.int(), Count)
      codec.format_of(fn(item) {
        case item {
          Text(item) -> text(item)
          Count(item) -> count(item)
        }
      })
    })
  let assert Ok(own) = contract.from_codec(either)
  assert contract.same_schema(loaded, own)
}

pub fn a_document_with_overlapping_alternatives_is_refused_test() {
  let assert Error(contract.InvalidDocument(contract.InvalidDefinition(
    [codec.Field("anyOf"), codec.Index(2)],
    codec.OverlappingFormats(1, 2),
  ))) =
    contract.parse(
      "{\"$schema\":\"https://json-schema.org/draft/2020-12/schema\","
        <> "\"anyOf\":[{\"type\":\"string\"},{\"type\":\"integer\"},"
        <> "{\"type\":\"number\"}]}",
      value.default_limits(),
    )
  // One alternative, or a null alternative beside two others, is still not
  // a supported form.
  let assert Error(contract.InvalidDocument(contract.UnsupportedDocument(
    [codec.Field("anyOf")],
    contract.ArbitraryUnion,
  ))) =
    contract.parse(
      "{\"$schema\":\"https://json-schema.org/draft/2020-12/schema\","
        <> "\"anyOf\":[{\"type\":\"string\"}]}",
      value.default_limits(),
    )
  let assert Error(contract.InvalidDocument(contract.UnsupportedDocument(
    [codec.Field("anyOf")],
    contract.ArbitraryUnion,
  ))) =
    contract.parse(
      "{\"$schema\":\"https://json-schema.org/draft/2020-12/schema\","
        <> "\"anyOf\":[{\"type\":\"null\"},{\"type\":\"string\"},"
        <> "{\"type\":\"integer\"}]}",
      value.default_limits(),
    )
}

// --- the definition --------------------------------------------------------------

pub type Either {
  Text(String)
  Count(Int)
}

pub type Loose {
  Strict(V1)
  Optional(GetterTrick)
}

/// v1 and a v2 whose note is optional both match `{"id":"a"}`, so the
/// document would not say which format it is in.
fn overlapping_codec() -> Codec(Loose) {
  codec.formats({
    use strict <- codec.format(v1_codec(), Strict)
    use optional <- codec.format(getter_trick_codec(), Optional)
    codec.format_of(fn(item) {
      case item {
        Strict(item) -> strict(item)
        Optional(item) -> optional(item)
      }
    })
  })
}

pub fn formats_that_share_a_document_are_a_definition_mistake_test() {
  stopping.with(
    fn() { codec.schema(overlapping_codec()) },
    codec.OverlappingFormats(0, 1),
  )
  stopping.with(
    fn() {
      codec.schema(
        codec.formats({
          use first <- codec.format(v1_codec(), fn(item) { item })
          use second <- codec.format(v1_codec(), fn(item) { item })
          codec.format_of(fn(item) {
            case item {
              V1("") -> first(item)
              _ -> second(item)
            }
          })
        }),
      )
    },
    codec.OverlappingFormats(0, 1),
  )
  let assert Ok(message) =
    panic_message(fn() { codec.encode(overlapping_codec(), Strict(V1("a"))) })
  assert string.contains(message, "formats 0 and 1 can match the same document")
  let assert Ok(_) =
    panic_message(fn() { codec.decode_json(overlapping_codec(), v1_document) })
}

pub fn disjoint_shapes_are_accepted_test() {
  // A required member the other format lacks.
  let assert Ok(_) = codec.schema(record_codec())
  // Enums without a shared label.
  let assert Ok(_) =
    codec.schema(
      codec.formats({
        use a <- codec.format(codec.string_enum([#("a", 1)]), Count)
        use b <- codec.format(codec.string_enum([#("b", 2)]), Count)
        codec.format_of(fn(item) {
          case item {
            Count(1) -> a(1)
            _ -> b(2)
          }
        })
      }),
    )
  // A tagged union beside a record without its members.
  let tagged =
    codec.union({
      use count <- codec.variant("count", codec.int(), fn(item) { item })
      codec.match(count)
    })
  let assert Ok(_) =
    codec.schema(
      codec.formats({
        use union <- codec.format(tagged, Count)
        use plain <- codec.format(v1_codec(), fn(r: V1) { Text(r.id) })
        codec.format_of(fn(item) {
          case item {
            Count(item) -> union(item)
            Text(id) -> plain(V1(id))
          }
        })
      }),
    )
  // An integer and any value share every integer.
  stopping.with(
    fn() {
      codec.schema(
        codec.formats({
          use whole <- codec.format(codec.int(), Count)
          use any <- codec.format(codec.value(), fn(_) { Count(0) })
          codec.format_of(fn(item) {
            case item {
              Count(item) -> whole(item)
              Text(_) -> any(value.Null)
            }
          })
        }),
      )
    },
    codec.OverlappingFormats(0, 1),
  )
}

pub fn no_formats_is_a_definition_mistake_test() {
  stopping.with(
    fn() {
      codec.schema(codec.formats(codec.format_of(fn(_: Record) { panic })))
    },
    codec.EmptyFormats,
  )
}

/// Without a schema the overlap cannot be checked, so the first listed
/// format that reads a document wins, and the set has no schema.
pub fn a_format_without_a_schema_is_read_in_the_listed_order_test() {
  let opaque_v1 =
    codec.custom(
      encode: codec.encode(v1_codec(), _),
      decode: codec.decode(v1_codec(), _),
      schema: None,
      placeholder: V1(""),
    )
  let either =
    codec.formats({
      use first <- codec.format(opaque_v1, Strict)
      use second <- codec.format(getter_trick_codec(), Optional)
      codec.format_of(fn(item) {
        case item {
          Strict(item) -> first(item)
          Optional(item) -> second(item)
        }
      })
    })
  assert codec.schema(either) == Error(codec.UnknownSchema)
  let assert Error(codec.UnknownSchema) = codec.schema(either)
  let assert Ok(Strict(V1("a"))) = codec.decode_json(either, v1_document)
  let assert Ok(Optional(GetterTrick("a", Some("n")))) =
    codec.decode_json(either, v2_document)
}

pub fn a_single_format_has_that_formats_schema_test() {
  let only =
    codec.formats({
      use v1 <- codec.format(v1_codec(), fn(item) { item })
      codec.format_of(v1)
    })
  assert codec.schema(only) == codec.schema(v1_codec())
}

pub fn a_value_tagged_by_another_set_panics_test() {
  // The inner set's `format_of` wrongly returns the outer set's tagging.
  let leaking =
    codec.formats({
      use outer <- codec.format(v1_codec(), RecordV1)
      let inner =
        codec.formats({
          use _ <- codec.format(v2_codec(), RecordV2)
          codec.format_of(fn(_) { outer(V1("x")) })
        })
      codec.format_of(fn(record) {
        let _ = codec.encode(inner, record)
        outer(V1("x"))
      })
    })
  let assert Ok(_) = codec.schema(leaking)
  let assert Ok(message) =
    panic_message(fn() { codec.encode(leaking, RecordV1(V1("x"))) })
  assert string.contains(message, "tagged by another")
}

pub fn a_format_set_nests_in_nullable_and_records_test() {
  let maybe = codec.nullable(record_codec())
  assert codec.encode_json(maybe, None) == Ok("null")
  let assert Ok(Some(RecordV2(V2("a", "n")))) =
    codec.decode_json(maybe, v2_document)
}

// --- when the set is checked --------------------------------------------------

@external(erlang, "codec_probe_ffi", "log")
@external(javascript, "./codec_probe_ffi.mjs", "log")
fn log(entry: String) -> Nil

@external(erlang, "codec_probe_ffi", "take")
@external(javascript, "./codec_probe_ffi.mjs", "take")
fn take() -> List(String)

/// The set was checked when it was built, so using it does not describe the
/// formats again: it runs each record function as often as the record alone.
pub fn a_kept_set_does_not_check_its_formats_again_test() {
  let logged = {
    use <- codec.record
    log("record")
    use id <- codec.field("id", codec.string(), get: fn(r: V1) { r.id })
    codec.build(fn(row) { V1(id: id(row)) })
  }
  let set =
    codec.formats({
      use v1 <- codec.format(logged, RecordV1)
      use v2 <- codec.format(v2_codec(), RecordV2)
      codec.format_of(fn(record) {
        case record {
          RecordV1(record) -> v1(record)
          RecordV2(record) -> v2(record)
        }
      })
    })
  let runs = fn(use_codec: fn() -> a) {
    take()
    use_codec()
    take()
  }
  assert runs(fn() { codec.encode(set, RecordV1(V1("a"))) })
    == runs(fn() { codec.encode(logged, V1("a")) })
  assert runs(fn() { codec.decode_json(set, v1_document) })
    == runs(fn() { codec.decode_json(logged, v1_document) })
}

fn three_formats(
  first: Codec(String),
  second: Codec(String),
  third: Codec(String),
) -> Codec(#(Int, String)) {
  codec.formats({
    use a <- codec.format(first, fn(item) { #(0, item) })
    use b <- codec.format(second, fn(item) { #(1, item) })
    use c <- codec.format(third, fn(item) { #(2, item) })
    codec.format_of(fn(item) {
      case item {
        #(0, item) -> a(item)
        #(1, item) -> b(item)
        #(_, item) -> c(item)
      }
    })
  })
}

fn without_schema() -> Codec(String) {
  codec.custom(
    encode: codec.encode(codec.string(), _),
    decode: codec.decode(codec.string(), _),
    schema: None,
    placeholder: "",
  )
}

/// A mistake inside one format is a mistake of the set, so the set is refused
/// for a document in another format too.
pub fn a_mistake_inside_one_format_refuses_the_set_test() {
  let set = fn() {
    three_formats(
      codec.string_enum([#("a", "a")]),
      codec.string_enum([]),
      codec.string_enum([#("c", "c")]),
    )
  }
  stopping.with(fn() { codec.schema(set()) }, codec.EmptyEnum)
  let assert Ok(message) =
    panic_message(fn() { codec.encode(set(), #(0, "a")) })
  assert string.contains(message, "enum")
  let assert Ok(_) = panic_message(fn() { codec.decode_json(set(), "\"a\"") })
}

/// A format without a schema does not switch the check off for the others.
pub fn formats_with_schemas_are_compared_beside_one_without_test() {
  stopping.with(
    fn() {
      codec.schema(three_formats(
        codec.string(),
        codec.string(),
        without_schema(),
      ))
    },
    codec.OverlappingFormats(0, 1),
  )
  stopping.with(
    fn() {
      codec.schema(three_formats(
        codec.string(),
        without_schema(),
        codec.string(),
      ))
    },
    codec.OverlappingFormats(0, 2),
  )
  stopping.with(
    fn() {
      codec.schema(three_formats(
        without_schema(),
        codec.string(),
        codec.string(),
      ))
    },
    codec.OverlappingFormats(1, 2),
  )
  let assert Error(codec.UnknownSchema) =
    codec.schema(three_formats(
      codec.string_enum([#("a", "a")]),
      without_schema(),
      codec.string_enum([#("c", "c")]),
    ))
}
