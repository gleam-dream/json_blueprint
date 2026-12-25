import gleam/list
import gleam/order
import gleam/string
import gleeunit/should
import json/blueprint/codec
import json/blueprint/number
import json/blueprint/value

@external(erlang, "number_test_ffi", "float_from_hex")
@external(javascript, "./number_test_ffi.mjs", "float_from_hex")
fn float_from_hex(hex: String) -> Float

@external(erlang, "number_test_ffi", "float_to_bits_hex")
@external(javascript, "./number_test_ffi.mjs", "float_to_bits_hex")
fn float_to_bits_hex(value: Float) -> String

@external(erlang, "number_test_ffi", "call_from_int_raw")
@external(javascript, "./number_test_ffi.mjs", "call_from_int_raw")
fn call_from_int_raw(
  from_int_fn: fn(Int) -> Result(number.Number, number.IntegerConstructionError),
  kind: String,
) -> Result(number.Number, number.IntegerConstructionError)

fn default_limits() -> number.Limits {
  number.limits(64, 32, 1200)
}

fn default_projection_limit() -> Int {
  24
}

// Beyond the safe range, an Int exists on Erlang only.
@target(erlang)
fn two_to_the_53() -> Result(Int, number.IntegerProjectionError) {
  Ok(9_007_199_254_740_992)
}

@target(erlang)
fn two_to_the_53_plus_1() -> Result(Int, number.IntegerProjectionError) {
  Ok(9_007_199_254_740_993)
}

@target(javascript)
fn two_to_the_53() -> Result(Int, number.IntegerProjectionError) {
  Error(number.UnsupportedNativeInteger)
}

@target(javascript)
fn two_to_the_53_plus_1() -> Result(Int, number.IntegerProjectionError) {
  Error(number.UnsupportedNativeInteger)
}

pub fn number_resource_limits_test() {
  let short_token_limits = number.limits(5, 100, 1000)
  number.parse("123456", short_token_limits)
  |> should.equal(Error(number.TokenTooLong))

  let few_digits_limits = number.limits(100, 3, 1000)
  number.parse("1234", few_digits_limits)
  |> should.equal(Error(number.TooManySignificandDigits))

  let small_exp_limits = number.limits(100, 100, 5)
  number.parse("1e10", small_exp_limits)
  |> should.equal(Error(number.ExponentOutOfRange))

  let def_limits = number.limits(100, 100, 100)
  number.parse("1.2.3", def_limits)
  |> should.equal(Error(number.InvalidSyntax))
}

pub fn integer_projection_limits_test() {
  let limits = number.limits(1024, 100, 1000)
  let digit_limit = 2

  let assert Ok(fractional) = number.parse("1.23", limits)
  number.to_int(fractional, digit_limit)
  |> should.equal(Error(number.FractionalInteger))

  let assert Ok(too_large) = number.parse("123", limits)
  number.to_int(too_large, digit_limit)
  |> should.equal(Error(number.IntegerDigitLimitExceeded))
}

pub fn limits_below_one_fail_closed_test() {
  number.parse("1", number.limits(0, 10, 10))
  |> should.equal(Error(number.TokenTooLong))
  number.parse("1", number.limits(10, 0, 10))
  |> should.equal(Error(number.TooManySignificandDigits))
  number.parse("10", number.limits(10, 10, -1))
  |> should.equal(Error(number.ExponentOutOfRange))
  number.parse("0", number.limits(10, 10, -1))
  |> should.be_ok
  let assert Ok(twelve) = number.parse("12", number.default_limits())
  number.to_int(twelve, 0)
  |> should.equal(Error(number.IntegerDigitLimitExceeded))
}

pub fn default_limits_are_1024_bytes_800_digits_exponent_1200_test() {
  let limits = number.default_limits()
  number.parse("1" <> string.repeat("0", 799), limits) |> should.be_ok
  number.parse("1" <> string.repeat("1", 800), limits)
  |> should.equal(Error(number.TooManySignificandDigits))
  number.parse("1e1200", limits) |> should.be_ok
  number.parse("1e1201", limits)
  |> should.equal(Error(number.ExponentOutOfRange))
  number.parse("1e" <> string.repeat("0", 1023), limits)
  |> should.equal(Error(number.TokenTooLong))
  number.parse("1e" <> string.repeat("0", 1022), limits) |> should.be_ok
}

