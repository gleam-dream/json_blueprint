//// Encoding is total: each cause of the former encode errors is ruled out
//// where the codec is defined or by the value's type. Each test shows the
//// former failure can no longer be expressed, and the behavior that
//// replaced it.

import gleam/int
import gleam/json
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import json/blueprint/codec
import json/blueprint/codegen
import json/blueprint/contract
import json/blueprint/internal/generated
import json/blueprint/number
import json/blueprint/value
import range_support

@external(erlang, "codec_test_ffi", "panic_message")
@external(javascript, "./codec_test_ffi.mjs", "panic_message")
fn panic_message(run: fn() -> a) -> Result(String, Nil)

fn power(base: Int, exponent: Int) -> Int {
  case exponent {
    0 -> 1
    _ -> base * power(base, exponent - 1)
  }
}

fn exact(text: String) -> number.Number {
  let assert Ok(found) = number.parse(text, number.default_limits())
  found
}

// --- int(): it writes exactly the integers it reads ----------------------------

pub fn int_writes_and_reads_24_digits_test() {
  let largest = codec.decode_json(codec.int(), "999999999999999999999999")
  case largest {
    // Erlang: 24 digits round-trip.
    Ok(item) -> {
      assert codec.encode_json(codec.int(), item) == "999999999999999999999999"
    }
    // JavaScript: the same text is past the safe range, refused on read.
    Error(_) -> Nil
  }
  let safe = 9_007_199_254_740_991
  assert codec.encode_json(codec.int(), safe) == "9007199254740991"
  assert codec.decode_json(codec.int(), "9007199254740991") == Ok(safe)
}

pub fn int_refuses_to_write_an_integer_longer_than_24_digits_test() {
  // 3.x: Error(EncodeError([], ExpectedInt)). int() reads at most 24 digits,
  // so writing more would make text it cannot read: a defect that panics.
  let big = power(10, 30) + 7
  case number.from_int(big) {
    Ok(_) -> {
      let assert Ok(message) =
        panic_message(fn() { codec.encode(codec.int(), big) })
      assert string.contains(message, "int()")
      assert string.contains(message, int.to_string(big))
      assert string.contains(message, "24 digits")
      let assert Ok(_) =
        panic_message(fn() { codec.encode_json(codec.int(), big) })
      Nil
    }
    // JavaScript: an Int this large is unsafe; the next test covers it.
    Error(_) -> Nil
  }
}

pub fn int_refuses_to_write_an_unsafe_javascript_integer_test() {
  // 3.x on JavaScript: Error(EncodeError([], UnsafeInteger)). int() refuses
  // to read an unsafe integer, so writing one panics.
  let big = power(2, 70)
  case number.from_int(big) {
    Ok(_) -> {
      assert codec.encode_json(codec.int(), big) == "1180591620717411303424"
    }
    Error(_) -> {
      let assert Ok(message) =
        panic_message(fn() { codec.encode_json(codec.int(), big) })
      assert string.contains(message, "int()")
      assert string.contains(message, "safe integer range")
      let assert Ok(_) = panic_message(fn() { codec.to_json(codec.int(), big) })
      Nil
    }
  }
}

fn on_javascript() -> Bool {
  // Only JavaScript's Int, a double, has an unsafe range.
  number.from_int(power(2, 60)) |> result.is_error
}

fn float_times(left: Float, right: Float) -> Float {
  left *. right
}

pub fn a_non_finite_float_panics_on_javascript_test() {
  // 3.x on JavaScript: Error(EncodeError([], NonFiniteFloat)). On Erlang the
  // overflowing arithmetic raises, so the value cannot exist; on JavaScript
  // it gives Infinity, which has no JSON, so encoding it panics.
  case on_javascript() {
    False -> Nil
    True -> {
      let infinity = float_times(1.0e300, 1.0e300)
      let assert Ok(message) =
        panic_message(fn() { codec.encode(codec.float(), infinity) })
      assert string.contains(message, "Infinity or NaN")
      Nil
    }
  }
}

