# Migrating to JSON Blueprint 4.0

JSON Blueprint 4.0 is a breaking release: encoding is total. `codec.encode`
returns a `Value` and `codec.encode_json` a `String`, and every cause of an
encode error has moved to where the codec is defined or to the type of the
value. This guide has three parts: [from 3.x](#from-3x-to-40) for
applications on a 3.x release, [from 2.x](#from-2x-to-30), and
[from 1.x](#from-1x), which maps each removed 1.x function to its codec
replacement. An application on 2.x applies the 3.0 steps, then the 4.0 steps.

The 1.x part compares published 1.7.1 with the current codec API. It does not
claim complete equivalence for every 1.x schema, error path, or numeric
boundary.

## From 3.x to 4.0

Change the dependency range to `>= 4.0.0 and < 5.0.0`, then run `gleam build
--warnings-as-errors` and `gleam test` on every target. The compiler finds
every call site: each change below alters a type. [ADR 0022](adr/0022-make-encoding-total.md)
records why each cause moved where it did.

### 1. Encoding returns a value, not a `Result`

`codec.encode(codec, a) -> Value` and `codec.encode_json(codec, a) -> String`.
`EncodeError`, `encode_failure` and `describe_encode_error` are removed, and
`Reason` loses `UnknownEnumValue`, `UnsafeInteger`, `NonFiniteFloat`,
`NullInsideNullable` and `UnrepresentableNumber`. `DecodeError`, `Reason` and
`describe_decode_error` are otherwise unchanged.

```gleam
// 3.x
let assert Ok(text) = codec.encode_json(user_codec(), user)
case codec.encode(user_codec(), user) {
  Ok(raw) -> send(raw)
  Error(error) -> log(codec.describe_encode_error(error))
}

// 4.0
let text = codec.encode_json(user_codec(), user)
send(codec.encode(user_codec(), user))
```

### 2. `to_json` fails only with `UnrepresentableNumber`

`codec.to_json` is the one encoding operation that can still fail, because a
`gleam/json` value has no form for a number such as `1e400`.

```gleam
// 3.x
codec.to_json(numbers, items)
// -> Error(EncodeError([Index(1)], UnrepresentableNumber(n)))

// 4.0
codec.to_json(numbers, items)
// -> Error(UnrepresentableNumber(path: [Index(1)], number: n))
```

`encode_json` writes such a number; use it when the destination accepts text.

### 3. A codec writes only what it reads back

Every 4.0 codec reads back everything it writes. A value outside a codec's
own invariant is a defect in the program, and encoding it panics with a
message that names the codec and the value, instead of returning an error
(3.x) or writing JSON the codec then refuses to read.

- `codec.int()` reads at most 24 digits and, on JavaScript, only safe
  integers. In 3.x, encoding a longer `Int` returned `ExpectedInt` and an
  unsafe one `UnsafeInteger`; in 4.0 both panic. Use `codec.number()` for
  larger values.
- On JavaScript, `codec.float()` returned `NonFiniteFloat` for `Infinity` or
  `NaN`, which only overflowing arithmetic produces; in 4.0 encoding one
  panics. Erlang raises on that arithmetic before a codec sees it.
- `integer_between` and `number_between` panic when `encode` returns a value
  outside the range (section 4), and `string_enum` when the label function
  gives a label it does not list, or one that reads back as another value
  (section 5).

Code that relied on 3.x returning an error for such a value now validates it
before encoding, or holds it in a type that cannot represent it.

### 4. Ranges map to a type that owns them

`integer_between` and `number_between` take a checked constructor and a reader,
like `try_map`. Decoding checks the range, then calls `decode`; encoding writes
what `encode` returns. Give the range to a type whose only constructor checks
it, so every value of the type is in range.

```gleam
// 3.x: encoding Age 200 returned Error(EncodeError([], IntegerOutsideRange(0, 150)))
codec.integer_between(0, 150)

// 4.0
pub opaque type Age {
  Age(years: Int)
}

pub fn new_age(years: Int) -> Result(Age, String) {
  case years >= 0 && years <= 150 {
    True -> Ok(Age(years))
    False -> Error("an age is from 0 to 150")
  }
}

pub fn years(age: Age) -> Int {
  age.years
}

codec.integer_between(0, 150, decode: new_age, encode: years)
```

`check` reports `RefusedIntegerBound(bound)` or `RefusedNumberBound(bound)`
when `decode` refuses a bound or `encode` does not give it back, so a type
whose range disagrees with the codec's is found where the codec is defined.
A codec that keeps a plain `Int` (`decode: Ok, encode: fn(n) { n }`) lets the
program hold a value outside the range; encoding that value panics.

The typed generator takes the same pair: `codegen.integer_between(min, max,
output_type, refinement)` with `codegen.named_refinement(decode,
"app/age.new_age", encode, "app/age.years")`. The schema generator emits the
type for each range: an opaque `<Name>` with `new_<name>` and `<name>_value`.
Records that held an `Int` or `Number` for a ranged property now hold that
type; build values with `new_<name>`.

### 5. `string_enum` takes a label function

```gleam
// 3.x: a value missing from the list returned Error(EncodeError([], UnknownEnumValue))
codec.string_enum([#("admin", Admin), #("member", Member)])

// 4.0
codec.string_enum([#("admin", Admin), #("member", Member)], fn(role) {
  case role {
    Admin -> "admin"
    Member -> "member"
  }
})
```

Write the function as a `case` over the constructors: Gleam then refuses to
compile one that misses a constructor. `check` reports
`MismatchedEnumLabel(label)` when the function gives a listed value another
label. A constructor left out of the list still has a label from the
function; encoding it panics, because the codec would not read it back as
that constructor. For labels that come from data, map the value to its label:
`codec.string_enum(list.map(ids, fn(id) { #(id, id) }), fn(id) { id })`. Such a
`String` owns no membership, so the program can hold an id outside the list;
decoding refuses one, and encoding one panics.

The typed generator's enum encoder is now a `case` over the listed
constructors with no catch-all, so a generated module whose definition leaves
out a constructor of the type fails to compile.

### 6. `try_map` and `custom` encode totally

`try_map`'s `encode` is `fn(b) -> a`, and `custom`'s is `fn(a) -> Value`.
`try_map` refines decoding only.

```gleam
// 3.x
codec.try_map(codec.string(), decode: new_email, encode: fn(e) { Ok(e.address) }, placeholder: ..)
codec.custom(encode: fn(n) { Ok(value.String(int.to_string(n))) }, ..)

// 4.0
codec.try_map(codec.string(), decode: new_email, encode: fn(e) { e.address }, placeholder: ..)
codec.custom(encode: fn(n) { value.String(int.to_string(n)) }, ..)
```

A 3.x `encode` that refused some values, such as a check across fields, now
belongs in the constructor of the type or in the code that builds the value;
the decode check stays where it was.

### 7. `contract.value_codec` encodes validated values

`contract.value_codec(contract)` is a `Codec(ValidatedValue)`. Decoding
validates as before and returns the `ValidatedValue`; encoding writes it
unchanged. Validate before building what you encode.

```gleam
// 3.x
codec.encode(contract.value_codec(schema), raw)
// -> Error(EncodeError(path, reason)) when raw broke the schema

// 4.0
case contract.validate(schema, raw) {
  Ok(validated) -> Ok(codec.encode(contract.value_codec(schema), validated))
  Error(contract.ValidationError(path, reason)) -> Error(..)
}
```

Read the `Value` back with `contract.value(validated)`. A value validated
against another contract whose schema this one refuses makes encoding panic;
encode it with its own contract's codec.

### 8. A `nullable` inside a `nullable` is a definition mistake

`Some(None)` and `None` of `nullable(nullable(c))` both write `null`, so 3.x
returned `NullInsideNullable` for one of them at encode time. In 4.0
`nullable` around a codec whose JSON can already be `null` (another
`nullable`, `value()`, or a `custom` codec whose schema admits `null`) is the
definition error `NestedNullable`: `check` returns it and first use panics.
Keep absence and `null` apart with `optional_field(name, nullable(c), ..)`,
which is unchanged. The schema generator refuses a nested nullable with
`UnsupportedShape(path, NestedNullable)`.

A `custom` codec with no schema cannot be checked where it is defined; if it
writes `null` inside a `nullable`, encoding panics.

### 9. Generated modules encode without `Result`

Generated `encode_<name>` returns a `Value` and `encode_<name>_json` a
`String`. Regenerate each checked-in module with the 4.0 generator and review
the diff.

### 10. Read a format change with `codec.formats`

Not breaking for code that compiles: `codec.formats`, `codec.format` and
`codec.format_of` are new ([ADR 0023](adr/0023-read-and-write-a-set-of-formats.md)).
A codec that reads a field without writing it,
`optional_field(name, c, get: fn(_) { None })`, drops the field when it writes
a record back. Replace it with a format set over the old and the new format;
the [codec practice guide](CODEC-PRACTICE.md#change-a-format-readers-first)
shows the rollout. Three related changes can reach existing code:

- `DefinitionError` gains `EmptyFormats` and `OverlappingFormats`, and
  `Reason` gains `NoMatchingFormat`; an exhaustive `case` over
  `DefinitionError` needs the new branches.
- `contract.load` accepts an `anyOf` of at least two alternatives that no
  value matches two of, which 3.x refused as `ArbitraryUnion`. An `anyOf`
  whose alternatives can share a value is `InvalidDefinition(path,
  OverlappingFormats(first, second))`.
- `codec.view` returns `OtherSchema` for such a schema, as its evolution
  policy provides.

## From 2.x to 3.0

Change the dependency range to `>= 3.0.0 and < 4.0.0`, then run `gleam build
--warnings-as-errors` and `gleam test` on every target. The steps below are
ordered by how many applications they affect.

### 1. Text decoders refuse nesting deeper than 128 levels

In 2.x, `value.default_limits()` bounded input to 1 MiB and nothing else. In 3.0
it also bounds nesting depth to 128 levels, so a deeper document fails with
`DepthLimitExceeded(128)`. This reaches `value.parse`, `value.parse_bits`,
`codec.decode_json`, `codec.decode_json_with_limits` and `contract.parse`, and the
generated `decode_<name>_json`. The bound protects every recursive walk over a
parsed value, which on JavaScript otherwise exhausts the host stack with a
thrown error.

```gleam
// 2.x: Ok(_) for 129 nested arrays. 3.0: Error(InvalidJson(DepthLimitExceeded(128)))
codec.decode_json(codec.value(), text)

// Deeper data you expect:
let limits = value.default_limits() |> value.with_max_depth(512)
codec.decode_json_with_limits(my_codec, text, limits)

// Text you ship yourself and trust (removes the byte bound as well):
codec.decode_json_with_limits(my_codec, text, value.unlimited())
```

`value.with_max_bytes` and `value.with_max_depth` each change one bound and keep
the other, so `default_limits() |> with_max_bytes(n)` still refuses nesting
beyond 128. Data nested deeper than 128 levels is rare; if yours is not, set the
bound you need.

`value.ParseReason` gains the constructor `DepthLimitExceeded(max: Int)`. An
exhaustive `case` over it needs a new branch (the type already asks for a `_`
branch). `value.is_limit_exceeded` is true for it.

### 2. The 1.x modules are removed

`json/blueprint` and `json/blueprint/schema` no longer exist. An import of
either fails to compile. See [From 1.x](#from-1x) for the replacement of each
function and the wire differences.

### 3. Generated modules lose `decode_<name>_json_native`

The function parsed with `gleam/json` behind a byte check only, so it admitted
deep nesting and repeated keys. Call `decode_<name>_json`, which uses the strict
parser with the default limits and returns `codec.DecodeError` instead of
`json.DecodeError`. Regenerate each checked-in generated module with the 3.0
generator and review the diff.

A generated module no longer imports `gleam/dynamic`. A `named_mapping` whose
output type comes from that module must name one of its functions as a source
reference (for example `"gleam/dynamic.int"`), so the generator derives the
import.

### 4. Schemas with annotation keywords now load

`contract.parse` used to refuse `title`, `default`, `examples`, `deprecated`,
`readOnly`, `writeOnly`, `$comment` and `$id` with `UnsupportedKeyword`. It now
accepts and ignores them, with their meta-schema types checked, and accepts
`description` on union variants, tags and null alternatives. Keywords that
constrain a value (`format`, `pattern`, the content keywords, `$ref`, `$defs`)
are still refused. Code that treated `UnsupportedKeyword("title")` as an
expected failure no longer sees it. A contract loaded from an annotated schema
equals the contract of the same schema without annotations.

### Not breaking

`contract.decoder(codec, for: contract)` is new: it compares a codec with a
contract once and returns a function that decodes many validated values. Loading
nested schemas, validating large enums and unions, and rendering nested JSON text
no longer cost time quadratic in size or breadth. No result changes.

## From 1.x

## Update the dependency

Update the application to JSON Blueprint 4 from Hex and retain the resolved
version in `manifest.toml`:

```sh
gleam add json_blueprint@4
gleam build --warnings-as-errors
gleam test
```

Run every target your application supports. Update each independently resolved
example, adapter, and consumer through Gleam as well. Do not replace a historical
oracle dependency merely to make it match the application dependency.

## The 1.x API is removed

`json/blueprint` (`Decoder`, `FieldDecoder`, `decode0`..`decode9`, `field`,
`optional_field`, the tuple, union and enum helpers, `self_decoder`,
`reuse_decoder`, `decode` and `decode_with_max_bytes`) and
`json/blueprint/schema` are gone in 3.0. They parsed with `gleam/json` behind a
1 MiB byte check only, so they admitted documents nested deeper than the
default depth bound and repeated keys, which every other text decoder refuses,
and they converted each number to a native Int or Float while parsing. The strict
parser keeps each number's exact value until a codec projects it, so
`codec.number()` sees `0.1` exactly, while `codec.float()` still rounds it to
the nearest float. Generated modules lose `decode_<name>_json_native` for the
same reason. Code that still uses either does not compile against 3.0.

| 1.x                                                | Replacement                                                                                                    |
| -------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| `blueprint.decode(using:, from:)`                  | `codec.decode_json(codec, text)`                                                                               |
| `blueprint.decode_with_max_bytes`                  | `codec.decode_json_with_limits(codec, text, value.default_limits() \|> value.with_max_bytes(n))`               |
| `decode1`..`decode9` with `field`                  | `codec.field(name, child, get:)` chained with `use`, finished by `codec.success`                               |
| `optional_field`                                   | `codec.optional_field`; wrap the child in `codec.nullable` to accept `null`                                    |
| `list`, `tuple2`, `map`                            | `codec.list`, `codec.pair`, `codec.map` / `codec.try_map`                                                      |
| `union_type_encoder` / `union_type_decoder`        | `codec.union` with `variant` and `unit_variant`; the envelope changes (below)                                  |
| `enum_type_encoder` / `enum_type_decoder`          | `codec.string_enum` with a label function; the label is no longer wrapped in an object                        |
| `generate_json_schema`, `json/blueprint/schema`    | `codec.schema_json` and `codec.schema`, Draft 2020-12                                                          |
| `get_dynamic_decoder`                              | `codec.decoder(codec)`, a `gleam/dynamic/decode` decoder for data another parser produced                      |
| `self_decoder`, `reuse_decoder` (recursive types)  | No codec form: `value.parse(text, value.default_limits())`, then walk the `Value` with your own function       |
| generated `decode_<name>_json_native`              | generated `decode_<name>_json`                                                                                 |

Recursive data loses its derived schema. Read it from a parsed `Value`, as the
migration example's `parse_category` does: the depth bound then applies before
your function recurses. Data stored in the 1.x union envelope
(`{"type":...,"data":...}`) or enum object (`{"enum":...}`) needs an
application reader or a data migration before a codec reads it.

## Adopt codecs one boundary at a time

A `codec.Codec(a)` describes both native conversion directions and a schema.
Build it with public constructors, use `codec.field` or `codec.optional_field`
with a native getter for each record member, and finish the record with
`codec.success`. Use `codec.decode_json`, `codec.encode_json`, and
`codec.schema_json` at the boundary.

The [compiled migration example](https://github.com/gleam-dream/json_blueprint/blob/main/examples/test/migration_test.gleam)
converts one 1.x `Decoder(Person)` to a `Codec(Person)`. It also exercises
these intentional differences:

| Boundary                   | 1.x API                                                                             | Codec API                                                                                                                       |
| -------------------------- | ----------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| Record members             | Nonempty record decoders ignore unknown members                                     | Built-in record codecs reject unknown members                                                                                   |
| Optional string property   | Missing and `null` both decode to `None`                                            | A plain `optional_field` accepts absence and rejects `null`                                                                     |
| Nullable optional property | Absence and `null` may collapse                                                     | `optional_field` containing `nullable` represents absence, `null`, and a value as `None`, `Some(None)`, and `Some(Some(value))` |
| Payload union              | The encoder emits `{"type":"circle","data":{"radius":2}}` for the example's payload | Its codec emits `{"tag":"circle","value":2}`                                                                                    |
| Enum                       | The encoder emits `{"enum":"high"}`                                                 | A string-enum codec emits `"high"`                                                                                              |

Capture representative stored values and protocol messages before changing a
boundary. Include missing, null, extra, malformed, and recursive cases. Check
both decoding and emitted JSON against those fixtures. If stored data or peers
still use the old form, write an application reader for it or migrate the data
before switching writers. There is no automatic conversion from 1.x decoders to
codecs.

The [optional-field example](https://github.com/gleam-dream/json_blueprint/blob/main/examples/src/examples/optional_fields.gleam)
shows the three-state representation and its encoding behavior.

## Review parser and number policy

`codec.decode_json` admits at most 1 MiB of UTF-8 nested at most 128 levels
deep by default, and rejects repeated object keys. Use
`codec.decode_json_with_limits` with `value.with_max_bytes` or
`value.with_max_depth` to select other bounds, or `value.unlimited()` for
trusted text. There is no value-count or global numeric admission limit; the
byte bound also bounds the number of values. Explicit
`number.parse(token, limits)` still supports caller-selected numeric limits.
On JavaScript, raising those limits cannot bypass exact integer representation:
unrepresentable written or normalized exponents and comparison magnitudes
return `ExponentOutOfRange` rather than silently rounding. Erlang retains exact
arbitrary-size integer arithmetic.

On Erlang/OTP 27 or later, parsing uses OTP's JSON decoder with duplicate
detection and exact numeric hooks. JavaScript uses native `JSON.parse` with
source-text retention for numbers, followed by a scan for decoded duplicate
names and malformed escaped surrogate pairs. Both targets decode built-in codecs
from the native tree; custom Value callbacks convert only their subtree.
`value.parse` still constructs a complete `Value` tree. This is not streaming:
the JavaScript native tree is allocated before duplicate-key rejection.

JavaScript strict parsing requires reviver `context.source` support. The old
portable parser fallback has been removed. Runtimes without this capability
return `UnsupportedRuntime`, not a syntax error or rounded values. This applies
to strict text/byte parsing and codec JSON decoding. See [browser/runtime requirements and executed checks](https://github.com/gleam-dream/json_blueprint/blob/main/docs/BROWSER-SUPPORT.md).

### Diagnostics and object order

Native parsing changes the JavaScript diagnostic contract as well as the Erlang
contract. Do not match native error wording or depend on source-order errors:

- Native syntax, duplicate-key and raw Unicode-scalar failures have
  `Location(0, 0, 0)`, meaning unavailable, rather than precise byte/line/column
  coordinates. Typed field/index paths remain available.
- Malformed syntax and unpaired escaped surrogates return `NativeSyntax`; raw
  unpaired UTF-16 surrogates return `InvalidUnicodeScalar`. They are rejected
  before UTF-8 conversion can replace them. Errors retain no source text.
- A multiply-invalid document may report a different first failure. Native
  syntax validation precedes duplicate scanning and typed callbacks. Deep
  malformed nesting can report syntax rather than exhausted host capacity.
- Erlang objects follow native map order. JavaScript follows `Object.keys`
  order: array-index names precede other names. Rendering parsed Values and
  choosing the first unknown field can therefore differ from source order.
  Array order is unchanged; manually constructed Values retain their order.

The byte bound is checked first. `parse_bits` rejects invalid UTF-8 and a leading
BOM. JavaScript exact decimal exponents and comparison magnitudes must fit its
safe-integer representation. Deep structures or long numeric tokens can exceed
host capacity and return `RuntimeCapacityExceeded`; the byte limit is not a
memory or stack quota. User callback exceptions remain owned by the caller.
Valid surrogate pairs and the literal replacement character remain accepted.

`codec.int()` reads and writes at most 24 digits and requires safe integers
on JavaScript; encoding an `Int` outside that domain panics. `integer_between` retains its separate
bound-derived digit allowance when decoding.
Use `codec.number()` and the exact `Number` operations for values
that must retain mathematical JSON precision. Treat projection into native
`Int` or `Float` as a separate operation that can fail or round. Use
`codec.float()` when binary floating-point conversion is acceptable. The
`gleam/json` and standard dynamic-decoder bridges retain their native parser
and number behavior; they do not inherit strict text-admission guarantees.

See the [larger-input example](https://github.com/gleam-dream/json_blueprint/blob/main/examples/src/examples/larger_inputs.gleam)
for explicit limits. Run large-number fixtures on each intended target.

## Review schemas and runtime contracts

The 1.x Draft-07 schema renderer is removed. Compare a codec's schema with the
schema snapshots you kept from 1.x before publishing it.

Modern codecs render Draft 2020-12 schemas through an opaque `codec.Schema`.
Use `codec.view` and its opaque children to inspect a schema. Runtime contracts
admit only the finite profile of supported shapes; a broader 1.x description
cannot be passed through as an equivalent contract. References, recursive
definitions, and other unsupported forms are refused. Review provider-specific
schema restrictions in the application as well.

`contract.parse` loads schema text with explicit admission limits, and
`contract.validate` checks a `Value`. Decoding a validated value requires a
codec with the same normalized schema. These checks do not certify custom
callback behavior or application authorization. The
[oracle documentation](https://github.com/gleam-dream/json_blueprint/blob/main/docs/ORACLE.md)
states the supported profile and the limits of its independent evidence.

## Keep generation in the build

The package now includes `json/blueprint/codegen` and
`json/blueprint/codegen/schema`. The separate `json_blueprint_codegen` package
was an unpublished checkout package; remove that dependency if you used it.
Keep the same generator imports and depend on `json_blueprint` alone.

Generation returns source. Your build task writes, formats, compiles, and reviews
that source for each target. Regenerate checked-in modules with the 3.0
generator, review the diff, and rerun parity and application tests before
committing the output. The schema generator's attribution header now names
JSON Blueprint. Do not edit generator output by hand to make a drift check pass.

Typed-definition output now registers specialized text encoding and direct
strict decoding on its codec accessor. Ordinary `codec.encode_json` and
`codec.decode_json` therefore use those functions. Strict decoding shares the
runtime parser and its duplicate-key, Unicode, exact-number and byte guarantees;
it no longer constructs an intermediate complete `Value` tree. From 3.0,
`decode_<name>_json` is the only generated text decoder; regenerate checked-in
modules to drop `decode_<name>_json_native`.

Two observable details now align with runtime codecs. The shared generated
Value decoder checks declared fields before unknown or repeated members, including
for existing generated modules. Regenerated codec accessor construction no longer
evaluates mapped placeholders eagerly.
Placeholder mappings run when a placeholder is needed. Strict text duplicates
still fail before typed callbacks. Replay multi-error fixtures and any mapping
callbacks with observable effects; source references must match the supplied
runtime functions. Mappings should be pure: generated schema and known-field
metadata do not replay runtime placeholder introspection. Conversion order is
preserved, but introspection callback counts are not an equivalence guarantee.

Specialization does not expand the typed generator's supported shapes. Exact
`Number` compilation still returns `NativeNumberUnsupported`. Schema-driven
codecs retain exact-number support through ordinary runtime combinators.
Generated schema structures are retained, but schema JSON text is rendered on
demand. Ordinary composition around a generated codec preserves semantics and
direct child decoding; its outer text encoder uses the ordinary Value path.
As before, a typed-generated object codec can be nested as a child, but cannot
finish a `codec.field` or `codec.optional_field` record continuation. Use an
ordinary runtime record builder to extend a record. Replacement equivalence
covers value, text, and schema operations, not record-builder capability.

Schema-driven generation supports a narrower closed-object subset than runtime
contracts. Admitting a schema as a contract does not guarantee generation support.

The [generation consumer](https://github.com/gleam-dream/json_blueprint/blob/main/examples/codegen/README.md)
shows a separate build task, generated records, application policy, and
production compilation. Generation does not create new native types at
application runtime.