pub fn from_float_is_the_shortest_round_trip_decimal_test() {
  let assert Ok(tenth) = number.from_float(0.1)
  number.to_string(tenth) |> should.equal("1e-1")
  let assert Ok(exact_tenth) = number.from_float_exact(0.1)
  { exact_tenth == tenth } |> should.be_false
  let assert Ok(big) = number.from_float(1.0e20)
  number.to_string(big) |> should.equal("1e20")
  let assert Ok(negative) = number.from_float(-2.5)
  number.to_string(negative) |> should.equal("-2.5")
  let assert Ok(zero) = number.from_float(-0.0)
  number.to_string(zero) |> should.equal("0")
}

pub fn to_float_rounds_to_the_nearest_float_test() {
  let limits = number.default_limits()
  let assert Ok(tenth) = number.parse("0.1", limits)
  number.to_float(tenth) |> should.equal(Ok(0.1))
  number.to_float_exact(tenth) |> should.equal(Error(number.FloatInexact))
  let assert Ok(long) = number.parse("0.1000000000000000000001", limits)
  number.to_float(long) |> should.equal(Ok(0.1))
  let assert Ok(huge) = number.parse("1e400", limits)
  number.to_float(huge) |> should.equal(Error(number.FloatOverflow))
  let assert Ok(tiny) = number.parse("1e-400", limits)
  number.to_float(tiny) |> should.equal(Ok(0.0))
}

pub fn from_int_small_integers_are_canonical_test() {
  let limits = number.default_limits()
  let assert Ok(direct) = number.from_int(999_999_999_999_999)
  let assert Ok(parsed) = number.parse("999999999999999", limits)
  direct |> should.equal(parsed)
  let assert Ok(direct) = number.from_int(-1_000_000_000_000_000)
  let assert Ok(parsed) = number.parse("-1e15", limits)
  direct |> should.equal(parsed)
  let assert Ok(direct) = number.from_int(1_000_000_000_000_001)
  let assert Ok(parsed) = number.parse("1000000000000001", limits)
  direct |> should.equal(parsed)
}

/// The rejected tokens of the number oracle.
pub fn rejected_tokens_test() {
  use #(token, error) <- list.each([
    #("+1", number.InvalidSyntax),
    #("01", number.InvalidSyntax),
    #("1.", number.InvalidSyntax),
    #(".1", number.InvalidSyntax),
    #("1e", number.InvalidSyntax),
    #("1e+", number.InvalidSyntax),
    #("--1", number.InvalidSyntax),
    #("1.2.3", number.InvalidSyntax),
    #(string.repeat("9", 33) <> "e+", number.InvalidSyntax),
    #("١", number.InvalidSyntax),
    #(" 1", number.InvalidSyntax),
    #(string.repeat("9", 33), number.TooManySignificandDigits),
    #(string.repeat("9", 33) <> "e1", number.TooManySignificandDigits),
    #(string.repeat("9", 65), number.TokenTooLong),
    #("1e1201", number.ExponentOutOfRange),
    #("0e1266", number.ExponentOutOfRange),
  ])
  assert #(token, number.parse(token, default_limits()))
    == #(token, Error(error))
}