// --- integer_between / number_between: the value's type owns the range ------

/// A type of the caller's that owns its range: only `new_percent` builds one.
pub opaque type Percent {
  Percent(points: Int)
}

pub fn new_percent(points: Int) -> Result(Percent, String) {
  case points >= 0 && points <= 100 {
    True -> Ok(Percent(points))
    False -> Error("percent outside 0 to 100")
  }
}

pub fn percent_points(percent: Percent) -> Int {
  percent.points
}

fn percent_codec() -> codec.Codec(Percent) {
  codec.integer_between(0, 100, decode: new_percent, encode: percent_points)
}

pub fn integer_between_encodes_the_type_that_owns_the_range_test() {
  // 3.x: `integer_between(0, 100)` was a `Codec(Int)` and encoding 101 was
  // Error(EncodeError([], IntegerOutsideRange(0, 100))). A `Percent` of 101
  // cannot be built, so there is nothing to refuse.
  let assert Ok(seventy) = new_percent(70)
  assert codec.encode_json(percent_codec(), seventy) == "70"
  let assert Error(_) = new_percent(101)
  assert codec.decode_json(percent_codec(), "70") == Ok(seventy)
  assert codec.decode_json(percent_codec(), "101")
    == Error(codec.DecodeError([], codec.IntegerOutsideRange(0, 100)))
  let assert Ok(schema) = codec.schema(percent_codec())
  assert codec.view(schema) == codec.IntegerRangeSchema(0, 100)
  let assert Ok(zero) = new_percent(0)
  assert codec.placeholder(percent_codec()) == zero
}

pub fn integer_between_reports_a_constructor_that_refuses_in_range_test() {
  let even =
    codec.integer_between(
      0,
      10,
      decode: fn(n) {
        case n % 2 {
          0 -> Ok(n)
          _ -> Error("odd")
        }
      },
      encode: fn(n) { n },
    )
  assert codec.decode_json(even, "3")
    == Error(codec.DecodeError([], codec.Custom("odd")))
}

pub fn integer_between_checks_its_functions_at_the_bounds_test() {
  let refuses_minimum =
    codec.integer_between(
      0,
      10,
      decode: fn(n) {
        case n > 0 {
          True -> Ok(n)
          False -> Error("positive only")
        }
      },
      encode: fn(n) { n },
    )
  assert codec.check(refuses_minimum) == Error(codec.RefusedIntegerBound(0))
  let assert Ok(message) =
    panic_message(fn() { codec.placeholder(refuses_minimum) })
  assert string.contains(message, "integer bound 0")
  let shifts = codec.integer_between(0, 10, decode: Ok, encode: fn(n) { n + 1 })
  assert codec.check(shifts) == Error(codec.RefusedIntegerBound(0))
}

pub fn number_between_encodes_the_type_that_owns_the_range_test() {
  let low = exact("0.5")
  let high = exact("1.5")
  let ratio =
    codec.number_between(low, high, decode: Ok, encode: fn(item) { item })
  assert codec.encode_json(ratio, exact("1.25")) == "1.25"
  assert codec.decode_json(ratio, "2")
    == Error(codec.DecodeError([], codec.NumberOutsideRange(low, high)))
  let refusing =
    codec.number_between(
      low,
      high,
      decode: fn(_) { Error("no") },
      encode: fn(item) { item },
    )
  assert codec.check(refusing) == Error(codec.RefusedNumberBound(low))
}

pub fn integer_between_refuses_to_write_outside_its_range_test() {
  // A plain Int owns no range, so its codec meets values outside it. The
  // codec refuses to read them, so writing one is a defect that panics.
  let plain = codec.integer_between(0, 100, decode: Ok, encode: fn(n) { n })
  assert codec.encode_json(plain, 100) == "100"
  let assert Ok(message) = panic_message(fn() { codec.encode(plain, 101) })
  assert string.contains(message, "integer_between(0, 100)")
  assert string.contains(message, "101")
  let assert Ok(_) = panic_message(fn() { codec.encode_json(plain, -1) })
  // A reader that leaves the range past a check of the bounds alone.
  let assert Ok(ten) = new_percent(10)
  let doubling =
    codec.integer_between(0, 100, decode: new_percent, encode: fn(p) {
      case percent_points(p) {
        0 | 100 -> percent_points(p)
        points -> points * 20
      }
    })
  let assert Ok(_) = codec.check(doubling)
  let assert Ok(message) = panic_message(fn() { codec.encode(doubling, ten) })
  assert string.contains(message, "200")
}

