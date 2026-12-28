# Migrating to JSON Blueprint 4.0

This page also describes the next major version, which is not released yet. To
migrate to version 4, read
[the guide of 4.0.0](https://github.com/gleam-dream/json_blueprint/blob/v4.0.0/docs/MIGRATION.md).

JSON Blueprint 4.0 is a breaking release. Encoding still returns a `Result`, as
in 3.x; the breaks are a few definition mistakes that 4.0 refuses where a codec
is defined instead of when a value reaches them, and `contract.value_codec`,
which now encodes validated values. This guide has three parts:
[from 3.x](#from-3x-to-40) for applications on a 3.x release,
[from 2.x](#from-2x-to-30), and [from 1.x](#from-1x), which maps each removed
1.x function to its codec replacement. An application on 2.x applies the 3.0
steps, then the 4.0 steps.

The 1.x part compares published 1.7.1 with the current codec API. It does not
claim complete equivalence for every 1.x schema, error path, or numeric
boundary.

## From 4.x to the next major version

Not released yet. The compiler finds the changes in sections 1 to 4, 7, 9 and
10, except for a type that contains itself, for a codec made from loaded data, and
for code in comments and documentation. It does not find those in sections 5, 6
and 8.

Every version range that ends in `< 5.0.0` must be widened to accept the
release. Libraries that depend on this package come first and applications
after them: `llm_wire` is released before the `extractor` application of
Oversight can upgrade, because both must agree on one version.

### 1. Records open with `record` and end with `build`

A field now hands over a reader instead of the decoded value, and `build`
makes the record. Field lines stay as they are:

```gleam
// 4.x
pub fn user_codec() -> Codec(User) {
  use name <- codec.field("name", codec.string(), get: fn(u) { u.name })
  use age <- codec.field("age", codec.int(), get: fn(u) { u.age })
  codec.success(User(name:, age:))
}

// next
pub fn user_codec() -> Codec(User) {
  use <- codec.record
  use name <- codec.field("name", codec.string(), get: fn(u) { u.name })
  use age <- codec.field("age", codec.int(), get: fn(u) { u.age })
  codec.build(fn(row) { User(name: name(row), age: age(row)) })
}
```

The JSON does not change. The errors and their paths do not change either, with
the two exceptions under
[a check of one field against another](#a-check-of-one-field-against-another)
and the one under
[a shape chosen by a decoded value](#a-shape-chosen-by-a-decoded-value).

In 4.x a later field could be built from an earlier value, such as
`codec.integer_between(0, max)`. The published schema then described the
values the library made up and not the document, so it could refuse a document that the codec
reads. That code no longer compiles.

In every case below, a name that held a value now holds a function that reads
the value from `row`. The examples of the new form are compiled in
[`migration_from_4_test.gleam`](../examples/test/migration_from_4_test.gleam).

#### Required fields, optional fields and records inside records

```gleam
// 4.x
pub fn order_codec() -> Codec(Order) {
  let line = {
    use sku <- codec.field("sku", codec.string(), get: fn(l: Line) { l.sku })
    use count <- codec.field("count", codec.int(), get: fn(l: Line) { l.count })
    codec.success(Line(sku:, count:))
  }
  use id <- codec.field("id", codec.string(), get: fn(o) { o.id })
  use note <- codec.optional_field("note", codec.string(), get: fn(o) { o.note })
  use lines <- codec.field("lines", codec.list(line), get: fn(o) { o.lines })
  codec.success(Order(id:, note:, lines:))
}

// next
pub fn order_codec() -> Codec(Order) {
  let line = {
    use <- codec.record
    use sku <- codec.field("sku", codec.string(), get: fn(l: Line) { l.sku })
    use count <- codec.field("count", codec.int(), get: fn(l: Line) { l.count })
    codec.build(fn(row) { Line(sku: sku(row), count: count(row)) })
  }
  use <- codec.record
  use id <- codec.field("id", codec.string(), get: fn(o) { o.id })
  use note <- codec.optional_field("note", codec.string(), get: fn(o) { o.note })
  use lines <- codec.field("lines", codec.list(line), get: fn(o) { o.lines })
  codec.build(fn(row) { Order(id: id(row), note: note(row), lines: lines(row)) })
}
```

`note(row)` is an `Option`, as `note` was.

#### A value made between two fields

A `let`, a pattern, a call or an assertion between two fields saw decoded
values. Move it into `build`:

```gleam
// 4.x
pub fn label_codec() -> Codec(Label) {
  use name <- codec.field("name", codec.string(), get: fn(l) { l.name })
  let shown = string.uppercase(name)
  use size <- codec.field("size", codec.int(), get: fn(l) { l.size })
  codec.success(Label(name:, shown:, size:))
}

// next
pub fn label_codec() -> Codec(Label) {
  use <- codec.record
  use name <- codec.field("name", codec.string(), get: fn(l) { l.name })
  use size <- codec.field("size", codec.int(), get: fn(l) { l.size })
  codec.build(fn(row) {
    let name = name(row)
    Label(name:, shown: string.uppercase(name), size: size(row))
  })
}
```

#### A function that adds a field

```gleam
// 4.x
fn text(
  name: String,
  get get: fn(r) -> String,
  then next: fn(String) -> Codec(r),
) -> Codec(r) {
  use found <- codec.field(name, codec.string(), get:)
  next(string.trim(found))
}

// next
fn text(
  name: String,
  get get: fn(r) -> String,
  then next: fn(fn(codec.Row(r)) -> String) -> codec.Record(r),
) -> codec.Record(r) {
  use found <- codec.field(name, codec.string(), get:)
  next(fn(row) { string.trim(found(row)) })
}
```

Calls to `text` stay as they are, inside a record.

#### A record without fields

```gleam
// 4.x
codec.success(Nil)

// next
codec.record(fn() { codec.build(fn(_) { Nil }) })
```

#### A check of one field against another

Move it out of the field's codec into `codec.verify`, which names the field it
reports at:

```gleam
// 4.x
pub fn basket_codec() -> Codec(Basket) {
  use items <- codec.field("items", codec.list(codec.int()), get: fn(b) {
    b.items
  })
  use total <- codec.field("total", total_of(items), get: fn(b) { b.total })
  codec.success(Basket(items:, total:))
}

// next
pub fn basket_codec() -> Codec(Basket) {
  use <- codec.record
  use items <- codec.field("items", codec.list(codec.int()), get: fn(b) {
    b.items
  })
  use total <- codec.field("total", codec.int(), get: fn(b) { b.total })
  codec.build(fn(row) { Basket(items: items(row), total: total(row)) })
  |> codec.verify(at: "total", check: total_matches)
}
```

`total_matches` takes the whole `Basket` and returns `Result(Nil, String)`.
The check now runs after all fields, so a wrong later field or an unknown field
is reported before it. It always runs on encoding too, before any field is
encoded.

When the finished value does not hold the field that the check needs, such as a
format name beside a list of messages, build a pair, verify the pair and map it.
On encoding, derive the name from the value:

```gleam
codec.map(stored, decode: fn(pair) { pair.1 }, encode: fn(messages) {
  #(format_name(messages), messages)
})
```

If the name cannot be derived from the value, keep it in the value.

#### A value that two fields make, and that a function can refuse

`codec.map` cannot fail. Build a pair, name the field of the error with
`verify`, and make the value with `try_map`:

```gleam
// 4.x
use currency <- codec.field("currency", codec.string(), get: fn(m) { m.currency })
use money <- codec.field("cents", cents_of(currency), get: fn(m) { m })
codec.success(money)

// next
pub fn money_codec() -> Codec(Money) {
  codec.record(fn() {
    use currency <- codec.field("currency", codec.string(), get: fn(pair) {
      let #(currency, _) = pair
      currency
    })
    use cents <- codec.field("cents", codec.int(), get: fn(pair) {
      let #(_, cents) = pair
      cents
    })
    codec.build(fn(row) { #(currency(row), cents(row)) })
    |> codec.verify(at: "cents", check: fn(pair) {
      money(pair.0, pair.1) |> result.replace(Nil)
    })
  })
  |> codec.try_map(
    decode: fn(pair) { money(pair.0, pair.1) },
    encode: fn(money: Money) { Ok(#(money.currency, money.cents)) },
  )
}
```

`money` returns `Result(Money, String)`. It runs twice, on decoding and on
encoding. Without `verify` the codec reads the same documents, and the error has
the path of the record.

#### A shape chosen by a decoded value

A field such as `kind` decided in 4.x which fields came next. To keep the JSON,
write one record for each kind, whose `kind` has one label, and join them with
`codec.formats`:

```gleam
// 4.x, for {"kind":"card","number":"4"} and {"kind":"cash","amount":5}
use kind <- codec.field("kind", codec.string(), get: kind_of)
case kind {
  "card" -> ..
  _ -> ..
}

// next
pub fn payment_codec() -> Codec(Payment) {
  codec.formats({
    use card <- codec.format(card_codec(), Card)
    use cash <- codec.format(cash_codec(), Cash)
    codec.format_of(fn(payment) {
      case payment {
        Card(number:) -> card(number)
        Cash(amount:) -> cash(amount)
      }
    })
  })
}

fn card_codec() -> Codec(String) {
  use <- codec.record
  use _ <- codec.field("kind", only("card"), get: fn(_) { Nil })
  use number <- codec.field("number", codec.string(), get: fn(n) { n })
  codec.build(fn(row) { number(row) })
}

fn only(kind: String) -> Codec(Nil) {
  codec.string_enum([#(kind, Nil)])
}
```

`cash_codec` is written like `card_codec`. A document that fits no kind fails
with `NoMatchingFormat`, which holds the failure of each kind. The 4.x code above
read an unknown kind through its `_` branch: `{"kind":"cheque","amount":5}` was
accepted as cash and written back with `"kind":"cash"`. Now it is refused.

`codec.union` changes the JSON: `{"kind":"card","number":"4"}` becomes
`{"tag":"card","value":{"number":"4"}}`, and documents in the old form are
refused. Use it only when no document in the old form is stored or sent.

If the shape is truly free, `codec.custom` without a schema says so. A `case`
over a parameter of the function stays: end each branch in `build`.

#### Fields made from a list

In 4.x a function that called itself passed the values on. Collect the readers
and use them in `build`. Compare the length before encoding: each field reads
its own place in the list, so a value too many would be left out and a missing
one written as `0`. The names must differ from each other: check names loaded as
data before you build the codec, because a repeated one panics.

```gleam
fn answers_codec(names: List(String)) -> Codec(List(Int)) {
  codec.record(fn() { answers(names, 0, []) })
  |> codec.try_map(
    decode: Ok,
    encode: fn(values) {
      case list.length(values) == list.length(names) {
        True -> Ok(values)
        False -> Error("needs one answer for each name")
      }
    },
  )
}

fn answers(
  names: List(String),
  index: Int,
  readers: List(fn(codec.Row(List(Int))) -> Int),
) -> codec.Record(List(Int)) {
  case names {
    [] ->
      codec.build(fn(row) {
        list.reverse(readers) |> list.map(fn(read) { read(row) })
      })
    [name, ..rest] -> {
      use answer <- codec.field(name, codec.int(), get: at(_, index))
      answers(rest, index + 1, [answer, ..readers])
    }
  }
}

fn at(values: List(Int), index: Int) -> Int {
  case list.drop(values, index) {
    [value, ..] -> value
    [] -> 0
  }
}
```

#### The block must be pure

The whole record block runs once for each use of the codec, and no longer once
for each field with its value. Make a run-time enum or a format set before
`use <- codec.record`, or it is made again on each use. In a function given to
`codec.recursive`, take it as a parameter: that function runs for each value.

#### A type that contains itself

A record whose field used the record's own codec worked in 4.x when another
field came first. It now stops the program at the codec's first use, with a
message that names the cure, `codec.recursive`:

```gleam
use children <- codec.field(
  "children",
  codec.list(codec.recursive(category_codec)),
  get: fn(c) { c.children },
)
```

Such a codec has no schema: `codec.schema` returns `UnknownSchema`.

#### Modules generated from a JSON Schema

The generator that wrote them is removed; see
[section 10](#10-the-generator-of-types-from-a-schema-is-removed).

`DefinitionError` loses `NotARecord`, which can no longer be written, and gains
`CheckAtNoField`.

### 2. A wrong definition stops where it is made

An enum with a repeated label or value, or with no labels, reversed bounds or,
on JavaScript, unsafe integer bounds, a union without variants or with a repeated tag, a wrong format set, and a
`nullable` around a codec that can be `null` now panic in the call that makes
them. In 4.x they panicked at the first use that reached them, so a mistake
could stay hidden behind an empty list or an absent field.

`codec.check` is removed.

- **For labels or bounds loaded as data**, use the function that returns the
  mistake:

  ```gleam
  // 4.x
  codec.string_enum(labels) |> codec.check

  // next
  codec.try_string_enum(labels)
  ```

  `try_integer_between` and `try_number_between` do the same for bounds.
  `try_nullable` and `try_formats` do the same for a codec made from loaded
  data, such as `contract.value_codec` of a loaded contract. Look at every
  `string_enum`, bound, `nullable` and `formats` whose arguments are not written
  in the source. The compiler does not find them, and a mistake in them now
  stops the program where the codec is made.
- **For field names or union tags loaded as data**, check the names for repeats
  before you build the codec. No function returns this mistake.
- **To find a mistake in the source**, ask for the schema in a test:
  `codec.schema(user_codec())`. A record's block runs only when the codec is
  used, so a repeated field name, or a wrong enum inside the block, stops the
  program at the first use of the record. `schema` reads the whole codec, also
  past a part without a schema and inside `codec.recursive`. It opens at most 128
  functions given to `codec.recursive`, the nearest first, so a mistake behind
  more than that is not found. On JavaScript, `codec.recursive(fn() { .. })`
  makes another function at each opening, and a few such fields use up the limit.
  Give `codec.recursive` a named function, or one closure made once.

What a caller sees at each call. "Stops" is a panic whose message begins with
`json_blueprint: invalid codec definition:` and names the mistake. For a repeated
field name or a check at no field, it also names the record's fields. It is never
an error value.

| Call | A record with a mistake inside | A sound codec that holds `codec.recursive` |
| --- | --- | --- |
| Making the codec, or a `list` of it | Nothing | Nothing |
| `decode_json`, text that is not JSON or is over the limits | `Error(DecodeError)`; the record is not opened | The same |
| `decode_json`, any other document, and `decode` | Stops, also when the document is wrong | The value or `Error(DecodeError)` |
| `encode`, `encode_json` | Stops, also when the value is wrong | The JSON value or its text, or `Error(EncodeError)` |
| `schema`, `schema_json`, `contract.from_codec` | Stops | `Error(UnknownSchema)` |

A mistake inside a union variant's record, or inside `codec.recursive`, waits
until a value reaches it or somebody asks for the schema. For a type that
contains itself, `schema` still stops at a mistake inside, within the limit
above. Otherwise it answers `Error(UnknownSchema)`.

**For a library that takes a codec to define a tool:** ask for the schema when
the tool is defined. `Error(UnknownSchema)` is an answer to handle: the codec
converts values but cannot describe them, so refuse the tool with your own
error. A stop at that point is a mistake in the program's source, found before
any call. A tool whose labels come from data does not stop there if its author
used `codec.try_string_enum`.

A `codec.custom` without a schema, or a `codec.recursive`, that writes `null`
inside a `nullable` is not found there. Encoding it still returns
`NullInsideNullable`.

In the generator, `codegen.string_enum` returns `InvalidDefinition` itself.
Reversed bounds, a repeated property name and a doubled `nullable` panic where
they are written, where `codegen.compile` returned `InvalidDefinition` before.

### 3. Generated modules have no fingerprint

`codegen.GeneratedModule` holds `path` and `content` only, and a regenerated
module no longer has the `generated_fingerprint` constant.

```gleam
// 4.x
let assert Ok(codegen.GeneratedModule(path:, content:, fingerprint: _)) = ..

// next
let assert Ok(codegen.GeneratedModule(path:, content:)) = ..
```

Regenerate each committed module and format it once when you upgrade. Without
this the constant is still in the committed text, and a comparison of texts
fails.

A test that compared fingerprints, such as `generated_codec_test` in the
`extractor` application of Oversight, now compares texts. The generator's raw
output is not formatted, so it never equals the committed file: the generated
side must go through `gleam format` first. Copy
[`check-generated.sh`](../examples/codegen/check-generated.sh), which does this
and leaves the committed files as they were, and run it with your own generator
module and files:

```sh
sh check-generated.sh generate_codecs src/extractor/generated/document_job_codec.gleam
```

It also finds an edit to the committed file, which the fingerprint missed. If the application used `gleam_crypto` only through this package, add it
to its own `gleam.toml`.

### 4. Errors that were never returned are removed

Delete the branches that name them:

| Type | Removed variants |
| --- | --- |
| `value.ParseError` | `UnexpectedCharacter`, `UnexpectedEndOfInput`, `UnterminatedString`, `InvalidEscape`, `InvalidUnicodeEscape`, `TrailingContent`; malformed text is `NativeSyntax` |
| `contract.MalformedReason` | `MissingKeyword`, `UndeclaredRequiredName`, `IncompleteIntegerRange`, `IncompleteNumberRange`, `ExpectedObjectSchema`, `ExpectedClosedTag`; an absent keyword is `UnsupportedDocument` |
| `number.FloatProjectionError` | `InvalidFloatCandidate` |
| `codegen.CompileError` | `DuplicateSchemaAccessor`, `UnknownSchema`, `UnsupportedSchemaConstructor` |

### 5. Contracts load and describe some schemas differently

- `null` beside a schema that already accepts `null` loads as that schema
  alone. `anyOf [null, {}]` is the schema of `codec.value()`.
- In a document with several mistakes, a different one may be reported.
- Error messages escape quotes, backslashes and control characters in names.

### 6. Format sets are checked in full

`codec.formats` now refuses two sets it used to accept in part. Both panic in
the call to `codec.formats`:

- A set in which one format has its own definition mistake. Before, `check`
  failed but documents in the other formats were still read and written.
- A set with a `custom` format that has no schema, when two of the *other*
  formats overlap. Before, one such format switched the whole check off.

The check runs once, when the set is built. Keep the codec instead of building
it for each conversion, also when the set is one variant of a union, and build
it before `use <- codec.record`.

### 7. A codec holds no value of its own

`try_map` and `custom` lose their last argument, and `codec.placeholder` is
gone:

```gleam
// 4.x
codec.try_map(codec.string(), decode: date, encode: Ok, placeholder: "1970-01-01")

// next
codec.try_map(codec.string(), decode: date, encode: Ok)
```

`codec.decoder` is removed with it, because a `gleam/dynamic/decode` decoder
needs a value of the type also when it fails. Decode the text with the codec
itself:

```gleam
// 4.x
json.parse(text, codec.decoder(user_codec()))

// next
codec.decode_json(user_codec(), text)
```

`decode_json` refuses a repeated key, a text over 1 MiB and more than 128
levels, which `json.parse` accepts. For text that your own program stored, pass
other bounds: `codec.decode_json_with_limits(codec, text, value.unlimited())`.

A library that takes a `Decoder` and nothing else still gets one. The caller,
who knows the type, chooses the value of a failure:

```gleam
pub fn user_decoder() -> decode.Decoder(User) {
  use raw <- decode.then(value.decoder())
  case codec.decode(user_codec(), raw) {
    Ok(user) -> decode.success(user)
    Error(error) ->
      decode.failure(nobody, codec.describe_decode_error(error))
  }
}
```

`contract.decode`, `contract.decoder` and the reason `ContractMismatch` are
removed. Decode the validated value with the codec, which applies its own rules:

```gleam
// 4.x
contract.decode(input_codec, validated)

// next
codec.decode(input_codec, contract.value(validated))
```

Both give the same result when the contract was made from that codec. When it
was not and the schemas must be equal, compare them once with
`contract.same_schema`.

A union that contains itself may now list that variant first.

Regenerate each committed generated module. A module written by 4.x does not
compile: the generator no longer writes a placeholder, and the functions that
read fields take a `generated.Fields`. When the generator is in the same
package, it cannot run until the old module compiles, so change that first:

```sh
sed -i.bak -e 's/fields: List(#(String, value.Value))/fields: generated.Fields/' -e '/^    placeholder: /,/^  )$/{/^  )$/!d;}' src/extractor/generated/document_job_codec.gleam
```

### 8. `try_map` does not write what it would not read

Encoding runs `decode` on what `encode` returned, and fails with its message.
In 4.x a codec with `encode: Ok` wrote a value that its own `decode` refused,
and the error showed when the text was read:

```gleam
let day = codec.try_map(codec.string(), decode: date, encode: Ok)

codec.encode_json(day, "banana")
// 4.x: Ok("\"banana\"")
// next: Error(EncodeError([], Custom("not a date")))
```

- A check given to both `decode` and `encode` can be removed from `encode`.
- The message of `decode` can now also come from encoding. Keep the value out of
  it when it can hold private data.
- The check costs its own time once more on each write. For a costly check over
  a type that already proves it, such as an opaque type over a large text, write
  the codec with `codec.custom`, which has no check.
- A codec that only writes, with a `decode` that always fails, now writes
  nothing. Use `codec.custom`.

### 9. A parse error is one value

`value.Location` and `value.ParseReason` are gone. Every error but one had the
location `Location(0, 0, 0)` or that of the first byte, so only `InvalidUtf8`
keeps a position, in its own fields:

```gleam
// 4.x
Error(value.ParseError(location, value.InvalidUtf8)) -> location.line
Error(value.ParseError(_, value.ByteLimitExceeded(max))) -> max

// next
Error(value.InvalidUtf8(line:, ..)) -> line
Error(value.ByteLimitExceeded(max)) -> max
```

`describe_parse_error` no longer says `at line 1, column 1` for a text over the
byte limit.

### 10. The generator of types from a schema is removed

`json/blueprint/codegen/schema` is gone. The generator for a type that you
already have, `json/blueprint/codegen`, stays.

A module that it wrote is ordinary codec source and needs nothing from the
generator. Keep the module as your own code:

1. Delete the build task that calls `schema.compile`.
2. Change its records to `codec.record` and `codec.build`, as in
   [section 1](#1-records-open-with-record-and-end-with-build). The JSON does
   not change.
3. If you keep the schema file, compare it with the codec in a test:

```gleam
pub fn order_codec_matches_the_schema_test() {
  let assert Ok(published) = contract.parse(schema_text, value.default_limits())
  let assert Ok(ours) = contract.from_codec(order.order_codec())
  assert contract.same_schema(published, ours)
}
```

The test fails when the schema file changes in a way that the codec does not
follow. `contract.same_schema` ignores descriptions and the order of
properties.

### Not changed: numbers keep their value, not their spelling

A number that `value.parse` or `codec.decode_json` reads into a `Value` or a
`number.Number` has the same value when it is written again, however long it is.
Its spelling can change: `20.0` comes back as `20`. Compare two
`number.Number` values, or `Value`s without objects, with `==`: `1.0` equals
`1.00`, and long numbers are compared to the last digit. Between `Value`s with
objects, `==` also compares the order of the members, which `value.parse` does
not promise.

## From 3.x to 4.0

Change the dependency range to `>= 4.0.0 and < 5.0.0`, then run `gleam build
--warnings-as-errors` and `gleam test` on every target. The compiler finds the
changes in sections 1 and 3; the tests find those in sections 2 and 4.
[ADR 0024](adr/0024-keep-encoding-fallible.md) records why encoding stays
fallible and which checks moved to where a codec is defined.

### 1. `contract.value_codec` encodes validated values

`contract.value_codec(contract)` is a `Codec(ValidatedValue)`. Decoding
validates as before and returns the `ValidatedValue`; encoding writes a value
validated against this contract, or one of the same structure, unchanged and
without a second pass. Validate before building what you encode, and read the
`Value` back with `contract.value(validated)`.

```gleam
// 3.x
codec.encode(contract.value_codec(schema), raw)
// -> Error(EncodeError(path, reason)) when raw broke the schema

// 4.0
case contract.validate(schema, raw) {
  Ok(validated) -> codec.encode(contract.value_codec(schema), validated)
  Error(contract.ValidationError(path, reason)) ->
    Error(codec.EncodeError(path, reason))
}
```

A value validated against a contract of another schema is validated again
against this one, and a refusal is an `EncodeError` with the first path and
reason, as 3.x returned for every value.

### 2. A `nullable` around a codec that can write `null` is a definition mistake

`Some(None)` and `None` of `nullable(nullable(c))` both write `null`, so 3.x
accepted the codec and returned `NullInsideNullable` when a value encoded
`Some(None)`. In 4.0 `nullable` around a codec whose JSON can already be `null`
(another `nullable`, `value()`, a format set with a nullable format, or a
`custom` codec whose schema admits `null`) is the definition error
`NestedNullable`: `check` returns it and first use panics, like every other
definition mistake. Keep absence and `null` apart with
`optional_field(name, nullable(c), ..)`, which is unchanged. The schema
generator of 4.0.0 refuses a nested nullable with `UnsupportedShape(path,
NestedNullable)`; later versions read one in a document as the inner nullable.

A `custom` codec with no schema cannot be checked where it is defined; if it
writes `null` inside a `nullable`, encoding still returns `NullInsideNullable`.

### 3. `DefinitionError` and `UnsupportedKind` gain variants

`codec.DefinitionError` gains `NestedNullable`, `EmptyFormats` and
`OverlappingFormats(first, second)`, and `codegen/schema.UnsupportedKind` gains
`NestedNullable`. An exhaustive `case` over either needs the new branches.

### 4. Generated enum encoders match every constructor

A generated enum encoder is a `case` over the listed constructors with no
catch-all. In 3.x a definition that left out a constructor generated a
catch-all that returned `UnknownEnumValue` when a value reached it; in 4.0 the
generated module does not compile until the definition lists every
constructor. Regenerate each checked-in module with the 4.0 generator and
review the diff.

### Not breaking

- `codec.formats`, `codec.format` and `codec.format_of` read and write a set of
  formats ([ADR 0023](adr/0023-read-and-write-a-set-of-formats.md)). A codec
  that reads a field without writing it,
  `optional_field(name, c, get: fn(_) { None })`, drops the field when it writes
  a record back. Replace it with a format set over the old and the new format;
  the [codec practice guide](CODEC-PRACTICE.md#change-a-format-readers-first)
  shows the rollout. `Reason` gains `NoMatchingFormat`, which its
  documentation allows in a minor release. `contract.load` accepts an `anyOf`
  of at least two alternatives that no value matches two of, which 3.x refused
  as `ArbitraryUnion`; an `anyOf` whose alternatives can share a value is
  `InvalidDefinition(path, OverlappingFormats(first, second))`. `codec.view`
  returns `OtherSchema` for such a schema, as its evolution policy provides.
- `codec.int()` reads and writes integers of up to 800 digits, counting the
  exponent, where 3.x stopped at 24. On Erlang, an `Int` of 25 to 800 digits
  that 3.x refused to encode with `ExpectedInt` now encodes, and a document
  holding one now decodes. JavaScript is unchanged.
- No encode error or its description holds the value it refused.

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

Loading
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

The rest of this part names the replacements of the next major version. Version
4 has no `codec.record`, `codec.build` and `codec.recursive`; for version 4, read
[the guide of 4.0.0](https://github.com/gleam-dream/json_blueprint/blob/v4.0.0/docs/MIGRATION.md#from-1x).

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
| `decode1`..`decode9` with `field`                  | `codec.field(name, child, get:)` chained with `use` between `codec.record` and `codec.build`                   |
| `optional_field`                                   | `codec.optional_field`; wrap the child in `codec.nullable` to accept `null`                                    |
| `list`, `tuple2`, `map`                            | `codec.list`, `codec.pair`, `codec.map` / `codec.try_map`                                                      |
| `union_type_encoder` / `union_type_decoder`        | `codec.union` with `variant` and `unit_variant`; the envelope changes (below)                                  |
| `enum_type_encoder` / `enum_type_decoder`          | `codec.string_enum`; the label is no longer wrapped in an object                                               |
| `generate_json_schema`, `json/blueprint/schema`    | `codec.schema_json` and `codec.schema`, Draft 2020-12                                                          |
| `get_dynamic_decoder`                              | `value.decoder()` and `codec.decode`, for data another parser produced                                         |
| `self_decoder`, `reuse_decoder` (recursive types)  | `codec.recursive` around the inner codec                                                                       |
| generated `decode_<name>_json_native`              | generated `decode_<name>_json`                                                                                 |

Recursive data loses its derived schema: a codec that holds a
`codec.recursive`, such as the migration example's `category_codec`, has none.
The parser's depth bound applies before the codec reads the document. Data stored in the 1.x union envelope
(`{"type":...,"data":...}`) or enum object (`{"enum":...}`) needs an
application reader or a data migration before a codec reads it.

## Adopt codecs one boundary at a time

A `codec.Codec(a)` describes both native conversion directions and a schema.
Build it with public constructors: open a record with `codec.record`, use
`codec.field` or `codec.optional_field` with a native getter for each member,
and finish with `codec.build`. Use `codec.decode_json`, `codec.encode_json`, and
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

- Native syntax, duplicate-key and raw Unicode-scalar failures have no byte,
  line or column. Typed field/index paths remain available.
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

`codec.int()` reads and writes at most 800 digits, counting the exponent, and
requires safe integers on JavaScript; encoding an `Int` outside that domain
returns `ExpectedInt` or `UnsafeInteger`. `integer_between` retains its separate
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

The package now includes `json/blueprint/codegen`. The separate
`json_blueprint_codegen` package was an unpublished checkout package; remove
that dependency if you used it. Keep the same generator import and depend on
`json_blueprint` alone.

Generation returns source. Your build task writes, formats, compiles, and reviews
that source for each target. Regenerate checked-in modules with the 3.0
generator, review the diff, and rerun parity and application tests before
committing the output. Do not edit generator output by hand to make a drift
check pass.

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
evaluates mapped placeholders eagerly. Strict text duplicates still fail
before typed callbacks. Replay multi-error fixtures and any mapping
callbacks with observable effects; source references must match the supplied
runtime functions. Mappings should be pure: generated schema and known-field
metadata do not replay runtime placeholder introspection. Conversion order is
preserved, but introspection callback counts are not an equivalence guarantee.

Specialization does not expand the typed generator's supported shapes. Exact
`Number` compilation still returns `NativeNumberUnsupported`.
Generated schema structures are retained, but schema JSON text is rendered on
demand. Ordinary composition around a generated codec preserves semantics and
direct child decoding; its outer text encoder uses the ordinary Value path.
As before, a typed-generated object codec can be nested as a child, but cannot
add fields to another record. Use an ordinary record codec to extend a
record. Replacement equivalence
covers value, text, and schema operations, not record-builder capability.

The [generation consumer](https://github.com/gleam-dream/json_blueprint/blob/main/examples/codegen/README.md)
shows a generation task, a check of the committed module, and production
compilation. Generation does not create new native types at
application runtime.
