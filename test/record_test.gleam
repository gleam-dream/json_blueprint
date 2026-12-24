//// What a record promises beyond its fields: readers belong to one record,
//// and `verify` checks across fields in both directions.

import gleam/result
import gleam/string
import json/blueprint/codec.{type Codec}
import json/blueprint/value

@external(erlang, "codec_test_ffi", "panic_message")
@external(javascript, "./codec_test_ffi.mjs", "panic_message")
fn panic_message(run: fn() -> a) -> Result(String, Nil)

type Span {
  Span(start: Int, end: Int)
}

fn span_codec() -> Codec(Span) {
  use <- codec.record
  use start <- codec.field("start", codec.int(), get: fn(s: Span) { s.start })
  use end <- codec.field("end", codec.int(), get: fn(s: Span) { s.end })
  codec.build(fn(row) { Span(start: start(row), end: end(row)) })
  |> codec.verify(at: "end", check: fn(span) {
    case span.start <= span.end {
      True -> Ok(Nil)
      False -> Error("ends before it starts")
    }
  })
  |> codec.verify(at: "start", check: fn(span) {
    case span.start >= 0 {
      True -> Ok(Nil)
      False -> Error("starts below zero")
    }
  })
}

/// Decode by both routes, which must agree.
fn decode(codec: Codec(a), text: String) -> Result(a, codec.DecodeError) {
  let assert Ok(raw) = value.parse(text, value.default_limits())
  let found = codec.decode_json(codec, text)
  assert codec.decode(codec, raw) == found
  found
}

pub fn a_check_across_fields_reports_at_its_field_test() {
  assert decode(span_codec(), "{\"start\":1,\"end\":2}") == Ok(Span(1, 2))
  assert decode(span_codec(), "{\"start\":2,\"end\":1}")
    == Error(codec.DecodeError(
      [codec.Field("end")],
      codec.Custom("ends before it starts"),
    ))
  assert codec.encode(span_codec(), Span(2, 1))
    == Error(codec.EncodeError(
      [codec.Field("end")],
      codec.Custom("ends before it starts"),
    ))
}

pub fn checks_run_in_the_order_written_test() {
  let assert Error(error) = decode(span_codec(), "{\"start\":-1,\"end\":-2}")
  assert error.path == [codec.Field("end")]
  let assert Error(error) = codec.encode(span_codec(), Span(-1, -2))
  assert error.path == [codec.Field("end")]
}

/// A check sees a whole record, so a missing, wrong or unknown field is
/// reported first.
pub fn a_check_runs_after_the_fields_are_accepted_test() {
  let assert Error(error) =
    decode(span_codec(), "{\"start\":2,\"end\":1,\"more\":0}")
  assert error == codec.DecodeError([codec.Field("more")], codec.UnknownField)
  let assert Error(error) = decode(span_codec(), "{\"start\":2}")
  assert error.reason == codec.MissingField
}

fn misplaced() -> Codec(Int) {
  use <- codec.record
  use n <- codec.field("n", codec.int(), get: fn(n) { n })
  codec.build(n)
  |> codec.verify(at: "m", check: fn(_) { Ok(Nil) })
}

pub fn a_check_at_no_field_is_a_definition_mistake_test() {
  assert codec.check(misplaced()) |> result.replace(Nil)
    == Error(codec.CheckAtNoField("m"))
  let assert Ok(message) =
    panic_message(fn() { codec.decode_json(misplaced(), "{\"n\":1}") })
  assert string.contains(message, "\"m\"")
  let assert Ok(message) =
    panic_message(fn() { codec.encode_json(misplaced(), 1) })
  assert string.contains(message, "\"m\"")
}

type Pair {
  Pair(left: Int, right: Int)
  Around(inner: Pair)
}

/// The types cannot tell two records of one type apart, so the identity does:
/// the reader stops and does not take another field's value.
pub fn a_reader_refuses_the_row_of_another_record_test() {
  let outer = {
    use <- codec.record
    use left <- codec.field("left", codec.int(), get: fn(p) {
      let assert Pair(left:, ..) = p
      left
    })
    let inner = {
      use <- codec.record
      use right <- codec.field("right", codec.int(), get: fn(p) {
        let assert Pair(right:, ..) = p
        right
      })
      codec.build(fn(row) { Pair(left(row), right(row)) })
    }
    use inner <- codec.field("inner", inner, get: fn(p) {
      let assert Around(inner) = p
      inner
    })
    codec.build(fn(row) { Around(inner(row)) })
  }
  let assert Ok(message) =
    panic_message(fn() {
      codec.decode_json(outer, "{\"left\":1,\"inner\":{\"right\":2}}")
    })
  assert string.contains(message, "another record's row")
}

pub fn a_record_without_fields_is_the_empty_object_test() {
  let empty = codec.record(fn() { codec.build(fn(_) { "none" }) })
  assert codec.encode_json(empty, "none") == Ok("{}")
  assert decode(empty, "{}") == Ok("none")
  assert decode(empty, "{\"a\":1}")
    == Error(codec.DecodeError([codec.Field("a")], codec.UnknownField))
}
