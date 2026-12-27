//// gleam/json and other libraries.
////
//// `codec.to_json` returns a `json.Json`, for a library that writes one. It is
//// exact: a number without an exact `gleam/json` form, such as `1e400` in a
//// `codec.number()`, fails with `UnrepresentableNumber`.
////
//// A library that reads with a `decode.Decoder` gets one from `value.decoder`
//// and `codec.decode`. Such a decoder needs a user also when it fails, and
//// only the caller knows one. The parser that produced the data owns duplicate
//// keys, number precision and size limits. Where the text itself is at hand,
//// `codec.decode_json` needs none of this.

import examples/record.{type User, Member, User, user_codec}
import gleam/dynamic/decode
import gleam/json
import gleam/option
import json/blueprint/codec
import json/blueprint/value

pub fn user_decoder() -> decode.Decoder(User) {
  use raw <- decode.then(value.decoder())
  case codec.decode(user_codec(), raw) {
    Ok(user) -> decode.success(user)
    Error(error) ->
      decode.failure(
        User("", 0, option.None, Member),
        codec.describe_decode_error(error),
      )
  }
}

pub fn with_gleam_json(user: User) -> Result(User, json.DecodeError) {
  let assert Ok(encoded) = codec.to_json(user_codec(), user)
  json.parse(json.to_string(encoded), user_decoder())
}

/// Runs the example and returns what it shows.
pub fn demonstrate() -> String {
  let user = User("Ada", 36, option.Some("ada@example.com"), Member)
  assert with_gleam_json(user) == Ok(user)
  "the same codec round-trips through gleam/json"
}