/// The accepted tokens of the number oracle: token, canonical text, `Int` and
/// exact float. A number is an integer unless its `Int` is refused as
/// fractional.
pub fn accepted_tokens_test() {
  use #(token, text, int, float) <- list.each([
    #("-0", "0", Ok(0), Ok(0.0)),
    #("0", "0", Ok(0), Ok(0.0)),
    #("1", "1", Ok(1), Ok(1.0)),
    #("1.0", "1", Ok(1), Ok(1.0)),
    #("10e-1", "1", Ok(1), Ok(1.0)),
    #("100e-2", "1", Ok(1), Ok(1.0)),
    #(
      "123.45",
      "1.2345e2",
      Error(number.FractionalInteger),
      Error(number.FloatInexact),
    ),
    #("1.2300e2", "1.23e2", Ok(123), Ok(123.0)),
    #(
      "123.45e1201",
      "1.2345e1203",
      Error(number.IntegerDigitLimitExceeded),
      Error(number.FloatOverflow),
    ),
    #(
      "100e-1202",
      "1e-1200",
      Error(number.FractionalInteger),
      Error(number.FloatUnderflow),
    ),
    #("0.5", "5e-1", Error(number.FractionalInteger), Ok(0.5)),
    #(
      "0.1",
      "1e-1",
      Error(number.FractionalInteger),
      Error(number.FloatInexact),
    ),
    #("0.125", "1.25e-1", Error(number.FractionalInteger), Ok(0.125)),
    #(
      "9007199254740992",
      "9.007199254740992e15",
      two_to_the_53(),
      Ok(9_007_199_254_740_992.0),
    ),
    #(
      "9007199254740993",
      "9.007199254740993e15",
      two_to_the_53_plus_1(),
      Error(number.FloatInexact),
    ),
    #(
      "123456789012345678901234567890",
      "1.2345678901234567890123456789e29",
      Error(number.IntegerDigitLimitExceeded),
      Error(number.FloatInexact),
    ),
    #(
      "1e400",
      "1e400",
      Error(number.IntegerDigitLimitExceeded),
      Error(number.FloatOverflow),
    ),
    #(
      "1e-400",
      "1e-400",
      Error(number.FractionalInteger),
      Error(number.FloatUnderflow),
    ),
    #(
      "1e-324",
      "1e-324",
      Error(number.FractionalInteger),
      Error(number.FloatUnderflow),
    ),
    #(
      "1.7976931348623157e308",
      "1.7976931348623157e308",
      Error(number.IntegerDigitLimitExceeded),
      Error(number.FloatInexact),
    ),
    #(
      "1.7976931348623159e308",
      "1.7976931348623159e308",
      Error(number.IntegerDigitLimitExceeded),
      Error(number.FloatOverflow),
    ),
    #("-0.5", "-5e-1", Error(number.FractionalInteger), Ok(-0.5)),
    #(
      "-123.45",
      "-1.2345e2",
      Error(number.FractionalInteger),
      Error(number.FloatInexact),
    ),
  ])
  let assert Ok(found) = number.parse(token, default_limits())
  assert #(
      token,
      number.to_string(found),
      number.to_int(found, default_projection_limit()),
      number.to_float_exact(found),
      number.is_integer(found),
    )
    == #(token, text, int, float, int != Error(number.FractionalInteger))
}

pub fn compare_cases_test() {
  use #(left, right, expected) <- list.each([
    #("1", "1.0", order.Eq),
    #("-0", "0", order.Eq),
    #("9007199254740993", "9007199254740992", order.Gt),
    #("-2", "-10", order.Gt),
    #("-1.01", "-1.001", order.Lt),
    #("-1", "1", order.Lt),
    #("1", "0.99", order.Gt),
    #("1.20", "12e-1", order.Eq),
    #("1.01", "1.001", order.Gt),
    #("1e3", "9.99e2", order.Gt),
    #("0.001", "0.01", order.Lt),
    #("1.2300e2", "123", order.Eq),
  ])
  let assert Ok(a) = number.parse(left, default_limits())
  let assert Ok(b) = number.parse(right, default_limits())
  assert #(left, right, number.compare(a, b)) == #(left, right, expected)
}