pub fn number_between_refuses_to_write_outside_its_range_test() {
  let low = exact("0.5")
  let high = exact("1.5")
  let ratio =
    codec.number_between(low, high, decode: Ok, encode: fn(item) { item })
  let assert Ok(message) =
    panic_message(fn() { codec.encode(ratio, exact("2")) })
  assert string.contains(
    message,
    "number_between("
      <> number.to_string(low)
      <> ", "
      <> number.to_string(high)
      <> ")",
  )
  assert string.contains(message, "cannot write 2:")
  let assert Ok(_) =
    panic_message(fn() { codec.encode_json(ratio, exact("0.25")) })
  Nil
}

// --- string_enum: a total label function -------------------------------------

pub type Role {
  Admin
  Member
}

fn role_label(role: Role) -> String {
  case role {
    Admin -> "admin"
    Member -> "member"
  }
}

pub fn string_enum_encodes_through_its_label_function_test() {
  // 3.x: a value missing from the list was Error(EncodeError([],
  // UnknownEnumValue)). The label function's `case` is checked for
  // exhaustiveness, so every value has a label.
  let roles =
    codec.string_enum([#("admin", Admin), #("member", Member)], role_label)
  assert codec.encode(roles, Member) == value.String("member")
  assert codec.decode_json(roles, "\"admin\"") == Ok(Admin)
}

pub fn string_enum_refuses_a_label_function_that_disagrees_test() {
  let roles =
    codec.string_enum([#("admin", Admin), #("staff", Member)], role_label)
  assert codec.check(roles) == Error(codec.MismatchedEnumLabel("staff"))
  let assert Ok(message) = panic_message(fn() { codec.encode(roles, Admin) })
  assert string.contains(message, "\"staff\"")
}

pub type Access {
  Reader
  Writer
  Owner
}

pub fn string_enum_refuses_to_write_a_label_it_cannot_read_test() {
  // Owner is missing from the list, but the label function, a `case`, still
  // labels it. The codec refuses to read "owner", so writing it panics.
  let access =
    codec.string_enum([#("reader", Reader), #("writer", Writer)], fn(item) {
      case item {
        Reader -> "reader"
        Writer -> "writer"
        Owner -> "owner"
      }
    })
  let assert Ok(_) = codec.check(access)
  assert codec.encode_json(access, Writer) == "\"writer\""
  let assert Ok(message) = panic_message(fn() { codec.encode(access, Owner) })
  assert string.contains(message, "string_enum")
  assert string.contains(message, "\"owner\"")
  assert string.contains(message, "Owner")
  // Labels from data over a plain String: one outside the list panics.
  let ids = codec.string_enum([#("a", "a"), #("b", "b")], fn(id) { id })
  assert codec.encode_json(ids, "b") == "\"b\""
  let assert Ok(_) = panic_message(fn() { codec.encode_json(ids, "c") })
  Nil
}

pub fn string_enum_refuses_a_label_that_reads_back_as_another_value_test() {
  // Owner is labelled "writer", which reads back as Writer: the codec would
  // read a different value than it wrote.
  let access =
    codec.string_enum([#("reader", Reader), #("writer", Writer)], fn(item) {
      case item {
        Reader -> "reader"
        Writer | Owner -> "writer"
      }
    })
  let assert Ok(_) = codec.check(access)
  let assert Ok(message) = panic_message(fn() { codec.encode(access, Owner) })
  assert string.contains(message, "\"writer\"")
  assert string.contains(message, "Writer")
}

// --- nullable: refused where it is defined ------------------------------------

pub fn nested_nullable_is_a_definition_mistake_test() {
  // 3.x: encoding Some(None) was Error(EncodeError([], NullInsideNullable)).
  let nested = codec.nullable(codec.nullable(codec.int()))
  assert codec.check(nested) == Error(codec.NestedNullable)
  let assert Ok(message) =
    panic_message(fn() { codec.encode(nested, Some(Some(1))) })
  assert string.contains(message, "already be null")
  assert codec.check(codec.nullable(codec.value()))
    == Error(codec.NestedNullable)
  assert codec.check(
      codec.nullable(codec.describe(codec.nullable(codec.int()), "x")),
    )
    == Error(codec.NestedNullable)
  assert codec.check(
      codec.nullable(
        codec.map(codec.nullable(codec.int()), fn(x) { x }, fn(x) { x }),
      ),
    )
    == Error(codec.NestedNullable)
  let any = contract.from_schema(schema_of(codec.value()))
  assert codec.check(codec.nullable(contract.value_codec(any)))
    == Error(codec.NestedNullable)
  // A non-nullable inner codec is unchanged.
  assert codec.encode(codec.nullable(codec.int()), None) == value.Null
}

fn schema_of(item: codec.Codec(a)) -> codec.Schema {
  let assert Ok(found) = codec.schema(item)
  found
}

pub fn a_custom_codec_without_schema_that_writes_null_panics_test() {
  let writes_null =
    codec.custom(
      encode: fn(_: Int) { value.Null },
      decode: fn(_) { Ok(0) },
      schema: None,
      placeholder: 0,
    )
  let wrapped = codec.nullable(writes_null)
  assert codec.encode(wrapped, None) == value.Null
  let assert Ok(message) =
    panic_message(fn() { codec.encode(wrapped, Some(1)) })
  assert string.contains(message, "already be null")
}

// --- try_map and custom: total encode directions ------------------------------

pub fn try_map_refines_decoding_only_test() {
  // 3.x: `encode: fn(b) -> Result(a, String)` could fail with Custom.
  let non_empty =
    codec.try_map(
      codec.string(),
      decode: fn(text) {
        case text {
          "" -> Error("empty")
          _ -> Ok(text)
        }
      },
      encode: fn(text) { text },
      placeholder: "x",
    )
  assert codec.encode_json(non_empty, "a") == "\"a\""
  assert codec.decode_json(non_empty, "\"\"")
    == Error(codec.DecodeError([], codec.Custom("empty")))
}

pub fn custom_encodes_with_a_total_function_test() {
  let shouting =
    codec.custom(
      encode: fn(text: String) { value.String(string.uppercase(text)) },
      decode: fn(raw) {
        case raw {
          value.String(text) -> Ok(string.lowercase(text))
          _ -> Error(codec.decode_failure("expected text"))
        }
      },
      schema: Some(schema_of(codec.string())),
      placeholder: "",
    )
  assert codec.encode_json(shouting, "hi") == "\"HI\""
}

// --- contract.value_codec: the encoded value is already validated ------------

pub fn value_codec_encodes_validated_values_test() {
  // 3.x: `Codec(Value)` validated while encoding and could fail with the
  // first validation error. A `ValidatedValue` passed validation already.
  let assert Ok(names) = contract.from_codec(codec.list(codec.string()))
  let names_codec = contract.value_codec(names)
  let assert Ok(raw) = value.parse("[\"a\"]", value.default_limits())
  let assert Ok(validated) = contract.validate(names, raw)
  assert codec.encode(names_codec, validated) == raw
  let assert Ok(decoded) = codec.decode(names_codec, raw)
  assert contract.value(decoded) == raw
  let assert Ok(numbers_raw) = value.parse("[1]", value.default_limits())
  assert codec.decode(names_codec, numbers_raw)
    == Error(codec.DecodeError([codec.Index(0)], codec.ExpectedString))
}

pub fn value_codec_panics_on_a_value_of_another_schema_test() {
  let assert Ok(names) = contract.from_codec(codec.list(codec.string()))
  let assert Ok(numbers) = contract.from_codec(codec.list(codec.int()))
  let assert Ok(raw) = value.parse("[1]", value.default_limits())
  let assert Ok(validated) = contract.validate(numbers, raw)
  let assert Ok(message) =
    panic_message(fn() { codec.encode(contract.value_codec(names), validated) })
  assert string.contains(message, "another schema")
  // A value of another schema that this contract accepts is written.
  let assert Ok(empty) = value.parse("[]", value.default_limits())
  let assert Ok(validated_empty) = contract.validate(numbers, empty)
  assert codec.encode(contract.value_codec(names), validated_empty) == empty
}

// --- to_json: the one conversion that can fail ---------------------------------

pub fn to_json_names_an_unrepresentable_number_test() {
  let huge = exact("1e400")
  assert codec.to_json(codec.list(codec.number()), [exact("1"), huge])
    == Error(codec.UnrepresentableNumber([codec.Index(1)], huge))
  let assert Ok(converted) = codec.to_json(codec.list(codec.int()), [1, 2])
  assert json.to_string(converted) == "[1,2]"
}

// --- generated codecs ----------------------------------------------------------

pub fn generated_enum_encoder_matches_every_constructor_test() {
  let assert Ok(admin) =
    codegen.enum_variant("admin", Admin, "total_encode_test.Admin")
  let assert Ok(member) =
    codegen.enum_variant("member", Member, "total_encode_test.Member")
  let assert Ok(definition) =
    codegen.string_enum("total_encode_test.Role", [admin, member])
  let assert Ok(module) = codegen.compile("generated/role", "role", definition)
  assert !string.contains(module.content, "_ ->\n")
  assert !string.contains(module.content, "unknown_enum_value")
  assert string.contains(
    module.content,
    "total_encode_test.Admin -> value.String(\"admin\")",
  )
  assert !string.contains(module.content, "EncodeError")
}

pub fn generated_nested_nullable_is_refused_test() {
  assert codegen.compile(
      "generated/nested",
      "nested",
      codegen.nullable(codegen.nullable(codegen.int())),
    )
    == Error(codegen.InvalidDefinition(codec.NestedNullable))
}

pub fn generated_integer_between_needs_a_refinement_test() {
  let assert Ok(refinement) =
    codegen.named_refinement(
      new_percent,
      "total_encode_test.new_percent",
      percent_points,
      "total_encode_test.percent_points",
    )
  let assert Ok(definition) =
    codegen.integer_between(0, 100, "total_encode_test.Percent", refinement)
  let assert Ok(seventy) = new_percent(70)
  assert codec.encode_json(codegen.runtime(definition), seventy) == "70"
  let assert Ok(module) =
    codegen.compile("generated/percent", "percent", definition)
  assert string.contains(
    module.content,
    "generated.encode_integer_between(0, 100, total_encode_test.percent_points(item))",
  )
  assert string.contains(
    module.content,
    "generated.encode_native_integer_between(0, 100, total_encode_test.percent_points(item))",
  )
  assert !string.contains(module.content, "EncodeError")
}

pub fn generated_encoders_refuse_to_write_what_they_cannot_read_test() {
  let assert Ok(message) =
    panic_message(fn() { generated.encode_integer_between(0, 100, 101) })
  assert string.contains(message, "integer_between(0, 100)")
  let assert Ok(_) =
    panic_message(fn() { generated.encode_native_integer_between(0, 100, -1) })
  assert generated.encode_integer_between(0, 100, 100)
    == codec.encode(codec.int(), 100)
  let big = power(10, 30) + 7
  let assert Ok(message) = panic_message(fn() { generated.encode_int(big) })
  assert string.contains(message, "int()")
  let assert Ok(_) = panic_message(fn() { generated.encode_native_int(big) })
  // A plain-Int range definition through the runtime codec panics too.
  let plain = codegen.runtime(range_support.definition_between(0, 9))
  let assert Ok(_) = panic_message(fn() { codec.encode(plain, 10) })
  Nil
}
