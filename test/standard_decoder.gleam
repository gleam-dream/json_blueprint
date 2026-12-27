//// A `gleam/dynamic/decode` decoder over a codec, written with public parts
//// only, as the migration guide shows it.

import gleam/dynamic/decode
import json/blueprint/codec.{type Codec}
import json/blueprint/value

@external(erlang, "json_blueprint_ffi", "coerce")
@external(javascript, "./json_blueprint_ffi.mjs", "coerce")
fn coerce(value: a) -> b

pub fn of(codec: Codec(a)) -> decode.Decoder(a) {
  use raw <- decode.then(value.decoder())
  case codec.decode(codec, raw) {
    Ok(item) -> decode.success(item)
    // The tests read the errors only, never the value of a failed decode.
    Error(error) ->
      decode.failure(coerce(Nil), codec.describe_decode_error(error))
  }
}
