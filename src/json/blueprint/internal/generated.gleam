//// Helpers called by modules that `json/blueprint/codegen` generates.
////
//// Generated modules live in application repositories, so the names and
//// signatures here stay stable within a major version of json_blueprint,
//// although the module is internal. Application code uses
//// `json/blueprint/codec` instead.
////
//// The `encode_*` and `decode_*` functions mirror the codec combinators over
//// `Value`; the `encode_native_*` functions encode to `gleam/json` values.
//// Text is decoded only by the shared strict parser, behind
//// `codec.decode_json`: the `decode_strict_*` helpers consume its retained
//// native evidence, preserving its limits, exact numbers and duplicate-key
//// rejection without a Value conversion.

import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import json/blueprint/codec.{type DecodeError, DecodeError, Field, Index}
import json/blueprint/internal/native
import json/blueprint/internal/schema_tree.{type Tree}
import json/blueprint/number.{type Number}
import json/blueprint/value.{type Value}

type Members =
  List(#(String, Value))

/// The schema that a generated module declares as a `const` tree.
pub fn schema(tree: Tree) -> codec.Schema {
  codec.from_tree(tree)
}

type NativeMembers =
  List(#(String, json.Json))

fn fail(reason: codec.Reason) -> Result(a, DecodeError) {
  Error(DecodeError([], reason))
}

fn at_decode(
  outcome: Result(a, DecodeError),
  segment,
) -> Result(a, DecodeError) {
  result.map_error(outcome, fn(error) {
    DecodeError([segment, ..error.path], error.reason)
  })
}

// --- errors for generated enum arms -------------------------------------------

pub fn unknown_enum_label() -> Result(a, DecodeError) {
  fail(codec.UnknownEnumLabel)
}

pub fn expected_string() -> Result(a, DecodeError) {
  fail(codec.ExpectedString)
}

/// A placeholder `Number` for generated codecs.
pub fn zero_number() -> Number {
  let assert Ok(zero) = number.from_int(0)
  zero
}

/// The placeholder of a refined definition: its `decode` applied to the
/// lower bound, which the definition check has already accepted.
pub fn refined_placeholder(decode: fn(a) -> Result(b, String), bound: a) -> b {
  case decode(bound) {
    Ok(item) -> item
    Error(message) ->
      panic as {
        "json_blueprint: a generated refinement refuses its own bound: "
        <> message
      }
  }
}

// --- Value ---------------------------------------------------------------------

pub fn encode_string(item: String) -> Value {
  value.String(item)
}

pub fn decode_string(raw: Value) -> Result(String, DecodeError) {
  case raw {
    value.String(item) -> Ok(item)
    _ -> fail(codec.ExpectedString)
  }
}

/// An `Int` encodes exactly, as `codec.int()` encodes it, and panics where
/// `codec.int()` would refuse to read it back.
pub fn encode_int(item: Int) -> Value {
  value.Number(codec.int_number(item))
}

/// A range's reader result, written as `codec.integer_between` writes it:
/// a value outside the range panics, because the codec refuses to read it.
pub fn encode_integer_between(minimum: Int, maximum: Int, item: Int) -> Value {
  case item >= minimum && item <= maximum {
    True -> value.Number(codec.range_int_number(item))
    False -> codec.integer_outside_panic(minimum, maximum, item)
  }
}

fn digit_count(item: Int) -> Int {
  string.length(int.to_string(int.absolute_value(item)))
}

/// The same 24-digit projection as `codec.int()`.
pub fn decode_int(raw: Value) -> Result(Int, DecodeError) {
  case raw {
    value.Number(item) ->
      number.to_int(item, 24)
      |> result.replace_error(DecodeError([], codec.ExpectedInt))
    _ -> fail(codec.ExpectedInt)
  }
}

pub fn encode_number(item: Number) -> Value {
  value.Number(item)
}

pub fn decode_number(raw: Value) -> Result(Number, DecodeError) {
  case raw {
    value.Number(item) -> Ok(item)
    _ -> fail(codec.ExpectedNumber)
  }
}

pub fn encode_bool(item: Bool) -> Value {
  value.Bool(item)
}

pub fn decode_bool(raw: Value) -> Result(Bool, DecodeError) {
  case raw {
    value.Bool(item) -> Ok(item)
    _ -> fail(codec.ExpectedBool)
  }
}

pub fn decode_integer_between(
  minimum: Int,
  maximum: Int,
  raw: Value,
) -> Result(Int, DecodeError) {
  case raw {
    value.Number(item) -> decode_bounded_integer(minimum, maximum, item)
    _ -> fail(codec.ExpectedInt)
  }
}

fn decode_bounded_integer(
  minimum: Int,
  maximum: Int,
  item: Number,
) -> Result(Int, DecodeError) {
  case
    number.is_integer(item),
    number.from_int(minimum),
    number.from_int(maximum)
  {
    False, _, _ -> fail(codec.ExpectedInt)
    True, Ok(lower), Ok(upper) ->
      case
        number.compare(item, lower) != order.Lt
        && number.compare(item, upper) != order.Gt
      {
        True ->
          number.to_int(
            item,
            int.max(digit_count(minimum), digit_count(maximum)),
          )
          |> result.replace_error(DecodeError([], codec.ExpectedInt))
        False -> fail(codec.IntegerOutsideRange(minimum, maximum))
      }
    True, _, _ -> fail(codec.IntegerOutsideRange(minimum, maximum))
  }
}

/// A refinement's decode step: the inner value, then the caller's checked
/// constructor, whose message becomes `Custom`.
pub fn decode_refined(
  decode_inner: fn(Value) -> Result(a, DecodeError),
  refine: fn(a) -> Result(b, String),
  raw: Value,
) -> Result(b, DecodeError) {
  use inner <- result.try(decode_inner(raw))
  refine(inner)
  |> result.map_error(fn(message) { DecodeError([], codec.Custom(message)) })
}

pub fn encode_pair(
  encode_left: fn(a) -> Value,
  encode_right: fn(b) -> Value,
  item: #(a, b),
) -> Value {
  value.Array([encode_left(item.0), encode_right(item.1)])
}

pub fn decode_pair(
  decode_left: fn(Value) -> Result(a, DecodeError),
  decode_right: fn(Value) -> Result(b, DecodeError),
  raw: Value,
) -> Result(#(a, b), DecodeError) {
  case raw {
    value.Array([left, right]) -> {
      use left <- result.try(decode_left(left) |> at_decode(Index(0)))
      use right <- result.map(decode_right(right) |> at_decode(Index(1)))
      #(left, right)
    }
    value.Array(items) -> fail(codec.WrongLength(2, list.length(items)))
    _ -> fail(codec.ExpectedArray)
  }
}

pub fn encode_list(encode_item: fn(a) -> Value, items: List(a)) -> Value {
  value.Array(list.map(items, encode_item))
}

pub fn decode_list(
  decode_item: fn(Value) -> Result(a, DecodeError),
  raw: Value,
) -> Result(List(a), DecodeError) {
  case raw {
    value.Array(items) ->
      list.index_map(items, fn(item, index) { #(index, item) })
      |> list.try_map(fn(pair) {
        decode_item(pair.1) |> at_decode(Index(pair.0))
      })
    _ -> fail(codec.ExpectedArray)
  }
}

/// The definition check refuses an inner definition whose JSON can be
/// `null`, so `Some` never writes `null` here.
pub fn encode_nullable(encode_inner: fn(a) -> Value, item: Option(a)) -> Value {
  case item {
    None -> value.Null
    Some(item) -> encode_inner(item)
  }
}

pub fn decode_nullable(
  decode_inner: fn(Value) -> Result(a, DecodeError),
  raw: Value,
) -> Result(Option(a), DecodeError) {
  case raw {
    value.Null -> Ok(None)
    _ -> decode_inner(raw) |> result.map(Some)
  }
}

pub fn encode_required(
  name: String,
  encode_item: fn(a) -> Value,
  item: a,
) -> Members {
  [#(name, encode_item(item))]
}

pub fn encode_optional(
  name: String,
  encode_item: fn(a) -> Value,
  item: Option(a),
) -> Members {
  case item {
    None -> []
    Some(item) -> encode_required(name, encode_item, item)
  }
}

pub fn decode_required(
  name: String,
  members: Members,
  decode_item: fn(Value) -> Result(a, DecodeError),
) -> Result(a, DecodeError) {
  case list.key_find(members, name) {
    Error(Nil) -> Error(DecodeError([Field(name)], codec.MissingField))
    Ok(raw) -> decode_item(raw) |> at_decode(Field(name))
  }
}

pub fn decode_optional(
  name: String,
  members: Members,
  decode_item: fn(Value) -> Result(a, DecodeError),
) -> Result(Option(a), DecodeError) {
  case list.key_find(members, name) {
    Error(Nil) -> Ok(None)
    Ok(raw) -> decode_item(raw) |> at_decode(Field(name)) |> result.map(Some)
  }
}

pub fn encode_fields_pair(
  encode_left: fn(a) -> Members,
  encode_right: fn(b) -> Members,
  item: #(a, b),
) -> Members {
  list.append(encode_left(item.0), encode_right(item.1))
}

pub fn decode_fields_pair(
  decode_left: fn(Members) -> Result(a, DecodeError),
  decode_right: fn(Members) -> Result(b, DecodeError),
  members: Members,
) -> Result(#(a, b), DecodeError) {
  use left <- result.try(decode_left(members))
  use right <- result.map(decode_right(members))
  #(left, right)
}

pub fn encode_object(encode_fields: fn(a) -> Members, item: a) -> Value {
  value.Object(encode_fields(item))
}

/// Decode fields before rejecting unknown or repeated keys, matching runtime
/// record error precedence.
pub fn decode_object(
  names: List(String),
  decode_fields: fn(Members) -> Result(a, DecodeError),
  raw: Value,
) -> Result(a, DecodeError) {
  case raw {
    value.Object(members) -> {
      use decoded <- result.try(decode_fields(members))
      check_members(list.map(members, fn(member) { member.0 }), names, [])
      |> result.replace(decoded)
    }
    _ -> fail(codec.ExpectedObject)
  }
}

fn check_members(
  keys: List(String),
  names: List(String),
  seen: List(String),
) -> Result(Nil, DecodeError) {
  case keys {
    [] -> Ok(Nil)
    [key, ..rest] ->
      case list.contains(seen, key), list.contains(names, key) {
        True, _ -> Error(DecodeError([Field(key)], codec.DuplicateField))
        _, False -> Error(DecodeError([Field(key)], codec.UnknownField))
        False, True -> check_members(rest, names, [key, ..seen])
      }
  }
}

pub fn encode_mapped(
  encode_inner: fn(a) -> Value,
  to_inner: fn(b) -> a,
  item: b,
) -> Value {
  encode_inner(to_inner(item))
}

pub fn decode_mapped(
  decode_inner: fn(Value) -> Result(a, DecodeError),
  from_inner: fn(a) -> b,
  raw: Value,
) -> Result(b, DecodeError) {
  decode_inner(raw) |> result.map(from_inner)
}

// --- gleam/json ----------------------------------------------------------------

/// An `Int` encodes as `codec.int()` encodes it, and panics where
/// `codec.int()` would refuse to read it back.
pub fn encode_native_int(item: Int) -> json.Json {
  let _ = codec.int_number(item)
  json.int(item)
}

/// As `encode_integer_between`, for the `gleam/json` encoder.
pub fn encode_native_integer_between(
  minimum: Int,
  maximum: Int,
  item: Int,
) -> json.Json {
  case item >= minimum && item <= maximum {
    True -> json.int(item)
    False -> codec.integer_outside_panic(minimum, maximum, item)
  }
}

pub fn encode_native_pair(
  encode_left: fn(a) -> json.Json,
  encode_right: fn(b) -> json.Json,
  item: #(a, b),
) -> json.Json {
  json.preprocessed_array([encode_left(item.0), encode_right(item.1)])
}

pub fn encode_native_list(
  encode_item: fn(a) -> json.Json,
  items: List(a),
) -> json.Json {
  json.preprocessed_array(list.map(items, encode_item))
}

pub fn encode_native_nullable(
  encode_inner: fn(a) -> json.Json,
  item: Option(a),
) -> json.Json {
  case item {
    None -> json.null()
    Some(item) -> encode_inner(item)
  }
}

pub fn encode_native_required(
  name: String,
  encode_item: fn(a) -> json.Json,
  item: a,
) -> NativeMembers {
  [#(name, encode_item(item))]
}

pub fn encode_native_optional(
  name: String,
  encode_item: fn(a) -> json.Json,
  item: Option(a),
) -> NativeMembers {
  case item {
    None -> []
    Some(item) -> encode_native_required(name, encode_item, item)
  }
}

pub fn encode_native_fields_pair(
  encode_left: fn(a) -> NativeMembers,
  encode_right: fn(b) -> NativeMembers,
  item: #(a, b),
) -> NativeMembers {
  list.append(encode_left(item.0), encode_right(item.1))
}

pub fn encode_native_object(
  encode_fields: fn(a) -> NativeMembers,
  item: a,
) -> json.Json {
  json.object(encode_fields(item))
}

// Strict decoder helpers consume evidence admitted by the shared parser.
// They never parse source or weaken duplicate-key and numeric guarantees.
fn strict_numeric_failure(
  error: native.NumericError,
  reason: codec.Reason,
) -> DecodeError {
  case error {
    native.ProjectionCapacity ->
      DecodeError(
        [],
        codec.InvalidJson(value.ParseError(
          value.Location(0, 0, 0),
          value.RuntimeCapacityExceeded,
        )),
      )
    _ -> DecodeError([], reason)
  }
}

pub fn decode_strict_string(raw: native.Raw) -> Result(String, DecodeError) {
  native.string(raw)
  |> result.replace_error(DecodeError([], codec.ExpectedString))
}

pub fn decode_strict_int(raw: native.Raw) -> Result(Int, DecodeError) {
  native.int(raw)
  |> result.map_error(fn(error) {
    strict_numeric_failure(error, codec.ExpectedInt)
  })
}

pub fn decode_strict_integer_between(
  minimum: Int,
  maximum: Int,
  raw: native.Raw,
) -> Result(Int, DecodeError) {
  // Most bounded values are representable native integers. Their exact
  // projection has already checked token integrality, so bounds need no
  // temporary Number values. Wider integers/fractions retain exact fallback.
  case native.int(raw) {
    Ok(item) ->
      case item >= minimum && item <= maximum {
        True -> Ok(item)
        False -> fail(codec.IntegerOutsideRange(minimum, maximum))
      }
    Error(_) -> {
      use item <- result.try(
        native.number(raw)
        |> result.map_error(fn(error) {
          strict_numeric_failure(error, codec.ExpectedInt)
        }),
      )
      decode_bounded_integer(minimum, maximum, item)
    }
  }
}

/// `decode_refined` over the strict parser's evidence.
pub fn decode_strict_refined(
  decode_inner: fn(native.Raw) -> Result(a, DecodeError),
  refine: fn(a) -> Result(b, String),
  raw: native.Raw,
) -> Result(b, DecodeError) {
  use inner <- result.try(decode_inner(raw))
  refine(inner)
  |> result.map_error(fn(message) { DecodeError([], codec.Custom(message)) })
}

pub fn decode_strict_bool(raw: native.Raw) -> Result(Bool, DecodeError) {
  native.bool(raw) |> result.replace_error(DecodeError([], codec.ExpectedBool))
}

pub fn decode_strict_pair(
  left: fn(native.Raw) -> Result(a, DecodeError),
  right: fn(native.Raw) -> Result(b, DecodeError),
  raw: native.Raw,
) -> Result(#(a, b), DecodeError) {
  case native.array_items(raw) {
    Error(_) -> fail(codec.ExpectedArray)
    Ok([a, b]) -> {
      use a <- result.try(left(a) |> at_decode(Index(0)))
      use b <- result.map(right(b) |> at_decode(Index(1)))
      #(a, b)
    }
    Ok(items) -> fail(codec.WrongLength(2, list.length(items)))
  }
}

pub fn decode_strict_list(
  decode_item: fn(native.Raw) -> Result(a, DecodeError),
  raw: native.Raw,
) -> Result(List(a), DecodeError) {
  native.array_decode(
    raw,
    fn(item, index) { decode_item(item) |> at_decode(Index(index)) },
    DecodeError([], codec.ExpectedArray),
  )
}

pub fn decode_strict_nullable(
  decode_inner: fn(native.Raw) -> Result(a, DecodeError),
  raw: native.Raw,
) -> Result(Option(a), DecodeError) {
  case native.is_null(raw) {
    True -> Ok(None)
    False -> decode_inner(raw) |> result.map(Some)
  }
}

pub fn decode_strict_required(
  name: String,
  members: native.Raw,
  decode_item: fn(native.Raw) -> Result(a, DecodeError),
) -> Result(a, DecodeError) {
  case native.field(members, name) {
    Error(_) -> Error(DecodeError([Field(name)], codec.MissingField))
    Ok(raw) -> decode_item(raw) |> at_decode(Field(name))
  }
}

pub fn decode_strict_optional(
  name: String,
  members: native.Raw,
  decode_item: fn(native.Raw) -> Result(a, DecodeError),
) -> Result(Option(a), DecodeError) {
  case native.field(members, name) {
    Error(_) -> Ok(None)
    Ok(raw) -> decode_item(raw) |> at_decode(Field(name)) |> result.map(Some)
  }
}

pub fn decode_strict_fields_pair(
  left: fn(native.Raw) -> Result(a, DecodeError),
  right: fn(native.Raw) -> Result(b, DecodeError),
  raw: native.Raw,
) -> Result(#(a, b), DecodeError) {
  use a <- result.try(left(raw))
  use b <- result.map(right(raw))
  #(a, b)
}

pub fn decode_strict_object(
  names: List(String),
  decode_fields: fn(native.Raw) -> Result(a, DecodeError),
  raw: native.Raw,
) -> Result(a, DecodeError) {
  case native.keys(raw) {
    Error(_) -> fail(codec.ExpectedObject)
    Ok(keys) -> {
      use item <- result.try(decode_fields(raw))
      // Raw comes only from the strict parser, which has already rejected
      // duplicate decoded names. Retain field-first unknown-key diagnostics.
      check_strict_keys(keys, names) |> result.replace(item)
    }
  }
}

fn check_strict_keys(
  keys: List(String),
  names: List(String),
) -> Result(Nil, DecodeError) {
  case keys {
    [] -> Ok(Nil)
    [key, ..rest] ->
      case list.contains(names, key) {
        True -> check_strict_keys(rest, names)
        False -> Error(DecodeError([Field(key)], codec.UnknownField))
      }
  }
}
