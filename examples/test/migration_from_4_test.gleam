//// The new forms that the migration guide shows for records written for 4.x,
//// under "Records open with `record` and end with `build`".

import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/result
import gleam/string
import json/blueprint/codec.{type Codec}

pub type Line {
  Line(sku: String, count: Int)
}

pub type Order {
  Order(id: String, note: Option(String), lines: List(Line))
}

pub fn order_codec() -> Codec(Order) {
  let line = {
    use <- codec.record
    use sku <- codec.field("sku", codec.string(), get: fn(l: Line) { l.sku })
    use count <- codec.field("count", codec.int(), get: fn(l: Line) { l.count })
    codec.build(fn(row) { Line(sku: sku(row), count: count(row)) })
  }
  use <- codec.record
  use id <- codec.field("id", codec.string(), get: fn(o) { o.id })
  use note <- codec.optional_field("note", codec.string(), get: fn(o) { o.note })
  use lines <- codec.field("lines", codec.list(line), get: fn(o) { o.lines })
  codec.build(fn(row) { Order(id: id(row), note: note(row), lines: lines(row)) })
}

pub type Label {
  Label(name: String, shown: String, size: Int)
}

pub fn label_codec() -> Codec(Label) {
  use <- codec.record
  use name <- codec.field("name", codec.string(), get: fn(l) { l.name })
  use size <- codec.field("size", codec.int(), get: fn(l) { l.size })
  codec.build(fn(row) {
    let name = name(row)
    Label(name:, shown: string.uppercase(name), size: size(row))
  })
}

fn text(
  name: String,
  get get: fn(r) -> String,
  then next: fn(fn(codec.Row(r)) -> String) -> codec.Record(r),
) -> codec.Record(r) {
  use found <- codec.field(name, codec.string(), get:)
  next(fn(row) { string.trim(found(row)) })
}

pub type Basket {
  Basket(items: List(Int), total: Int)
}

pub fn basket_codec() -> Codec(Basket) {
  use <- codec.record
  use items <- codec.field("items", codec.list(codec.int()), get: fn(b) {
    b.items
  })
  use total <- codec.field("total", codec.int(), get: fn(b) { b.total })
  codec.build(fn(row) { Basket(items: items(row), total: total(row)) })
  |> codec.verify(at: "total", check: total_matches)
}

fn total_matches(basket: Basket) -> Result(Nil, String) {
  case int.sum(basket.items) == basket.total {
    True -> Ok(Nil)
    False -> Error("not the sum of the items")
  }
}

pub type Money {
  Money(currency: String, cents: Int)
}

fn money(currency: String, cents: Int) -> Result(Money, String) {
  case currency, cents % 100 {
    "JPY", rest if rest != 0 -> Error("JPY has no cents")
    _, _ -> Ok(Money(currency:, cents:))
  }
}

