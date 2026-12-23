//// Moving from the removed 1.x `Decoder` API to codecs: the same record, the
//// wire differences that need review against stored data, and a type
//// that contains itself. The 1.x wire forms appear as literal
//// text because the 1.x module no longer exists.

import gleam/list
import gleam/option.{type Option, None}
import gleam/result
import gleeunit/should
import json/blueprint/codec.{type Codec}
import json/blueprint/value.{type Value}

pub type Person {
  Person(name: String, age: Int)
}

// 1.x: `blueprint.decode2(Person, blueprint.field("name", blueprint.string()),
// blueprint.field("age", blueprint.int()))`.
pub fn person_codec() -> Codec(Person) {
  use <- codec.record
  use name <- codec.field("name", codec.string(), get: fn(p) { p.name })
  use age <- codec.field("age", codec.int(), get: fn(p) { p.age })
  codec.build(fn(row) { Person(name: name(row), age: age(row)) })
}

pub fn one_way_decoder_to_schema_bearing_codec_test() {
  let text = "{\"name\":\"Alice\",\"age\":30}"
  codec.decode_json(person_codec(), text)
  |> should.equal(Ok(Person("Alice", 30)))
  codec.encode_json(person_codec(), Person("Alice", 30))
  |> should.equal(Ok(text))
  codec.schema_json(person_codec()) |> should.be_ok
}

pub fn codec_objects_are_closed_test() {
  // 1.x object decoders accepted unrelated fields.
  let extra = "{\"name\":\"Alice\",\"age\":30,\"extra\":true}"
  codec.decode_json(person_codec(), extra) |> should.be_error
}

pub type Contact {
  Contact(email: Option(String))
}

pub fn optional_fields_distinguish_null_test() {
  // 1.x `optional_field` decoded both `{}` and `{"email":null}` to `None`.
  let contact = {
    use <- codec.record
    use email <- codec.optional_field("email", codec.string(), get: fn(c) {
      c.email
    })
    codec.build(fn(row) { Contact(email: email(row)) })
  }
  codec.decode_json(contact, "{}") |> should.equal(Ok(Contact(None)))
  codec.decode_json(contact, "{\"email\":null}") |> should.be_error
}

pub type Shape {
  Circle(radius: Int)
  Point
}

pub fn union_envelopes_differ_test() {
  // What 1.x `union_type_encoder` wrote for `Circle(2)`.
  let legacy_text = "{\"type\":\"circle\",\"data\":{\"radius\":2}}"
  let shape =
    codec.union({
      use circle <- codec.variant("circle", codec.int(), Circle)
      use point <- codec.unit_variant("point", Point)
      codec.match(fn(shape) {
        case shape {
          Circle(radius) -> circle(radius)
          Point -> point
        }
      })
    })
  codec.encode_json(shape, Circle(2))
  |> should.equal(Ok("{\"tag\":\"circle\",\"value\":2}"))
  codec.decode_json(shape, legacy_text) |> should.be_error
}

pub type Level {
  High
  Low
}

pub fn enums_encode_a_bare_label_test() {
  // 1.x `enum_type_encoder` wrote `{"enum":"high"}`.
  codec.encode_json(codec.string_enum([#("high", High), #("low", Low)]), High)
  |> should.equal(Ok("\"high\""))
}

// --- recursive data ------------------------------------------------------------

/// 1.x expressed this type with `self_decoder`. `codec.recursive` opens the
/// inner codec only when a child reaches it. Such a codec has no schema.
pub type Category {
  Category(name: String, children: List(Category))
}

pub fn category_codec() -> Codec(Category) {
  use <- codec.record
  use name <- codec.field("name", codec.string(), get: fn(c: Category) {
    c.name
  })
  use children <- codec.field(
    "children",
    codec.list(codec.recursive(category_codec)),
    get: fn(c: Category) { c.children },
  )
  codec.build(fn(row) { Category(name: name(row), children: children(row)) })
}

pub fn recursive_data_goes_both_ways_test() {
  let text =
    "{\"name\":\"root\",\"children\":[{\"name\":\"leaf\",\"children\":[]}]}"
  let root = Category("root", [Category("leaf", [])])
  codec.decode_json(category_codec(), text) |> should.equal(Ok(root))
  codec.encode_json(category_codec(), root) |> should.equal(Ok(text))
  codec.schema(category_codec()) |> should.equal(Error(codec.UnknownSchema))
}

pub fn recursive_data_nested_beyond_the_default_depth_is_refused_test() {
  // Each level is an object and an array: 65 levels nest 130 deep.
  let deep =
    list.repeat(Nil, 65)
    |> list.fold("{\"name\":\"leaf\",\"children\":[]}", fn(inner, _) {
      "{\"name\":\"node\",\"children\":[" <> inner <> "]}"
    })
  let assert Error(error) = codec.decode_json(category_codec(), deep)
  codec.is_limit_exceeded(error) |> should.be_true
}
