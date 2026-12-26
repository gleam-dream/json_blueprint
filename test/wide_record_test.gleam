//// A field name repeated late in a wide record still panics during conversion,
//// as a field repeated early does, on both sides of the width where the check
//// changes its method.

import gleam/int
import gleam/list
import gleam/string
import gleeunit/should
import json/blueprint/codec.{type Codec}
import json/blueprint/value

@external(erlang, "codec_test_ffi", "panic_message")
@external(javascript, "./codec_test_ffi.mjs", "panic_message")
fn panic_message(run: fn() -> a) -> Result(String, Nil)

fn nth(items: List(Int), index: Int) -> Int {
  let assert [item, ..] = list.drop(items, index)
  item
}

fn fields(names: List(String)) -> Codec(List(Int)) {
  use <- codec.record
  steps(names, 0, [])
}

fn steps(
  names: List(String),
  index: Int,
  done: List(fn(codec.Row(List(Int))) -> Int),
) -> codec.Record(List(Int)) {
  case names {
    [] ->
      codec.build(fn(row) {
        list.reverse(done) |> list.map(fn(item) { item(row) })
      })
    [name, ..rest] -> {
      use item <- codec.field(name, codec.int(), get: fn(items) {
        nth(items, index)
      })
      steps(rest, index + 1, [item, ..done])
    }
  }
}

fn names() -> List(String) {
  list.append(list.map(upto(20), fn(i) { "f" <> int.to_string(i) }), ["f3"])
}

pub fn a_late_repeated_field_panics_on_encode_test() {
  let wide = fields(names())
  let values = upto(21)
  let assert Ok(message) =
    panic_message(fn() { codec.encode_json(wide, values) })
  string.contains(message, "field \"f3\" appears twice") |> should.be_true
}

pub fn a_late_repeated_field_panics_on_decode_test() {
  let wide = fields(names())
  let text =
    "{"
    <> string.join(
      list.map(upto(20), fn(i) {
        "\"f" <> int.to_string(i) <> "\":" <> int.to_string(i)
      }),
      ",",
    )
    <> "}"
  let assert Ok(message) = panic_message(fn() { codec.decode_json(wide, text) })
  string.contains(message, "field \"f3\" appears twice") |> should.be_true
  let assert Ok(raw) = value.parse(text, value.default_limits())
  let assert Ok(message) = panic_message(fn() { codec.decode(wide, raw) })
  string.contains(message, "field \"f3\" appears twice") |> should.be_true
}

pub fn a_field_repeated_last_panics_at_every_width_test() {
  use count <- list.each([1, 2, 63, 64, 65, 200])
  let names = list.map(upto(count), fn(i) { "f" <> int.to_string(i) })
  let values = upto(count)
  let assert Ok(text) = codec.encode_json(fields(names), values)
  assert codec.decode_json(fields(names), text) == Ok(values)

  let wide = fields(list.append(names, ["f0"]))
  let assert Ok(message) =
    panic_message(fn() { codec.encode_json(wide, upto(count + 1)) })
  assert string.contains(message, "field \"f0\" appears twice")
}

/// 0 up to `count - 1`.
fn upto(count: Int) -> List(Int) {
  int.range(0, count, [], fn(done, i) { [i, ..done] }) |> list.reverse
}

/// Each field holds a record with a mistake of its own.
pub fn the_first_mistaken_field_is_the_one_named_test() {
  let twice = fn(name) { fields([name, name]) }
  let outer =
    codec.record(fn() {
      use left <- codec.field("left", twice("a"), get: fn(pair) {
        let #(left, _) = pair
        left
      })
      use right <- codec.field("right", twice("b"), get: fn(pair) {
        let #(_, right) = pair
        right
      })
      codec.build(fn(row) { #(left(row), right(row)) })
    })
  let assert Ok(message) =
    panic_message(fn() { codec.encode(outer, #([], [])) })
  assert string.contains(message, "field \"a\" appears twice")
}
