//// Observations only: one use of a record codec, and lists of records, as JSON
//// text. Run with `gleam run -m record_benchmark_runner --target
//// erlang|javascript`. Each line is the median of 25 samples of about 4 ms.
//// "parse only" is the native parser alone, a part of every decode; compare it
//// between two builds to see whether the machine was equally busy.
////
//// On Erlang a small heap moves the garbage collections between two builds, so
//// compare them with `ERL_FLAGS="+hms 2000000"`.

import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import json/blueprint/codec.{type Codec}
import json/blueprint/value

@external(erlang, "bench_ffi", "monotonic_nanos")
@external(javascript, "./bench_ffi.mjs", "monotonic_nanos")
fn monotonic_nanos() -> Int

type Place {
  Place(city: String, zip: String)
}

type Line {
  Line(
    sku: String,
    count: Int,
    price: Float,
    note: Option(String),
    gift: Bool,
    place: Place,
  )
}

type Wide {
  Wide(
    a: Int,
    b: Int,
    c: Int,
    d: Int,
    e: Int,
    f: Int,
    g: Option(String),
    h: Option(String),
    i: Option(String),
    j: Option(String),
  )
}

fn id_codec() -> Codec(String) {
  use <- codec.record
  use id <- codec.field("id", codec.string(), get: fn(found) { found })
  codec.build(fn(row) { id(row) })
}

fn place_codec() -> Codec(Place) {
  use <- codec.record
  use city <- codec.field("city", codec.string(), get: fn(p: Place) { p.city })
  use zip <- codec.field("zip", codec.string(), get: fn(p: Place) { p.zip })
  codec.build(fn(row) { Place(city: city(row), zip: zip(row)) })
}

fn line_codec() -> Codec(Line) {
  use <- codec.record
  use sku <- codec.field("sku", codec.string(), get: fn(l: Line) { l.sku })
  use count <- codec.field("count", codec.int(), get: fn(l: Line) { l.count })
  use price <- codec.field("price", codec.float(), get: fn(l: Line) { l.price })
  use note <- codec.optional_field("note", codec.string(), get: fn(l: Line) {
    l.note
  })
  use gift <- codec.field("gift", codec.bool(), get: fn(l: Line) { l.gift })
  use place <- codec.field("place", place_codec(), get: fn(l: Line) { l.place })
  codec.build(fn(row) {
    Line(
      sku: sku(row),
      count: count(row),
      price: price(row),
      note: note(row),
      gift: gift(row),
      place: place(row),
    )
  })
}

fn wide_codec() -> Codec(Wide) {
  use <- codec.record
  use a <- codec.field("a", codec.int(), get: fn(w: Wide) { w.a })
  use b <- codec.field("b", codec.int(), get: fn(w: Wide) { w.b })
  use c <- codec.field("c", codec.int(), get: fn(w: Wide) { w.c })
  use d <- codec.field("d", codec.int(), get: fn(w: Wide) { w.d })
  use e <- codec.field("e", codec.int(), get: fn(w: Wide) { w.e })
  use f <- codec.field("f", codec.int(), get: fn(w: Wide) { w.f })
  use g <- codec.optional_field("g", codec.string(), get: fn(w: Wide) { w.g })
  use h <- codec.optional_field("h", codec.string(), get: fn(w: Wide) { w.h })
  use i <- codec.optional_field("i", codec.string(), get: fn(w: Wide) { w.i })
  use j <- codec.optional_field("j", codec.string(), get: fn(w: Wide) { w.j })
  codec.build(fn(row) {
    Wide(
      a: a(row),
      b: b(row),
      c: c(row),
      d: d(row),
      e: e(row),
      f: f(row),
      g: g(row),
      h: h(row),
      i: i(row),
      j: j(row),
    )
  })
}

fn deep_codec(depth: Int) -> Codec(Int) {
  case depth {
    0 -> codec.int()
    _ -> {
      let inner = deep_codec(depth - 1)
      use <- codec.record
      use item <- codec.field("a", inner, get: fn(found) { found })
      codec.build(fn(row) { item(row) })
    }
  }
}

fn repeat(count: Int, work: fn() -> a) -> Nil {
  case count {
    0 -> Nil
    _ -> {
      work()
      repeat(count - 1, work)
    }
  }
}

fn timed(count: Int, work: fn() -> a) -> Int {
  let start = monotonic_nanos()
  repeat(count, work)
  monotonic_nanos() - start
}

/// How many calls take about 4 ms.
fn calls(count: Int, work: fn() -> a) -> Int {
  case timed(count, work) > 4_000_000 {
    True -> count
    False -> calls(count * 2, work)
  }
}

fn observe(name: String, work: fn() -> a) -> Nil {
  let count = calls(1, work)
  repeat(count * 5, work)
  let samples =
    list.repeat(Nil, 25)
    |> list.map(fn(_) { timed(count, work) / count })
    |> list.sort(int.compare)
  let assert [median, ..] = list.drop(samples, 12)
  io.println(name <> ": " <> int.to_string(median) <> " ns")
}

fn compare(name: String, codec: Codec(a), item: a) -> Nil {
  let assert Ok(text) = codec.encode_json(codec, item)
  let assert True = codec.decode_json(codec, text) == Ok(item)
  observe(name <> ", encode", fn() { codec.encode_json(codec, item) })
  observe(name <> ", decode", fn() { codec.decode_json(codec, text) })
  observe(name <> ", parse only", fn() {
    value.parse_native(text, value.default_limits())
  })
}

pub fn main() -> Nil {
  let line =
    Line("SKU-123", 4, 12.5, Some("at the door"), True, Place("Lisbon", "1000"))
  let wide = Wide(1, 2, 3, 4, 5, 6, Some("x"), None, Some("y"), None)
  compare("1 field", id_codec(), "ord_1")
  compare("6 fields, one a record", line_codec(), line)
  compare("10 fields", wide_codec(), wide)
  compare("6 records inside each other", deep_codec(6), 7)
  compare(
    "list of 100 records",
    codec.list(line_codec()),
    list.repeat(line, 100),
  )
}
