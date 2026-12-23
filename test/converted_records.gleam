//// Record codecs as `scripts/convert_records.py` leaves them. The script
//// makes this module from `convert_records/before.gleam.txt`.

import gleam/int
import gleam/option.{type Option}
import json/blueprint/codec.{type Codec}

pub type Line {
  Line(sku: String, quantity: Int)
}

pub type Order {
  Order(id: String, note: Option(String), lines: List(Line), kind: Kind)
}

pub type Kind {
  Kind(name: String)
}

pub fn line_codec() -> Codec(Line) {
  use <- codec.record
  use sku <- codec.field("sku", codec.string(), get: fn(l: Line) { l.sku })
  use quantity <- codec.field("quantity", codec.int(), get: fn(l: Line) {
    l.quantity
  })
  codec.build(fn(row) { Line(sku: sku(row), quantity: quantity(row)) })
}

/// A record inside a record, a name inside a string, and a label that is not
/// the shorthand.
pub fn order_codec() -> Codec(Order) {
  let kinds = {
    use <- codec.record
    use name <- codec.field("name", codec.string(), get: fn(k: Kind) { k.name })
    codec.build(fn(row) { Kind(name(row)) })
  }
  use <- codec.record
  use id <- codec.field("id", codec.string(), get: fn(o: Order) { o.id })
  // The note is new.
  use note <- codec.optional_field("note", codec.string(), get: fn(o: Order) {
    o.note
  })
  use lines <- codec.field("lines", codec.list(line_codec()), get: fn(o: Order) {
    o.lines
  })
  use kind <- codec.field("kind", kinds, get: fn(o: Order) { o.kind })
  codec.build(fn(row) {
    Order(
      id: "id " <> id(row),
      note: note(row),
      lines: lines(row),
      kind: kind(row),
    )
  })
}

/// The same text twice in one module.
pub fn names() -> #(Codec(String), Codec(String)) {
  let first = {
    use <- codec.record
    use name <- codec.field("name", codec.string(), get: fn(n) { n })
    codec.build(fn(row) { name(row) })
  }
  let second = {
    use <- codec.record
    use name <- codec.field("name", codec.string(), get: fn(n) { n })
    codec.build(fn(row) { name(row) })
  }
  #(first, second)
}

/// A function that adds a field to a record, and its use.
fn text(
  name: String,
  get get: fn(r) -> String,
  then next: fn(fn(codec.Row(r)) -> String) -> codec.Record(r),
) -> codec.Record(r) {
  use found <- codec.field(name, codec.string(), get:)
  next(fn(row) { found(row) })
}

pub fn text_codec() -> Codec(Kind) {
  use <- codec.record
  use name <- text("name", get: fn(k: Kind) { k.name })
  codec.build(fn(row) { Kind(name: name(row)) })
}

/// A value made between two fields, and a shape chosen by a parameter.
pub fn chosen_codec(short: Bool) -> Codec(Line) {
  use <- codec.record
  use sku <- codec.field("sku", codec.string(), get: fn(l: Line) { l.sku })
  let marked = fn(row) { "sku " <> sku(row) }
  case short {
    True -> codec.build(fn(row) { Line(marked(row), 0) })
    False -> {
      use quantity <- codec.field("quantity", codec.int(), get: fn(l: Line) {
        l.quantity
      })
      codec.build(fn(row) { Line(marked(row), quantity(row)) })
    }
  }
}

/// An end that binds names of its own.
pub fn shown_codec() -> Codec(Kind) {
  use <- codec.record
  use name <- codec.field("name", codec.int(), get: fn(k: Kind) {
    case int.parse(k.name) {
      Ok(n) -> n
      Error(Nil) -> 0
    }
  })
  codec.build(fn(row) {
    let name = name(row)
    case name {
      0 -> Kind("none")
      name -> Kind(int.to_string(name))
    }
  })
}

pub fn empty_codec() -> Codec(Nil) {
  codec.record(fn() { codec.build(fn(_) { Nil }) })
}

/// Already in the new form.
pub fn new_codec() -> Codec(Kind) {
  use <- codec.record
  use name <- codec.field("name", codec.string(), get: fn(k: Kind) { k.name })
  codec.build(fn(row) { Kind(name(row)) })
}

/// One record converted by hand, with a statement between its fields, beside
/// one that is not.
pub fn mixed() -> #(Codec(Kind), Codec(Kind)) {
  let new = {
    use <- codec.record
    use name <- codec.field("name", codec.string(), get: fn(k: Kind) { k.name })
    assert 1 + 1 == 2
    codec.build(fn(row) { Kind(name(row)) })
  }
  let old = {
    use <- codec.record
    use name <- codec.field("name", codec.string(), get: fn(k: Kind) { k.name })
    codec.build(fn(row) { Kind(name(row)) })
  }
  #(new, old)
}
