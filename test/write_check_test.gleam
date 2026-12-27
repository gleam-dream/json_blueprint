//// `try_map` runs its `decode` on writing too, once for each value and layer.

import gleam/int
import gleam/list
import gleam/option.{None}
import json/blueprint/codec.{type Codec}
import json/blueprint/contract
import json/blueprint/value

@external(erlang, "codec_probe_ffi", "log")
@external(javascript, "./codec_probe_ffi.mjs", "log")
fn log(entry: String) -> Nil

@external(erlang, "codec_probe_ffi", "take")
@external(javascript, "./codec_probe_ffi.mjs", "take")
fn take() -> List(String)

fn positive(inner: Codec(Int)) -> Codec(Int) {
  codec.try_map(
    inner,
    decode: fn(count) {
      log("checked")
      case count > 0 {
        True -> Ok(count)
        False -> Error("expected a positive number")
      }
    },
    encode: Ok,
  )
}

fn layers(inner: Codec(Int), left: Int) -> Codec(Int) {
  case left {
    0 -> inner
    _ -> layers(positive(inner), left - 1)
  }
}

fn checks_while(run: fn() -> a) -> Int {
  let _ = take()
  let _ = run()
  list.length(take())
}

pub fn a_value_that_decode_refuses_is_not_written_test() -> Nil {
  let counts = codec.list(positive(codec.int()))
  let refused =
    Error(codec.EncodeError(
      [codec.Index(1)],
      codec.Custom("expected a positive number"),
    ))
  assert codec.encode_json(counts, [1, 2]) == Ok("[1,2]")
  assert codec.encode_json(counts, [1, 0]) == refused
  assert codec.encode(counts, [1, 0]) |> refusal == refused
  assert codec.to_json(counts, [1, 0]) |> refusal == refused
}

fn refusal(
  result: Result(a, codec.EncodeError),
) -> Result(String, codec.EncodeError) {
  case result {
    Ok(_) -> Ok("")
    Error(error) -> Error(error)
  }
}

/// A check inside a check inside a check costs their sum on writing and on
/// reading, never their product.
pub fn layers_of_checks_run_once_each_test() -> Nil {
  use depth <- list.each([1, 2, 4, 8, 16])
  let count = layers(codec.int(), depth)
  let written = checks_while(fn() { codec.encode_json(count, 5) })
  let read = checks_while(fn() { codec.decode_json(count, "5") })
  assert #(depth, written, read) == #(depth, depth, depth)
}

/// The number of checks follows the number of values.
pub fn a_list_runs_one_check_for_each_item_test() -> Nil {
  use size <- list.each([1, 10, 1000])
  let items = list.repeat(5, size)
  let counts = codec.list(positive(codec.int()))
  assert checks_while(fn() { codec.encode_json(counts, items) }) == size
}

/// `custom` writes without a check, for a type that already proves its rule.
pub fn custom_writes_without_a_check_test() -> Nil {
  let inner = positive(codec.int())
  let trusted =
    codec.custom(
      encode: fn(count) { codec.encode(codec.int(), count) },
      decode: codec.decode(inner, _),
      schema: None,
    )
  assert checks_while(fn() { codec.encode_json(trusted, 5) }) == 0
  assert checks_while(fn() { codec.decode_json(trusted, "5") }) == 1
}

/// A codec applies its own rule to a value that another contract accepted.
pub fn a_codec_applies_its_own_bounds_to_an_accepted_value_test() -> Nil {
  let wide = codec.integer_between(0, 10)
  let narrow = codec.integer_between(0, 9)
  let assert Ok(accepting) = contract.from_codec(wide)
  let assert Ok(ten) = value.parse(int.to_string(10), value.default_limits())
  let assert Ok(validated) = contract.validate(accepting, ten)
  assert codec.decode(wide, contract.value(validated)) == Ok(10)
  let assert Error(codec.DecodeError([], codec.IntegerOutsideRange(0, 9))) =
    codec.decode(narrow, contract.value(validated))
  let assert Ok(other) = contract.from_codec(narrow)
  assert !contract.same_schema(accepting, other)
}