/// The float fixtures of the number oracle: bits, exact decimal, and the bits
/// read back. Negative zero loses its sign.
pub fn from_float_exact_cases_test() {
  use #(bits, text, read_back) <- list.each([
    #("0000000000000000", "0", "0000000000000000"),
    #("8000000000000000", "0", "0000000000000000"),
    #("3fe0000000000000", "5e-1", "3fe0000000000000"),
    #(
      "3fb999999999999a",
      "1.000000000000000055511151231257827021181583404541015625e-1",
      "3fb999999999999a",
    ),
    #(
      "0000000000000001",
      "4.940656458412465441765687928682213723650598026143247644255856825006755072702087518652998363616359923797965646954457177309266567103559397963987747960107818781263007131903114045278458171678489821036887186360569987307230500063874091535649843873124733972731696151400317153853980741262385655911710266585566867681870395603106249319452715914924553293054565444011274801297099995419319894090804165633245247571478690147267801593552386115501348035264934720193790268107107491703332226844753335720832431936092382893458368060106011506169809753078342277318329247904982524730776375927247874656084778203734469699533647017972677717585125660551199131504891101451037862738167250955837389733598993664809941164205702637090279242767544565229087538682506419718265533447265625e-324",
      "0000000000000001",
    ),
    #(
      "7fefffffffffffff",
      "1.79769313486231570814527423731704356798070567525844996598917476803157260780028538760589558632766878171540458953514382464234321326889464182768467546703537516986049910576551282076245490090389328944075868508455133942304583236903222948165808559332123348274797826204144723168738177180919299881250404026184124858368e308",
      "7fefffffffffffff",
    ),
    #(
      "bfb999999999999a",
      "-1.000000000000000055511151231257827021181583404541015625e-1",
      "bfb999999999999a",
    ),
  ])
  let assert Ok(found) = number.from_float_exact(float_from_hex(bits))
  let assert Ok(float) = number.to_float_exact(found)
  assert #(bits, number.to_string(found), float_to_bits_hex(float))
    == #(bits, text, read_back)
}

pub fn from_int_cases_test() {
  use #(int, text) <- list.each([
    #(0, "0"),
    #(12, "1.2e1"),
    #(120, "1.2e2"),
    #(-120, "-1.2e2"),
  ])
  let assert Ok(found) = number.from_int(int)
  assert #(
      number.to_string(found),
      number.to_int(found, default_projection_limit()),
    )
    == #(text, Ok(int))
}

@target(erlang)
pub fn from_int_large_case_test() {
  let proj_limit = default_projection_limit()
  // 9_007_199_254_740_993 -> canonical "9.007199254740993e15", int 9_007_199_254_740_993
  let assert Ok(large_int) = number.from_int(9_007_199_254_740_993)
  number.to_string(large_int) |> should.equal("9.007199254740993e15")
  number.to_int(large_int, proj_limit)
  |> should.equal(Ok(9_007_199_254_740_993))
}

@target(javascript)
pub fn from_int_large_case_test() {
  let proj_limit = default_projection_limit()
  // On JS, the maximum safe native integer is 9_007_199_254_740_991 (2^53 - 1)
  let assert Ok(max_safe) = number.from_int(9_007_199_254_740_991)
  number.to_string(max_safe) |> should.equal("9.007199254740991e15")
  number.to_int(max_safe, proj_limit)
  |> should.equal(Ok(9_007_199_254_740_991))
}

@target(javascript)
pub fn from_int_js_adversarial_guard_test() {
  call_from_int_raw(number.from_int, "nan")
  |> should.equal(Error(number.NonFiniteInteger))

  call_from_int_raw(number.from_int, "infinity")
  |> should.equal(Error(number.NonFiniteInteger))

  call_from_int_raw(number.from_int, "neg_infinity")
  |> should.equal(Error(number.NonFiniteInteger))

  call_from_int_raw(number.from_int, "fractional")
  |> should.equal(Error(number.NonIntegerValue))

  call_from_int_raw(number.from_int, "unsafe_int")
  |> should.equal(Error(number.UnsafeNativeInteger))

  // In JS, 9007199254740993 rounds to 9007199254740992 before construction;
  // it must be rejected with UnsafeNativeInteger, not silently accepted.
  call_from_int_raw(number.from_int, "rounded_before_construction")
  |> should.equal(Error(number.UnsafeNativeInteger))

  call_from_int_raw(number.from_int, "neg_unsafe_int")
  |> should.equal(Error(number.UnsafeNativeInteger))

  call_from_int_raw(number.from_int, "max_safe")
  |> should.be_ok

  call_from_int_raw(number.from_int, "min_safe")
  |> should.be_ok
}

@target(erlang)
pub fn from_int_erlang_adversarial_guard_test() {
  call_from_int_raw(number.from_int, "nan")
  |> should.equal(Error(number.NonFiniteInteger))

  call_from_int_raw(number.from_int, "fractional")
  |> should.equal(Error(number.NonIntegerValue))
}

