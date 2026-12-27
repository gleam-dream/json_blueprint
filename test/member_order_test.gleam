//// Reading a record from a `Value` does not depend on the order of the
//// members, and its work grows with the number of fields, not their square.

import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import json/blueprint/codec.{type Codec, DecodeError, Field}
import json/blueprint/value.{type Value}

/// Function calls are a BEAM measure; JavaScript reports -1 and skips the
/// check.
@external(erlang, "copy_cost_ffi", "reductions")
@external(javascript, "./copy_cost_ffi.mjs", "reductions")
fn reductions(run: fn() -> a) -> Int

/// Below and above the number of fields from which an index is used.
const widths = [1, 5, 32, 33, 100]

fn name(position: Int) -> String {
  "f" <> int.to_string(position)
}

/// A record of `width` integers, `f1` to `f<width>`. Every third is optional.
fn wide_codec(width: Int) -> Codec(Dict(String, Int)) {
  use <- codec.record
  fields(1, width, [])
}

fn fields(
  position: Int,
  width: Int,
  readers: List(fn(codec.Row(Dict(String, Int))) -> List(#(String, Int))),
) -> codec.Record(Dict(String, Int)) {
  let name = name(position)
  case position > width, position % 3 == 0 {
    True, _ ->
      codec.build(fn(row) {
        list.flat_map(readers, fn(read) { read(row) }) |> dict.from_list
      })
    False, True -> {
      use read <- codec.optional_field(name, codec.int(), get: fn(record) {
        dict.get(record, name) |> option.from_result
      })
      let entry = fn(row) {
        case read(row) {
          Some(item) -> [#(name, item)]
          None -> []
        }
      }
      fields(position + 1, width, [entry, ..readers])
    }
    False, False -> {
      use read <- codec.field(name, codec.int(), get: fn(record) {
        let assert Ok(item) = dict.get(record, name)
        item
      })
      fields(position + 1, width, [fn(row) { [#(name, read(row))] }, ..readers])
    }
  }
}

fn wide_record(width: Int) -> Dict(String, Int) {
  list.repeat(Nil, width)
  |> list.index_map(fn(_, index) { #(name(index + 1), index) })
  |> dict.from_list
}

fn members(width: Int) -> List(#(String, Value)) {
  let assert Ok(value.Object(members)) =
    codec.encode(wide_codec(width), wide_record(width))
  members
}

/// Every second member first, then the others.
fn mixed(members: List(a)) -> List(a) {
  let #(even, odd) =
    list.index_map(members, fn(member, index) { #(index % 2 == 0, member) })
    |> list.partition(fn(entry) { entry.0 })
  list.append(odd, even) |> list.map(fn(entry) { entry.1 })
}

pub fn members_are_read_in_any_order_test() -> Nil {
  use width <- list.each(widths)
  let read = fn(members) {
    codec.decode(wide_codec(width), value.Object(members))
  }
  let members = members(width)
  assert read(members) == Ok(wide_record(width))
  assert read(list.reverse(members)) == Ok(wide_record(width))
  assert read(mixed(members)) == Ok(wide_record(width))
}

pub fn an_optional_member_can_be_absent_test() -> Nil {
  use width <- list.each([5, 32, 33, 100])
  let present = list.filter(members(width), fn(member) { member.0 != "f3" })
  let expected = Ok(dict.delete(wide_record(width), "f3"))
  assert codec.decode(wide_codec(width), value.Object(present)) == expected
  assert codec.decode(wide_codec(width), value.Object(mixed(present)))
    == expected
}

pub fn a_wrong_member_is_reported_at_its_name_test() -> Nil {
  use width <- list.each([5, 32, 33, 100])
  let read = fn(members) {
    codec.decode(wide_codec(width), value.Object(members))
  }
  let members = members(width)
  assert read(list.filter(members, fn(member) { member.0 != "f4" }))
    == Error(DecodeError([Field("f4")], codec.MissingField))
  assert read(list.append(members, [#("extra", value.Null)]))
    == Error(DecodeError([Field("extra")], codec.UnknownField))
  assert read([#("extra", value.Null), ..members])
    == Error(DecodeError([Field("extra")], codec.UnknownField))
  assert read(list.key_set(members, "f4", value.Null))
    == Error(DecodeError([Field("f4")], codec.ExpectedInt))
  let assert Ok(first) = list.first(members)
  assert read([first, ..members])
    == Error(DecodeError([Field(first.0)], codec.DuplicateField))
  assert read(list.append(members, [first]))
    == Error(DecodeError([Field(first.0)], codec.DuplicateField))
}

/// Four times the fields take at most six times the work, in any order.
pub fn the_work_grows_with_the_number_of_fields_test() -> Nil {
  use order <- list.each([fn(members) { members }, list.reverse, mixed])
  let work = fn(width) {
    let codec = wide_codec(width)
    let object = value.Object(order(members(width)))
    assert codec.decode(codec, object) == Ok(wide_record(width))
    reductions(fn() { codec.decode(codec, object) })
  }
  let small = work(100)
  assert small == -1 || work(400) <= small * 6
}
