//// `stopping.with(make, error)` asserts that `make` stops the program with
//// the definition mistake `error`. The message of a record's mistake goes on
//// with the names of its fields.

import gleam/string
import json/blueprint/codec

@external(erlang, "codec_test_ffi", "panic_message")
@external(javascript, "./codec_test_ffi.mjs", "panic_message")
fn panic_message(run: fn() -> a) -> Result(String, Nil)

pub fn with(make: fn() -> a, error: codec.DefinitionError) -> Nil {
  let assert Ok(message) = panic_message(make)
  assert string.starts_with(
    message,
    "json_blueprint: invalid codec definition: "
      <> codec.describe_definition_error(error),
  )
}
