//// `stopping.with(make, error)` asserts that `make` stops the program with
//// the definition mistake `error`.

import json/blueprint/codec

@external(erlang, "codec_test_ffi", "panic_message")
@external(javascript, "./codec_test_ffi.mjs", "panic_message")
fn panic_message(run: fn() -> a) -> Result(String, Nil)

pub fn with(make: fn() -> a, error: codec.DefinitionError) -> Nil {
  assert panic_message(make)
    == Ok(
      "json_blueprint: invalid codec definition: "
      <> codec.describe_definition_error(error),
    )
}