pub fn money_codec() -> Codec(Money) {
  codec.record(fn() {
    use currency <- codec.field("currency", codec.string(), get: fn(pair) {
      let #(currency, _) = pair
      currency
    })
    use cents <- codec.field("cents", codec.int(), get: fn(pair) {
      let #(_, cents) = pair
      cents
    })
    codec.build(fn(row) { #(currency(row), cents(row)) })
    |> codec.verify(at: "cents", check: fn(pair) {
      money(pair.0, pair.1) |> result.replace(Nil)
    })
  })
  |> codec.try_map(
    decode: fn(pair) { money(pair.0, pair.1) },
    encode: fn(money: Money) { Ok(#(money.currency, money.cents)) },
    placeholder: Money("EUR", 0),
  )
}

pub type Payment {
  Card(number: String)
  Cash(amount: Int)
}

pub fn payment_codec() -> Codec(Payment) {
  codec.formats({
    use card <- codec.format(card_codec(), Card)
    use cash <- codec.format(cash_codec(), Cash)
    codec.format_of(fn(payment) {
      case payment {
        Card(number:) -> card(number)
        Cash(amount:) -> cash(amount)
      }
    })
  })
}

fn card_codec() -> Codec(String) {
  use <- codec.record
  use _ <- codec.field("kind", only("card"), get: fn(_) { Nil })
  use number <- codec.field("number", codec.string(), get: fn(n) { n })
  codec.build(fn(row) { number(row) })
}

fn cash_codec() -> Codec(Int) {
  use <- codec.record
  use _ <- codec.field("kind", only("cash"), get: fn(_) { Nil })
  use amount <- codec.field("amount", codec.int(), get: fn(n) { n })
  codec.build(fn(row) { amount(row) })
}

fn only(kind: String) -> Codec(Nil) {
  codec.string_enum([#(kind, Nil)])
}

fn answers_codec(names: List(String)) -> Codec(List(Int)) {
  codec.record(fn() { answers(names, 0, []) })
  |> codec.try_map(
    decode: Ok,
    encode: fn(values) {
      case list.length(values) == list.length(names) {
        True -> Ok(values)
        False -> Error("needs one answer for each name")
      }
    },
    placeholder: list.map(names, fn(_) { 0 }),
  )
}

fn answers(
  names: List(String),
  index: Int,
  readers: List(fn(codec.Row(List(Int))) -> Int),
) -> codec.Record(List(Int)) {
  case names {
    [] ->
      codec.build(fn(row) {
        list.reverse(readers) |> list.map(fn(read) { read(row) })
      })
    [name, ..rest] -> {
      use answer <- codec.field(name, codec.int(), get: at(_, index))
      answers(rest, index + 1, [answer, ..readers])
    }
  }
}

fn at(values: List(Int), index: Int) -> Int {
  case list.drop(values, index) {
    [value, ..] -> value
    [] -> 0
  }
}

/// Encodes to the text and decodes it back.
fn holds(codec: Codec(a), item: a, text: String) -> Nil {
  assert codec.encode_json(codec, item) == Ok(text)
  assert codec.decode_json(codec, text) == Ok(item)
}

pub fn records_inside_records_test() {
  holds(
    order_codec(),
    Order(id: "a", note: Some("b"), lines: [Line(sku: "c", count: 2)]),
    "{\"id\":\"a\",\"note\":\"b\",\"lines\":[{\"sku\":\"c\",\"count\":2}]}",
  )
}

pub fn a_value_made_between_two_fields_test() {
  holds(
    label_codec(),
    Label(name: "a", shown: "A", size: 1),
    "{\"name\":\"a\",\"size\":1}",
  )
}

pub fn a_function_that_adds_a_field_test() {
  let name = {
    use <- codec.record
    use name <- text("name", get: fn(n) { n })
    codec.build(fn(row) { name(row) })
  }
  assert codec.decode_json(name, "{\"name\":\" a \"}") == Ok("a")
}

pub fn a_record_without_fields_test() {
  holds(codec.record(fn() { codec.build(fn(_) { Nil }) }), Nil, "{}")
}

pub fn a_check_of_one_field_against_another_test() {
  holds(basket_codec(), Basket([1, 2], 3), "{\"items\":[1,2],\"total\":3}")
  assert codec.decode_json(basket_codec(), "{\"items\":[1,2],\"total\":4}")
    == Error(codec.DecodeError(
      [codec.Field("total")],
      codec.Custom("not the sum of the items"),
    ))
}

pub fn a_value_that_two_fields_make_or_refuse_test() {
  holds(money_codec(), Money("EUR", 5), "{\"currency\":\"EUR\",\"cents\":5}")
  assert codec.decode_json(money_codec(), "{\"currency\":\"JPY\",\"cents\":5}")
    == Error(codec.DecodeError(
      [codec.Field("cents")],
      codec.Custom("JPY has no cents"),
    ))
}

/// The two texts are what 4.0.0 writes for a record that chose its fields by
/// `kind`.
pub fn a_shape_chosen_by_a_field_keeps_its_json_test() {
  holds(payment_codec(), Card("4"), "{\"kind\":\"card\",\"number\":\"4\"}")
  holds(payment_codec(), Cash(5), "{\"kind\":\"cash\",\"amount\":5}")
  let assert Error(codec.DecodeError([], codec.NoMatchingFormat([_, _]))) =
    codec.decode_json(payment_codec(), "{\"kind\":\"card\",\"amount\":5}")
  let assert Ok(schema) = codec.schema_json(payment_codec())
  assert string.contains(schema, "\"anyOf\"")
}

pub fn fields_made_from_a_list_test() {
  holds(answers_codec(["a", "b"]), [1, 2], "{\"a\":1,\"b\":2}")
}

pub fn a_list_that_does_not_fit_the_names_is_refused_test() {
  let refused =
    Error(codec.EncodeError([], codec.Custom("needs one answer for each name")))
  assert codec.encode_json(answers_codec(["a", "b"]), [1]) == refused
  assert codec.encode_json(answers_codec(["a", "b"]), [1, 2, 3]) == refused
}
