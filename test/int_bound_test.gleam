//// `int()` reads an integer of at most 800 digits however it is written,
//// and writes only integers it reads back. 800 is the default number
//// parser's bound on digits as written, so every integer literal without
//// an exponent that the default parser admits reads, and an exponent
//// cannot expand a short token past 800 digits: `1e100000` stays refused
//// whatever the parser admits. 3.x and the earlier 4.0 work stopped at 24
//// digits, so a 25-digit `Int` could not be written or read on Erlang.
//// On JavaScript an `Int` must also be safe, which keeps it to 16 digits.

import gleam/string
import json/blueprint/codec
import json/blueprint/internal/generated
import json/blueprint/number
import json/blueprint/value

fn digits(count: Int) -> String {
  "9" <> string.repeat("1", count - 1)
}

@target(erlang)
fn parse_int(text: String) -> Int {
  let assert Ok(found) =
    number.parse(
      text,
      number.limits(
        max_token_bytes: 2048,
        max_significant_digits: 2000,
        max_exponent: 2000,
      ),
    )
  let assert Ok(found) = number.to_int(found, 2000)
  found
}

/// A number parsed with an exponent bound wide enough for `1e100000`.
fn wide_number(text: String) -> value.Value {
  let assert Ok(found) =
    number.parse(
      text,
      number.limits(
        max_token_bytes: 1024,
        max_significant_digits: 800,
        max_exponent: 200_000,
      ),
    )
  value.Number(found)
}

pub fn an_exponent_cannot_expand_past_the_bound_test() {
  assert codec.decode(codec.int(), wide_number("1e100000"))
    == Error(codec.DecodeError([], codec.ExpectedInt))
  assert codec.decode(codec.int(), wide_number("1e800"))
    == Error(codec.DecodeError([], codec.ExpectedInt))
  assert codec.decode_json(codec.int(), "1e900")
    == Error(codec.DecodeError([], codec.ExpectedInt))
  assert generated.decode_int(wide_number("1e100000"))
    == Error(codec.DecodeError([], codec.ExpectedInt))
}

pub fn a_literal_longer_than_the_parser_admits_is_refused_test() {
  let assert Error(_) = codec.decode_json(codec.int(), digits(801))
}

pub fn a_zero_padded_exponent_does_not_count_as_digits_test() {
  assert codec.decode_json(codec.int(), "1e" <> string.repeat("0", 1100))
    == Ok(1)
}

@target(erlang)
pub fn a_long_integer_round_trips_on_erlang_test() {
  [25, 30, 100, 800]
  |> each(fn(count) {
    let text = digits(count)
    let item = parse_int(text)
    let assert Ok(written_text) = codec.encode_json(codec.int(), item)
    assert codec.decode_json(codec.int(), written_text) == Ok(item)
    assert codec.decode_json(codec.int(), text) == Ok(item)
    let assert Ok(written) = codec.encode(codec.int(), item)
    assert codec.decode(codec.int(), written) == Ok(item)
    assert generated.encode_int(item) == codec.encode(codec.int(), item)
    assert generated.decode_int(written) == Ok(item)
    assert codec.decode_json(codec.int(), "-" <> text) == Ok(0 - item)
  })
  // An exponent that expands to at most 800 digits reads.
  assert codec.decode_json(codec.int(), "1e799")
    == Ok(parse_int("1" <> string.repeat("0", 799)))
  assert codec.decode_json(codec.int(), "12.5e30")
    == Ok(parse_int("125" <> string.repeat("0", 29)))
}

@target(erlang)
pub fn an_integer_longer_than_the_bound_fails_to_encode_on_erlang_test() {
  let item = parse_int(digits(801))
  assert codec.encode(codec.int(), item)
    == Error(codec.EncodeError([], codec.ExpectedInt))
  assert codec.encode_json(codec.int(), item)
    == Error(codec.EncodeError([], codec.ExpectedInt))
  assert generated.encode_int(item)
    == Error(codec.EncodeError([], codec.ExpectedInt))
}

@target(javascript)
pub fn a_long_integer_is_refused_on_javascript_test() {
  assert codec.decode_json(codec.int(), digits(25))
    == Error(codec.DecodeError([], codec.ExpectedInt))
  assert codec.decode_json(codec.int(), "1e30")
    == Error(codec.DecodeError([], codec.ExpectedInt))
}

@target(erlang)
fn each(items: List(a), run: fn(a) -> Nil) -> Nil {
  case items {
    [] -> Nil
    [item, ..rest] -> {
      run(item)
      each(rest, run)
    }
  }
}