pub fn normalization_near_native_exponent_boundary_stays_exact_test() {
  let limits = number.limits(100, 100, 9_007_199_254_740_991)
  let assert Ok(plain) = number.parse("1e-9007199254740991", limits)
  let assert Ok(zeroes) = number.parse("1.00e-9007199254740991", limits)
  number.compare(plain, zeroes) |> should.equal(order.Eq)
  number.to_string(zeroes) |> should.equal("1e-9007199254740991")
  let assert Ok(positive) = number.parse("1e9007199254740990", limits)
  let assert Ok(fraction) = number.parse("0.1e9007199254740991", limits)
  number.compare(positive, fraction) |> should.equal(order.Eq)
}

@target(javascript)
pub fn unsafe_written_or_normalized_exponents_are_refused_test() {
  let limits = number.limits(100, 100, 9_007_199_254_740_991)
  number.parse("100e-9007199254740993", limits)
  |> should.equal(Error(number.ExponentOutOfRange))
  number.parse("0.01e9007199254740993", limits)
  |> should.equal(Error(number.ExponentOutOfRange))
  number.parse("0.1e-9007199254740991", limits)
  |> should.equal(Error(number.ExponentOutOfRange))
  // Comparison uses coefficient length plus exponent, which must be exact too.
  number.parse("12e9007199254740990", limits)
  |> should.equal(Error(number.ExponentOutOfRange))
  number.parse("1e9007199254740991", limits)
  |> should.equal(Error(number.ExponentOutOfRange))
}

@target(erlang)
pub fn written_exponents_beyond_js_range_remain_exact_test() {
  let limits = number.limits(100, 100, 9_007_199_254_740_991)
  let assert Ok(plain) = number.parse("1e-9007199254740991", limits)
  let assert Ok(compensated) = number.parse("100e-9007199254740993", limits)
  number.compare(plain, compensated) |> should.equal(order.Eq)
  let assert Ok(positive) = number.parse("0.01e9007199254740993", limits)
  number.to_string(positive) |> should.equal("1e9007199254740991")
  let assert Ok(magnitude) = number.parse("12e9007199254740990", limits)
  number.to_string(magnitude) |> should.equal("1.2e9007199254740991")
}

/// JavaScript ran out of stack from 10,000 digits, far below the byte limit.
pub fn long_numbers_are_read_exactly_test() {
  let digits = string.repeat("7", 200_000)
  let mantissa = "7." <> string.repeat("7", 199_999)
  use #(token, written) <- list.each([
    #(digits, mantissa <> "e199999"),
    #("0." <> digits, mantissa <> "e-1"),
    #("1e" <> string.repeat("0", 200_000) <> "1", "1e1"),
  ])
  let limits = number.limits(300_000, 300_000, 300_000)
  let assert Ok(exact) = number.parse(token, limits)
  // A plain comparison, so a failure does not print 200,000 digits.
  let same = number.to_string(exact) == written
  assert same
  assert codec.decode_json(codec.number(), token) == Ok(exact)
}

/// The one definition of equal numbers: `==` holds exactly for the same value.
pub fn equal_numbers_have_the_same_value_test() {
  let read = fn(token) {
    let assert Ok(found) = number.parse(token, number.default_limits())
    found
  }
  let long = string.repeat("7", 700)
  let same = [
    #("1.0", "1.00"),
    #("20.0", "2e1"),
    #("-0.0", "0"),
    #("0e5", "0"),
    #("1000000000000000.0", "1e15"),
    #("999999999999999.0", "999999999999999"),
    #(long <> ".0", long),
    #("0." <> long <> "0", "0." <> long),
  ]
  list.each(same, fn(pair) {
    assert read(pair.0) == read(pair.1)
    assert number.compare(read(pair.0), read(pair.1)) == order.Eq
  })
  let different = [
    #(long <> "1", long <> "2"),
    #("0." <> long <> "1", "0." <> long),
    #("9007199254740993", "9007199254740992"),
    #("1", "-1"),
  ]
  list.each(different, fn(pair) {
    assert read(pair.0) != read(pair.1)
    assert number.compare(read(pair.0), read(pair.1)) != order.Eq
  })
  assert number.to_string(read("20.0")) == "2e1"
  assert value.to_string(value.Number(read("20.0"))) == "20"
}
