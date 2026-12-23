//// A field name repeated after more than sixteen distinct fields still panics
//// during conversion, as a field repeated early does.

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

/// 0 up to `count - 1`.
fn upto(count: Int) -> List(Int) {
  int.range(0, count, [], fn(done, i) { [i, ..done] }) |> list.reverse
}
