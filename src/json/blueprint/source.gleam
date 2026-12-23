//// JSON text handed on exactly as it was written.
////
//// `value.parse` keeps the meaning of a document: `20.0` and `2e1` become the
//// same number. Use this module when a part of a document must reach someone
//// else unchanged, such as the arguments a model wrote for a tool call.
////
//// `parse` checks the whole document as `value.parse` does. `field` and
//// `items` then cut parts out of the checked text, and `text` returns a part
//// with its number forms, escapes, inner spaces and key order kept. The text
//// is valid JSON, so `codec.decode_json` and `value.parse` read it.
////
//// ```gleam
//// import gleam/result
//// import json/blueprint/source
//// import json/blueprint/value
////
//// pub fn arguments(event: String) -> Result(String, Nil) {
////   use event <- result.try(
////     source.parse(event, value.default_limits())
////     |> result.replace_error(Nil),
////   )
////   use call <- result.try(source.field(event, "functionCall"))
////   use arguments <- result.map(source.field(call, "args"))
////   source.text(arguments)
//// }
//// ```
////
//// Each `field` and `items` call reads its part once from start to end. Keep
//// the result of `field` when several parts of it are needed.

import gleam/bit_array
import gleam/list
import gleam/result
import json/blueprint/value

/// One JSON value of a document that passed `parse`, as it was written.
/// Holding it may keep the whole document in memory; `text` returns a copy.
pub opaque type Source {
  /// The bytes of the value, without surrounding whitespace.
  Source(bytes: BitArray)
}

/// Check a document within `limits`. It fails exactly when `value.parse`
/// does, with the same error, so a repeated object key is refused at any depth.
pub fn parse(
  text: String,
  limits: value.Limits,
) -> Result(Source, value.ParseError) {
  use _ <- result.map(value.parse(text, limits))
  Source(trim(<<text:utf8>>))
}

/// The text of the value as it was written, without the whitespace around it.
pub fn text(source: Source) -> String {
  copy(utf8(source.bytes))
}

/// The value of the object's field `name`. Fails when the value is not an
/// object or has no such field. A key written with escapes is found by the
/// name it stands for.
pub fn field(source: Source, name: String) -> Result(Source, Nil) {
  case source.bytes {
    <<"{":utf8, rest:bits>> ->
      find(parts(source.bytes, rest, 1, 1, 0, []), name)
    _ -> Error(Nil)
  }
}

/// The items of the array in order, or none when the value is not an array.
pub fn items(source: Source) -> List(Source) {
  case source.bytes {
    <<"[":utf8, rest:bits>> -> parts(source.bytes, rest, 1, 1, 0, [])
    _ -> []
  }
}

/// Find a name in the parts of an object: a key, its value, the next key.
fn find(parts: List(Source), name: String) -> Result(Source, Nil) {
  case parts {
    [key, item, ..rest] ->
      case value.parse(utf8(key.bytes), value.unlimited()) {
        Ok(value.String(found)) if found == name -> Ok(item)
        _ -> find(rest, name)
      }
    _ -> Error(Nil)
  }
}

/// Cut an array or object at the commas and colons that are its own. The
/// document is known to be valid, so only strings and nesting need care.
///
/// `rest` is `whole` from byte `at` on, and the current part began at `start`.
fn parts(
  whole: BitArray,
  rest: BitArray,
  at: Int,
  start: Int,
  depth: Int,
  done: List(Source),
) -> List(Source) {
  case rest {
    <<"\"":utf8, rest:bits>> -> {
      let end = string_end(rest, at + 1)
      parts(whole, from(whole, end), end, start, depth, done)
    }
    <<"[":utf8, rest:bits>> | <<"{":utf8, rest:bits>> ->
      parts(whole, rest, at + 1, start, depth + 1, done)
    <<"]":utf8, _:bits>> | <<"}":utf8, _:bits>> if depth == 0 ->
      list.reverse(cut(whole, start, at, done))
    <<"]":utf8, rest:bits>> | <<"}":utf8, rest:bits>> ->
      parts(whole, rest, at + 1, start, depth - 1, done)
    <<",":utf8, rest:bits>> | <<":":utf8, rest:bits>> if depth == 0 ->
      parts(whole, rest, at + 1, at + 1, 0, cut(whole, start, at, done))
    <<_, rest:bits>> -> parts(whole, rest, at + 1, start, depth, done)
    _ -> list.reverse(done)
  }
}

/// Add the part from `start` to `end`, unless it is only whitespace, as the
/// inside of `[ ]` is.
fn cut(
  whole: BitArray,
  start: Int,
  end: Int,
  done: List(Source),
) -> List(Source) {
  let assert Ok(part) = bit_array.slice(whole, start, end - start)
  case trim(part) {
    <<>> -> done
    part -> [Source(part), ..done]
  }
}

fn trim(bytes: BitArray) -> BitArray {
  case bytes {
    <<" ":utf8, rest:bits>>
    | <<"\n":utf8, rest:bits>>
    | <<"\r":utf8, rest:bits>>
    | <<"\t":utf8, rest:bits>> -> trim(rest)
    _ -> trim_end(bytes, bit_array.byte_size(bytes))
  }
}

fn trim_end(bytes: BitArray, size: Int) -> BitArray {
  case bit_array.slice(bytes, size - 1, 1) {
    Ok(<<" ":utf8>>)
    | Ok(<<"\n":utf8>>)
    | Ok(<<"\r":utf8>>)
    | Ok(<<"\t":utf8>>) -> trim_end(bytes, size - 1)
    _ -> bit_array.slice(bytes, 0, size) |> result.unwrap(bytes)
  }
}

fn from(whole: BitArray, at: Int) -> BitArray {
  let assert Ok(rest) =
    bit_array.slice(whole, at, bit_array.byte_size(whole) - at)
  rest
}

/// The position after the string that opened before `at`.
fn string_end(rest: BitArray, at: Int) -> Int {
  case rest {
    <<"\\":utf8, _, rest:bits>> -> string_end(rest, at + 2)
    <<"\"":utf8, _:bits>> -> at + 1
    <<_, rest:bits>> -> string_end(rest, at + 1)
    _ -> at
  }
}

/// Parts are cut at ASCII bytes of valid UTF-8, so they are valid UTF-8.
fn utf8(bytes: BitArray) -> String {
  let assert Ok(text) = bit_array.to_string(bytes)
  text
}

/// A part of an Erlang binary keeps the whole binary alive; a copy does not.
@external(erlang, "binary", "copy")
fn copy(text: String) -> String {
  text
}
