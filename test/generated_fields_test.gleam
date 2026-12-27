//// Generated codecs read objects of any width through the shared helpers, from
//// a `Value` and from text: in any order of the members, with the same errors,
//// and with work that grows with the number of fields, not their square.

import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/result
import json/blueprint/codec.{type Codec, DecodeError, Field}
import json/blueprint/internal/generated
import json/blueprint/internal/schema_tree
import json/blueprint/value.{type Value}

/// Function calls are a BEAM measure; JavaScript reports -1 and skips the
/// check.
@external(erlang, "copy_cost_ffi", "reductions")
@external(javascript, "./copy_cost_ffi.mjs", "reductions")
fn reductions(run: fn() -> a) -> Int

/// Below and above the number of fields from which an index is used.
const widths = [4, 32, 33, 100]

fn names(width: Int) -> List(String) {
  list.repeat(Nil, width)
  |> list.index_map(fn(_, index) { "f" <> int.to_string(index + 1) })
}

/// What the generator writes for an object of optional `first` and required
/// others, without the nested pairs.
fn wide_codec(width: Int) -> Codec(#(Option(Int), List(Int))) {
  let names = names(width)
  let assert [first, ..others] = names
  codec.generated(
    encode: fn(_) { panic as "only read" },
    decode: generated.decode_object(
      names,
      fn(fields) {
        use head <- result.try(generated.decode_optional(
          first,
          fields,
          generated.decode_int,
        ))
        use tail <- result.map(
          list.try_map(others, fn(name) {
            generated.decode_required(name, fields, generated.decode_int)
          }),
        )
        #(head, tail)
      },
      _,
    ),
    strict_decode: generated.decode_strict_object(
      names,
      fn(fields) {
        use head <- result.try(generated.decode_strict_optional(
          first,
          fields,
          generated.decode_strict_int,
        ))
        use tail <- result.map(
          list.try_map(others, fn(name) {
            generated.decode_strict_required(
              name,
              fields,
              generated.decode_strict_int,
            )
          }),
        )
        #(head, tail)
      },
      _,
    ),
    text_encode: fn(_) { panic as "only read" },
    schema: generated.schema(schema_tree.StringSchema),
  )
}

fn members(width: Int) -> List(#(String, Value)) {
  let assert Ok(one) = codec.encode(codec.int(), 1)
  list.map(names(width), fn(name) { #(name, one) })
}

/// The result from the value, which the result from its text must equal.
fn read(width: Int, members: List(#(String, Value))) {
  let from_value = codec.decode(wide_codec(width), value.Object(members))
  assert codec.decode_json(
      wide_codec(width),
      value.to_string(value.Object(members)),
    )
    == from_value
  from_value
}

pub fn members_are_read_in_any_order_test() -> Nil {
  use width <- list.each(widths)
  let expected = Ok(#(option.Some(1), list.repeat(1, width - 1)))
  assert read(width, members(width)) == expected
  assert read(width, list.reverse(members(width))) == expected
}

pub fn an_optional_member_can_be_absent_test() -> Nil {
  use width <- list.each(widths)
  assert read(width, list.drop(members(width), 1))
    == Ok(#(option.None, list.repeat(1, width - 1)))
}

pub fn a_wrong_member_is_reported_at_its_name_test() -> Nil {
  use width <- list.each(widths)
  let members = members(width)
  let refused = fn(name, reason) { Error(DecodeError([Field(name)], reason)) }
  assert read(width, list.filter(members, fn(member) { member.0 != "f3" }))
    == refused("f3", codec.MissingField)
  assert read(width, list.key_set(members, "f3", value.Null))
    == refused("f3", codec.ExpectedInt)
  assert read(width, [#("extra", value.Null), ..members])
    == refused("extra", codec.UnknownField)
  // An unknown member in the place of an absent one keeps the count equal.
  assert read(width, [#("extra", value.Null), ..list.drop(members, 1)])
    == refused("extra", codec.UnknownField)
}

/// Only a value made by hand repeats a name: the strict parser refuses it. The
/// first of the two members is the one that is read, for every width.
pub fn the_first_of_two_members_with_one_name_is_read_test() -> Nil {
  use width <- list.each(widths)
  let members = members(width)
  let read = fn(members) {
    codec.decode(wide_codec(width), value.Object(members))
  }
  assert read(list.append(members, [#("f3", value.Null)]))
    == Error(DecodeError([Field("f3")], codec.DuplicateField))
  assert read([#("f3", value.Null), ..members])
    == Error(DecodeError([Field("f3")], codec.ExpectedInt))
}

/// Four times the fields take at most six times the work.
pub fn the_work_grows_with_the_number_of_fields_test() -> Nil {
  let grows_with_the_fields = fn(work) {
    let small = work(100)
    small == -1 || work(400) <= small * 6
  }
  assert grows_with_the_fields(fn(width) {
    let codec = wide_codec(width)
    let object = value.Object(list.reverse(members(width)))
    assert result.is_ok(codec.decode(codec, object))
    reductions(fn() { codec.decode(codec, object) })
  })
  assert grows_with_the_fields(fn(width) {
    let codec = wide_codec(width)
    let text = value.to_string(value.Object(members(width)))
    assert result.is_ok(codec.decode_json(codec, text))
    reductions(fn() { codec.decode_json(codec, text) })
  })
}
