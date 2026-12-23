//// Mistakes refused where a codec is defined. Each was an encode error in
//// 3.x, reported only when a value hit it; `check` now returns it and first
//// use panics with it, as for every definition mistake. Encoding itself
//// stays fallible.

import gleam/option.{None, Some}
import gleam/string
import json/blueprint/codec
import json/blueprint/codegen
import json/blueprint/contract
import json/blueprint/value
import stopping

@external(erlang, "codec_test_ffi", "panic_message")
@external(javascript, "./codec_test_ffi.mjs", "panic_message")
fn panic_message(run: fn() -> a) -> Result(String, Nil)

fn schema_of(item: codec.Codec(a)) -> codec.Schema {
  let assert Ok(found) = codec.schema(item)
  found
}

// --- nullable around a codec whose JSON can be null ---------------------------

pub fn nested_nullable_is_a_definition_mistake_test() {
  // 3.x: check passed, and encoding Some(None) was
  // Error(EncodeError([], NullInsideNullable)).
  let nested = fn() { codec.nullable(codec.nullable(codec.int())) }
  stopping.with(fn() { codec.schema(nested()) }, codec.NestedNullable)
  let assert Ok(message) =
    panic_message(fn() { codec.encode(nested(), Some(Some(1))) })
  assert string.contains(message, "already be null")
  stopping.with(
    fn() { codec.schema(codec.nullable(codec.value())) },
    codec.NestedNullable,
  )
  stopping.with(
    fn() {
      codec.schema(
        codec.nullable(codec.describe(codec.nullable(codec.int()), "x")),
      )
    },
    codec.NestedNullable,
  )
  stopping.with(
    fn() {
      codec.schema(
        codec.nullable(
          codec.map(codec.nullable(codec.int()), fn(x) { x }, fn(x) { x }),
        ),
      )
    },
    codec.NestedNullable,
  )
  let any = contract.from_schema(schema_of(codec.value()))
  stopping.with(
    fn() { codec.schema(codec.nullable(contract.value_codec(any))) },
    codec.NestedNullable,
  )
  // A non-nullable inner codec is unchanged.
  assert codec.encode(codec.nullable(codec.int()), None) == Ok(value.Null)
  assert codec.encode_json(codec.nullable(codec.int()), Some(1)) == Ok("1")
}

pub fn a_format_set_that_can_write_null_is_refused_in_nullable_test() {
  let maybe_or_count =
    codec.formats({
      use maybe <- codec.format(codec.nullable(codec.string()), Maybe)
      use count <- codec.format(codec.int(), Count)
      codec.format_of(fn(item) {
        case item {
          Maybe(item) -> maybe(item)
          Count(item) -> count(item)
        }
      })
    })
  stopping.with(
    fn() { codec.schema(codec.nullable(maybe_or_count)) },
    codec.NestedNullable,
  )
}

pub type MaybeOrCount {
  Maybe(option.Option(String))
  Count(Int)
}

/// A `custom` codec without a schema cannot be checked where it is defined,
/// so writing `null` inside `nullable` stays an encode error.
pub fn a_custom_codec_without_schema_that_writes_null_fails_to_encode_test() {
  let writes_null =
    codec.custom(
      encode: fn(_: Int) { Ok(value.Null) },
      decode: fn(_) { Ok(0) },
      schema: None,
      placeholder: 0,
    )
  let wrapped = codec.nullable(writes_null)
  assert codec.schema(wrapped) == Error(codec.UnknownSchema)
  assert codec.encode(wrapped, None) == Ok(value.Null)
  assert codec.encode(wrapped, Some(1))
    == Error(codec.EncodeError([], codec.NullInsideNullable))
}

pub fn generated_nested_nullable_is_refused_test() {
  stopping.with(
    fn() { codegen.nullable(codegen.nullable(codegen.int())) },
    codec.NestedNullable,
  )
}

// --- generated enum encoders ---------------------------------------------------

pub type Role {
  Admin
  Member
}

/// A generated enum encoder matches the listed constructors with no
/// catch-all, so the compiler refuses a definition that misses one where
/// the generated module is compiled. 3.x compared by equality and returned
/// `UnknownEnumValue` from a catch-all when a value hit the missing one.
pub fn generated_enum_encoder_matches_every_constructor_test() {
  let assert Ok(admin) =
    codegen.enum_variant("admin", Admin, "definition_checks_test.Admin")
  let assert Ok(member) =
    codegen.enum_variant("member", Member, "definition_checks_test.Member")
  let assert Ok(definition) =
    codegen.string_enum("definition_checks_test.Role", [admin, member])
  let assert Ok(module) = codegen.compile("generated/role", "role", definition)
  assert !string.contains(module.content, "unknown_enum_value")
  assert !string.contains(module.content, "_ if item ==")
  assert string.contains(
    module.content,
    "    definition_checks_test.Admin -> Ok(value.String(\"admin\"))",
  )
  assert string.contains(
    module.content,
    "    definition_checks_test.Member -> Ok(json.string(\"member\"))",
  )
}
