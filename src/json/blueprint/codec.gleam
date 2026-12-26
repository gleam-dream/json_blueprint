//// Bidirectional JSON codecs: one `Codec(a)` encodes a Gleam value, decodes
//// JSON text, and describes the JSON as a Draft 2020-12 schema.
////
//// Describe a record once with `record`, `field`, `optional_field` and
//// `build`, then use it in both directions:
////
//// ```gleam
//// import gleam/option.{type Option}
//// import json/blueprint/codec.{type Codec}
////
//// pub type Role {
////   Admin
////   Member
//// }
////
//// pub type User {
////   User(name: String, age: Int, email: Option(String), role: Role)
//// }
////
//// pub fn user_codec() -> Codec(User) {
////   use <- codec.record
////   use name <- codec.field("name", codec.string(), get: fn(u) { u.name })
////   use age <- codec.field("age", codec.integer_between(0, 150), get: fn(u) {
////     u.age
////   })
////   use email <- codec.optional_field("email", codec.string(), get: fn(u) {
////     u.email
////   })
////   use role <- codec.field(
////     "role",
////     codec.string_enum([#("admin", Admin), #("member", Member)]),
////     get: fn(u) { u.role },
////   )
////   codec.build(fn(row) {
////     User(name: name(row), age: age(row), email: email(row), role: role(row))
////   })
//// }
////
//// pub fn example() -> Result(String, String) {
////   let text = "{\"name\":\"Ada\",\"age\":36,\"role\":\"admin\"}"
////   case codec.decode_json(user_codec(), text) {
////     Error(error) -> Error(codec.describe_decode_error(error))
////     Ok(user) -> {
////       let assert Ok(text) = codec.encode_json(user_codec(), user)
////       Ok(text)
////     }
////   }
//// }
//// ```
////
//// Each field hands over a reader, and `build` makes the value: `name(row)`
//// is the decoded name. A field never sees another field's value, so the
//// schema is the shape that is enforced, whatever the document holds. Check
//// one field against another with `verify`. Each getter is passed with its
//// `get:` label and needs no type annotation: the rest of the `use` block,
//// which ends in `build`, is checked first and fixes the record type. The
//// block runs again on each use, so keep it pure.
////
//// Sending a codec, or a value that holds one, to another BEAM process
//// copies it without sharing. Each combinator holds each of its inputs once,
//// so the copy costs about the codec's own size: a child codec or a large
//// value captured by a later field is copied once, and a run-time enum label
//// costs its own data once. Before 2.2.0 a continuation was copied once per
//// callback that held it; the codec practice guide,
//// `docs/CODEC-PRACTICE.md` in the repository, gives the rules for code that
//// must still run on 2.1.x.
////
//// Objects are closed: an unknown field fails to decode. `optional_field`
//// omits the field for `None`; wrap the inner codec in `nullable` to also
//// accept `null`. `union` with `variant` and `unit_variant` describes a sum
//// type as `{"tag": ..., "value": ...}`. `formats` reads several formats of
//// one value and writes each value back in the format it was read in, so a
//// format can change readers first while records stay closed. `map` and `try_map` convert to your
//// own types, `custom` builds a codec from functions, and `value` passes any
//// JSON through as a `Value`. `placeholder` gives a generic wrapper the
//// value a codec describes itself with. `recursive` is for a type that
//// contains itself, such as a tree.
////
//// `decode_json` applies `value.default_limits()`, a 1 MiB byte bound and a
//// nesting-depth bound of 128, and rejects duplicate keys.
//// `decode_json_with_limits` takes other bounds. Both targets decode
//// built-in codecs directly from the native parse tree; custom codecs and
//// `value()` materialize their requested `Value` subtree. JavaScript uses
//// JSON.parse with exact source retention and strict duplicate/Unicode checks.
//// `to_json` and `decoder` bridge to `gleam/json` and
//// `gleam/dynamic/decode`.
////
//// A definition written wrongly, such as a field named twice or an enum label
//// repeated, panics with a message naming the field or label in the call that
//// makes it. A record is the exception: its block runs when the codec is
//// used, so a mistake inside it panics at the first `decode`, `encode` or
//// `schema`, whatever the JSON holds. Ask for the `schema` of each codec in a
//// test to find those.
//// For parts known only when the program runs, such as labels loaded from a
//// database or the codec of a loaded contract, `try_string_enum`,
//// `try_integer_between`, `try_number_between`, `try_nullable` and
//// `try_formats` return a `DefinitionError` instead. Check field names and
//// union tags from data for repeats before you build with them.
////
//// `DecodeError` and `EncodeError` are `{path, reason}` records, rendered
//// by `describe_decode_error` and `describe_encode_error`: the library owns
//// the path, and a `Custom` reason renders the caller's message. `Reason`
//// may gain variants in minor releases; match it with a `_` branch, and
//// build errors with `decode_failure` and `encode_failure`.
////
//// `schema` returns an opaque `Schema`. `schema_value` and
//// `schema_document` render it as JSON Schema; code that translates a
//// schema, such as a provider adapter, reads it with `view`, which gives
//// the kind at the root, and `description`. `view` has a fixed set of
//// variants within a major version, and a kind added later reaches it as
//// `OtherSchema(document)`, so a match like this one keeps compiling:
////
//// ```gleam
//// import gleam/list
////
//// /// Whether a provider that takes strings, integers, booleans, lists and
//// /// closed objects of them can take `schema`.
//// pub fn supported(schema: codec.Schema) -> Bool {
////   case codec.view(schema) {
////     codec.StringSchema
////     | codec.StringEnumSchema(_)
////     | codec.IntSchema
////     | codec.IntegerRangeSchema(_, _)
////     | codec.BoolSchema -> True
////     codec.ListSchema(items) -> supported(items)
////     codec.ObjectSchema(properties) ->
////       list.all(properties, fn(property) { supported(property.schema) })
////     codec.NumberSchema
////     | codec.NumberRangeSchema(_, _)
////     | codec.PairSchema(_, _)
////     | codec.NullableSchema(_)
////     | codec.UnionSchema(_)
////     | codec.AnySchema -> False
////     // A kind added in a later minor release: reject what is not known.
////     codec.OtherSchema(_) -> False
////   }
//// }
//// ```
////
//// A schema whose enum labels or descriptions are runtime data can be
//// published under other strings: `map_enum_labels` replaces the labels of
//// every string enumeration and fails when two labels of one enumeration
//// would become the same, and `map_descriptions` replaces every description.
//// Both return another checked `Schema` of the same structure and leave the
//// codec as it is.

import gleam/bit_array
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import json/blueprint/internal/native
import json/blueprint/internal/schema_tree.{type Tree} as tree
import json/blueprint/number.{type Number}
import json/blueprint/value.{type Value}

// --- schema ------------------------------------------------------------------

/// The JSON Schema of a codec, within the finite Draft 2020-12 profile that
/// codecs describe. Get one with `schema`, render it with `schema_value` or
/// `schema_document`, and read its structure with `view` and `description`.
/// `map_enum_labels` and `map_descriptions` derive another schema of the same
/// structure.
///
/// It is opaque so that the schema model can grow without breaking callers;
/// see `SchemaView` for the evolution policy. Two schemas are `==` when they
/// have the same structure and descriptions; `contract.same_schema` ignores
/// descriptions and member order.
pub opaque type Schema {
  Schema(tree: Tree)
}

/// The kind of a schema at its root, for code that translates schemas, such
/// as a tool server normalising an input schema or an LLM client converting
/// one for a provider. Children are `Schema` values: call `view` on them to
/// walk the tree.
///
/// Evolution policy: these variants are fixed within a major version. A
/// schema kind added in a minor release reaches `view` as
/// `OtherSchema(document)`, where `document` is that kind's JSON Schema
/// object, as `schema_value` renders it. A consumer written against an
/// earlier minor release therefore keeps compiling and decides in its
/// `OtherSchema` branch whether to forward the document or reject the schema.
/// A dedicated variant for a new kind is a breaking change and arrives only
/// in a major release; until then a minor release may add a function that
/// reads it. A format set from `formats` is the one kind that produces
/// `OtherSchema`, with its `{"anyOf": [...]}` object.
///
/// Descriptions are annotations, not kinds: `view` looks through them and
/// `description` reads them, so a described string is still a
/// `StringSchema`.
pub type SchemaView {
  /// `string()`: `{"type": "string"}`.
  StringSchema
  /// `string_enum`: `{"type": "string", "enum": labels}`.
  StringEnumSchema(labels: List(String))
  /// `int()`: `{"type": "integer"}`.
  IntSchema
  /// `integer_between`: an integer with inclusive bounds.
  IntegerRangeSchema(minimum: Int, maximum: Int)
  /// `float()` and `number()`: `{"type": "number"}`.
  NumberSchema
  /// `number_between`: a number with inclusive bounds.
  NumberRangeSchema(minimum: Number, maximum: Number)
  /// `bool()`: `{"type": "boolean"}`.
  BoolSchema
  /// `pair`: an array of exactly two items.
  PairSchema(left: Schema, right: Schema)
  /// `list`: an array whose items all match `items`.
  ListSchema(items: Schema)
  /// `nullable`: `null` or `inner`.
  NullableSchema(inner: Schema)
  /// A record: a closed object.
  ObjectSchema(properties: List(PropertySchema))
  /// `union`: a closed `{"tag": ..., "value": ...}` object, one variant per
  /// tag.
  UnionSchema(variants: List(VariantSchema))
  /// `value()`: any JSON value, `{}` in a document.
  AnySchema
  /// A kind added in a later minor release, as its JSON Schema object. See
  /// the evolution policy above.
  OtherSchema(document: Value)
}

/// One property of an `ObjectSchema`. May gain fields in a minor release;
/// read them by label.
pub type PropertySchema {
  PropertySchema(name: String, required: Bool, schema: Schema)
}

/// One variant of a `UnionSchema`. A unit variant has no payload. May gain
/// fields in a minor release; read them by label.
pub type VariantSchema {
  VariantSchema(tag: String, payload: Option(Schema))
}

/// The kind of `schema` at its root, after any description. Children are
/// `Schema` values; `view` them in turn. The module doc has an example.
pub fn view(schema: Schema) -> SchemaView {
  view_tree(schema.tree)
}

fn view_tree(node: Tree) -> SchemaView {
  case node {
    tree.DescribedSchema(_, inner) -> view_tree(inner)
    tree.StringSchema -> StringSchema
    tree.StringEnumSchema(labels) -> StringEnumSchema(labels)
    tree.IntSchema -> IntSchema
    tree.IntegerRangeSchema(minimum, maximum) ->
      IntegerRangeSchema(minimum, maximum)
    tree.NumberSchema -> NumberSchema
    tree.NumberRangeSchema(minimum, maximum) ->
      NumberRangeSchema(minimum, maximum)
    tree.BoolSchema -> BoolSchema
    tree.PairSchema(left, right) -> PairSchema(Schema(left), Schema(right))
    tree.ListSchema(items) -> ListSchema(Schema(items))
    tree.NullableSchema(inner) -> NullableSchema(Schema(inner))
    tree.ObjectSchema(properties) ->
      ObjectSchema(
        list.map(properties, fn(property) {
          PropertySchema(
            name: property.name,
            required: property.required,
            schema: Schema(property.schema),
          )
        }),
      )
    tree.UnionSchema(variants) ->
      UnionSchema(
        list.map(variants, fn(variant) {
          VariantSchema(
            tag: variant.tag,
            payload: option.map(variant.payload, Schema),
          )
        }),
      )
    tree.AnySchema -> AnySchema
    tree.FormatsSchema(_) -> OtherSchema(tree_value(node))
  }
}

/// The description that `describe` gave `schema`, if any. The schema of a
/// field, an item or a payload has its own description.
pub fn description(schema: Schema) -> Option(String) {
  case schema.tree {
    tree.DescribedSchema(description, _) -> Some(description)
    _ -> None
  }
}

/// `schema` with every label of every string enumeration in it, at any depth,
/// replaced by `mapping(label)`. Nothing else changes: the structure, the
/// order of labels, bounds, property names, union tags and descriptions stay
/// as they are, so the result is what `string_enum` of the mapped labels
/// would describe in the same places.
///
/// Use it to publish a schema whose labels are runtime data under other
/// labels, such as stable stand-ins for generated identifiers. Only the
/// schema is mapped. The codec it came from still reads and writes its own
/// labels, and `contract.decode` refuses that codec for a value validated
/// against the mapped schema, so map the documents the same way.
///
/// Labels of one enumeration must stay distinct: when `mapping` gives two of
/// them the same string, the result is `Error(DuplicateEnumLabel(label))`
/// with the repeated mapped label. Enumerations are checked separately, so
/// two enumerations may share a label. The empty string is a valid label.
/// `mapping` is called once for each label of each enumeration.
pub fn map_enum_labels(
  schema: Schema,
  with mapping: fn(String) -> String,
) -> Result(Schema, DefinitionError) {
  let mapped = rewrite(schema.tree, mapping, fn(description) { description })
  use Nil <- result.map(validate_tree(mapped))
  Schema(mapped)
}

/// `schema` with every description in it, at any depth, replaced by
/// `mapping(description)`. Descriptions are annotations, so the result
/// accepts the same documents and `contract.same_schema` holds between the
/// two. A node without a description gains none.
pub fn map_descriptions(
  schema: Schema,
  with mapping: fn(String) -> String,
) -> Schema {
  Schema(rewrite(schema.tree, fn(label) { label }, mapping))
}

fn rewrite(
  node: Tree,
  label: fn(String) -> String,
  describe: fn(String) -> String,
) -> Tree {
  case node {
    tree.DescribedSchema(description, inner) ->
      tree.DescribedSchema(
        describe(description),
        rewrite(inner, label, describe),
      )
    tree.StringEnumSchema(labels) ->
      tree.StringEnumSchema(list.map(labels, label))
    tree.StringSchema
    | tree.IntSchema
    | tree.NumberSchema
    | tree.BoolSchema
    | tree.IntegerRangeSchema(_, _)
    | tree.NumberRangeSchema(_, _)
    | tree.AnySchema -> node
    tree.PairSchema(left, right) ->
      tree.PairSchema(
        rewrite(left, label, describe),
        rewrite(right, label, describe),
      )
    tree.ListSchema(items) -> tree.ListSchema(rewrite(items, label, describe))
    tree.NullableSchema(inner) ->
      tree.NullableSchema(rewrite(inner, label, describe))
    tree.ObjectSchema(properties) ->
      tree.ObjectSchema(
        list.map(properties, fn(property) {
          tree.PropertySchema(
            ..property,
            schema: rewrite(property.schema, label, describe),
          )
        }),
      )
    tree.UnionSchema(variants) ->
      tree.UnionSchema(
        list.map(variants, fn(variant) {
          tree.VariantSchema(
            ..variant,
            payload: option.map(variant.payload, rewrite(_, label, describe)),
          )
        }),
      )
    tree.FormatsSchema(formats) ->
      tree.FormatsSchema(list.map(formats, rewrite(_, label, describe)))
  }
}

@internal
pub fn from_tree(node: Tree) -> Schema {
  Schema(node)
}

@internal
pub fn to_tree(schema: Schema) -> Tree {
  schema.tree
}

/// A codec that holds a `custom` without a schema, or a `recursive`, has none
/// to describe. It still converts values.
pub type SchemaError {
  UnknownSchema
}

// --- errors ------------------------------------------------------------------

/// A mistake in a codec definition. The strings name the offending field,
/// tag or label from the definition, never input data.
pub type DefinitionError {
  DuplicateFieldName(name: String)
  /// `verify` reports at a name that no field of the record has.
  CheckAtNoField(name: String)
  DuplicateTag(tag: String)
  EmptyUnion
  EmptyEnum
  DuplicateEnumLabel(label: String)
  /// Two labels map to the same value; `label` is the second.
  DuplicateEnumValue(label: String)
  ReversedIntegerBounds(minimum: Int, maximum: Int)
  ReversedNumberBounds(minimum: Number, maximum: Number)
  /// On JavaScript, a bound of `integer_between` outside the safe range.
  UnsafeIntegerBound(bound: Int)
  /// `nullable` was given a codec whose JSON can already be `null`, such as
  /// another `nullable` or `value()`, so `Some` of its `null` would decode
  /// as `None`.
  NestedNullable
  /// `formats` lists no format.
  EmptyFormats
  /// A document can match the formats at positions `first` and `second` of
  /// a `formats` list, counted from 0, so it would not say which format it
  /// is in. Listing one format twice is the simplest case.
  OverlappingFormats(first: Int, second: Int)
}

/// A step of the path from the root of a value to a failure.
pub type PathSegment {
  Field(name: String)
  Index(index: Int)
}

/// Why a value failed to decode or encode. Typed decoding can report JSON,
/// structure, native conversion and contract-matching failures. Typed encoding
/// can report enum values, native numeric safety and nullable failures.
/// `contract.value_codec` can also report structure and label failures while
/// encoding. Both directions can report numeric bounds and `Custom` failures;
/// `to_json` can additionally report `UnrepresentableNumber`.
///
/// May gain variants in a minor release; match with a `_` branch.
pub type Reason {
  /// `decode_json` could not parse the text; the path is empty.
  InvalidJson(value.ParseError)
  ExpectedString
  ExpectedInt
  ExpectedNumber
  ExpectedBool
  ExpectedArray
  ExpectedObject
  WrongLength(expected: Int, actual: Int)
  MissingField
  UnknownField
  DuplicateField
  UnknownEnumLabel
  UnknownTag
  /// The number is beyond the largest finite float.
  FloatOutOfRange
  /// `contract.decode`: the codec's schema differs from the contract's.
  ContractMismatch
  UnknownEnumValue
  /// On JavaScript, an `Int` outside the safe integer range.
  UnsafeInteger
  /// On JavaScript, an infinite or NaN `Float`.
  NonFiniteFloat
  /// `nullable` was given `Some(x)` whose inner codec encodes `x` as `null`.
  NullInsideNullable
  /// `to_json`: the number has no exact `gleam/json` form.
  UnrepresentableNumber(Number)
  IntegerOutsideRange(minimum: Int, maximum: Int)
  NumberOutsideRange(minimum: Number, maximum: Number)
  /// A message from `try_map`, `decode_failure` or `encode_failure`.
  Custom(message: String)
  /// The value is in none of the formats of `formats`: the failure of each
  /// format, in the listed order, with paths from the value.
  NoMatchingFormat(failures: List(DecodeError))
}

/// A decoding failure at `path`. Read fields by label.
pub type DecodeError {
  DecodeError(path: List(PathSegment), reason: Reason)
}

/// An encoding failure at `path`. Read fields by label.
pub type EncodeError {
  EncodeError(path: List(PathSegment), reason: Reason)
}

/// A decoding failure with `Custom(message)` at the current path, for
/// `custom` decoders.
pub fn decode_failure(message: String) -> DecodeError {
  DecodeError([], Custom(message))
}

/// An encoding failure with `Custom(message)` at the current path, for
/// `custom` encoders.
pub fn encode_failure(message: String) -> EncodeError {
  EncodeError([], Custom(message))
}

// --- codec -------------------------------------------------------------------

/// Encodes `a` to JSON, decodes JSON to `a`, and describes the JSON.
///
/// A codec holds each of its inputs once, so sending it to another process
/// copies about its own size. It builds its operations each time it is used.
pub opaque type Codec(a) {
  // One thunk per combinator: it captures the combinator's arguments once and
  // builds the operations when the codec is used, so no captured value is
  // held by several stored closures.
  // `accepts_null`, whether the codec's JSON can be `null`, is known where a
  // codec is made, so `nullable` can refuse one without building it.
  Codec(accepts_null: Bool, build: fn() -> Ops(a))
}

/// A codec whose JSON is never `null`.
fn never_null(build: fn() -> Ops(a)) -> Codec(a) {
  Codec(False, build)
}

/// The operations of a codec, built for one use.
fn ops(codec: Codec(a)) -> Ops(a) {
  codec.build()
}

/// The operations of a codec, built on demand and never stored in a codec.
type Ops(a) {
  Ops(
    text_encode: Option(fn(a) -> Result(String, EncodeError)),
    encode: fn(a) -> Result(Value, EncodeError),
    decode: fn(Value) -> Result(a, DecodeError),
    native_decode: fn(native.Raw) -> Result(a, DecodeError),
    // It walks every part, so that asking for it finds a mistaken record
    // wherever it is. Computed on demand, so record codecs built inside a
    // decode stay cheap.
    definition: fn() -> Result(Tree, List(Unopened)),
    // A value of `a` for describing records and for failed `decoder` runs.
    placeholder: fn() -> a,
  )
}

/// A `recursive` met while describing a codec. A codec that holds one, or a
/// `custom` without a schema, is described by `Error` with the ones it holds,
/// and `schema` opens those to find a mistake inside. `make` tells two apart.
type Unopened {
  Unopened(make: Make, describe: fn() -> Result(Tree, List(Unopened)))
}

/// The function given to `recursive`, whatever its codec's type.
type Make

/// The parts' schemas, or what every part without one holds.
fn all_described(
  parts: List(Result(part, List(Unopened))),
) -> Result(List(part), List(Unopened)) {
  case result.partition(parts) {
    #(described, []) -> Ok(list.reverse(described))
    #(_, unopened) -> Error(list.flatten(list.reverse(unopened)))
  }
}

/// Panic on a definition mistake.
fn ensure(defect: Option(DefinitionError)) -> Nil {
  case defect {
    Some(error) -> definition_panic(error)
    None -> Nil
  }
}

/// Panic on a mistake of the record with these fields. The names tell which
/// record it is, because the panic comes from its first use.
@internal
pub fn ensure_record(
  names: List(String),
  defect: Option(DefinitionError),
) -> Nil {
  case defect, names {
    None, _ -> Nil
    Some(error), [] -> stop(error, "; the record has no fields")
    Some(error), _ ->
      stop(
        error,
        "; the record has the fields "
          <> string.join(list.map(names, quote), ", "),
      )
  }
}

fn or_stop(made: Result(Codec(a), DefinitionError)) -> Codec(a) {
  case made {
    Ok(codec) -> codec
    Error(error) -> definition_panic(error)
  }
}

fn definition_panic(error: DefinitionError) -> b {
  stop(error, "")
}

fn stop(error: DefinitionError, where: String) -> b {
  panic as {
    "json_blueprint: invalid codec definition: "
    <> describe_definition_error(error)
    <> where
  }
}

// --- use ---------------------------------------------------------------------

/// Encode to a `Value`.
pub fn encode(codec: Codec(a), item: a) -> Result(Value, EncodeError) {
  ops(codec).encode(item)
}

/// Decode a `Value`.
pub fn decode(codec: Codec(a), raw: Value) -> Result(a, DecodeError) {
  ops(codec).decode(raw)
}

/// Encode to compact JSON text.
pub fn encode_json(codec: Codec(a), item: a) -> Result(String, EncodeError) {
  let found = ops(codec)
  case found.text_encode {
    Some(encode) -> encode(item)
    None -> found.encode(item) |> result.map(value.to_string)
  }
}

/// Parse JSON text within `value.default_limits()` and decode it.
/// Duplicate keys are rejected; numeric projection follows the selected codec.
/// A parse failure is
/// `DecodeError([], InvalidJson(error))`.
pub fn decode_json(codec: Codec(a), text: String) -> Result(a, DecodeError) {
  decode_json_with_limits(codec, text, value.default_limits())
}

/// Like `decode_json`, with caller-selected byte and depth bounds.
pub fn decode_json_with_limits(
  codec: Codec(a),
  text: String,
  limits: value.Limits,
) -> Result(a, DecodeError) {
  use raw <- result.try(
    value.parse_native(text, limits)
    |> result.map_error(fn(error) { DecodeError([], InvalidJson(error)) }),
  )
  ops(codec).native_decode(raw)
}

/// Encode to `gleam/json`, for libraries that take `json.Json`. Numbers are
/// exact: a number with no exact `gleam/json` form, such as `1e400`, fails
/// with `UnrepresentableNumber`. Codecs of `Int`, `Float` and `String`
/// never produce one.
pub fn to_json(codec: Codec(a), item: a) -> Result(json.Json, EncodeError) {
  use encoded <- result.try(encode(codec, item))
  value_to_json(encoded, [])
}

fn value_to_json(
  raw: Value,
  path: List(PathSegment),
) -> Result(json.Json, EncodeError) {
  case raw {
    value.Number(item) ->
      value.to_json(raw)
      |> result.replace_error(EncodeError(
        list.reverse(path),
        UnrepresentableNumber(item),
      ))
    value.Array(items) ->
      list.index_map(items, fn(item, index) { #(index, item) })
      |> list.try_map(fn(pair) {
        value_to_json(pair.1, [Index(pair.0), ..path])
      })
      |> result.map(json.preprocessed_array)
    value.Object(members) ->
      members
      |> list.try_map(fn(member) {
        value_to_json(member.1, [Field(member.0), ..path])
        |> result.map(fn(converted) { #(member.0, converted) })
      })
      |> result.map(json.object)
    _ -> {
      let assert Ok(converted) = value.to_json(raw)
      Ok(converted)
    }
  }
}

/// A `gleam/dynamic/decode` decoder, for libraries that take one, such as
/// `json.parse(text, codec.decoder(user_codec()))`.
///
/// The parser that produced the data owns duplicate keys, number precision
/// and size limits; see `value.decoder`. A failure is one `decode.DecodeError`
/// whose `expected` is the `describe_decode_error` text. A failure needs the
/// codec's `placeholder`; ask for the `schema` in a test to find a codec whose
/// placeholder has no end.
pub fn decoder(codec: Codec(a)) -> decode.Decoder(a) {
  value.decoder()
  |> decode.then(fn(raw) {
    let found = ops(codec)
    case found.decode(raw) {
      Ok(item) -> decode.success(item)
      Error(error) ->
        decode.failure(found.placeholder(), describe_decode_error(error))
    }
  })
}

/// A value of `a` that the codec holds for describing itself, for a generic
/// wrapper that needs one without input: the `placeholder` of a `try_map`
/// or `custom` over this codec, or `decode.failure` in a hand-written
/// `gleam/dynamic/decode` decoder. It is the value the codec was built
/// with, such as `""` for `string()`, `minimum` for `integer_between`, the
/// first variant of a union or the record built from its fields'
/// placeholders. It need not be valid input and is not a default: never
/// encode it as data.
///
/// ```gleam
/// pub fn non_empty(inner: Codec(List(a))) -> Codec(List(a)) {
///   codec.try_map(
///     inner,
///     decode: fn(items) {
///       case items {
///         [] -> Error("expected at least one item")
///         _ -> Ok(items)
///       }
///     },
///     encode: Ok,
///     placeholder: codec.placeholder(inner),
///   )
/// }
/// ```
pub fn placeholder(codec: Codec(a)) -> a {
  ops(codec).placeholder()
}

/// The codec's schema, or `Error(UnknownSchema)` for a codec that holds a
/// `custom` without a schema or a `recursive`.
///
/// This opens every record of the codec, also inside a `recursive` up to the
/// limit below, and panics on a mistake in one. For a codec that holds a
/// `recursive`, it also makes the placeholder, and panics when the placeholder
/// has no end. A library that needs a schema, for a tool's input for example,
/// asks for it when the tool is defined.
///
/// It opens each function given to `recursive` once, the nearest first, and
/// at most 128 of them, so a mistake behind more than that is not found. A
/// function made anew at each opening, such as
/// `recursive(fn() { tree_codec(labels) })`, counts again each time on
/// JavaScript, and a few such fields use up the limit. Give `recursive` a named
/// function, or one closure that is made once and passed in.
pub fn schema(codec: Codec(a)) -> Result(Schema, SchemaError) {
  let found = ops(codec)
  case found.definition() {
    Ok(tree) -> Ok(Schema(tree))
    Error([]) -> Error(UnknownSchema)
    Error(unopened) -> {
      open_each(unopened, [])
      // `decoder` makes it for a document that it refuses. Here it stops
      // first when it has no end.
      let _ = found.placeholder()
      Error(UnknownSchema)
    }
  }
}

/// Open each `recursive` once, and those found inside, the nearest first.
///
/// A type that contains itself leads back to a function already opened. A
/// function made anew at each opening never does, so the count ends the walk.
fn open_each(waiting: List(Unopened), opened: List(Make)) -> Nil {
  case waiting {
    [] -> Nil
    [next, ..rest] ->
      case list.contains(opened, next.make) {
        True -> open_each(rest, opened)
        False ->
          case list.length(opened) == max_opened {
            True -> Nil
            False -> {
              let found = result.unwrap_error(next.describe(), [])
              open_each(list.append(rest, found), [next.make, ..opened])
            }
          }
      }
  }
}

const max_opened = 128

/// The complete Draft 2020-12 schema document as JSON text.
pub fn schema_json(codec: Codec(a)) -> Result(String, SchemaError) {
  schema(codec)
  |> result.map(fn(found) { found |> schema_document |> value.to_string })
}

// --- primitives --------------------------------------------------------------

/// A codec with no inputs: its operations are a module constant of named
/// functions, so using it allocates nothing, and the codec is a few words
/// that refer to a module literal, which a process copy does not copy.
fn leaf(operations: fn() -> Ops(a)) -> Codec(a) {
  never_null(operations)
}

fn fail(reason: Reason) -> Result(a, DecodeError) {
  Error(DecodeError([], reason))
}

fn refuse(reason: Reason) -> Result(a, EncodeError) {
  Error(EncodeError([], reason))
}

/// A JSON string.
pub fn string() -> Codec(String) {
  leaf(string_ops)
}

fn string_ops() -> Ops(String) {
  string_operations
}

const string_operations =
  Ops(
    text_encode: None,
    encode: encode_string,
    decode: decode_string,
    native_decode: native_decode_string,
    definition: string_definition,
    placeholder: string_placeholder,
  )

fn string_definition() -> Result(Tree, List(Unopened)) {
  Ok(tree.StringSchema)
}

fn encode_string(item: String) -> Result(Value, EncodeError) {
  Ok(value.String(item))
}

fn decode_string(raw: Value) -> Result(String, DecodeError) {
  case raw {
    value.String(item) -> Ok(item)
    _ -> fail(ExpectedString)
  }
}

fn native_decode_string(raw: native.Raw) -> Result(String, DecodeError) {
  native.string(raw)
  |> result.replace_error(DecodeError([], ExpectedString))
}

fn string_placeholder() -> String {
  ""
}

/// A JSON integer as an `Int`, with the schema `{"type": "integer"}`.
///
/// Decoding accepts any exact integer spelling, such as `12`, `12.0` or
/// `1.2e1`, whose value has at most 800 digits. The bound is on the value,
/// not the text, so an exponent cannot expand a short token such as
/// `1e100000` into a huge integer, and it is the default number parser's
/// bound on digits as written, so every integer literal without an exponent
/// that the default parser admits reads. A longer integer, a fraction, or on
/// JavaScript an integer outside ±9,007,199,254,740,991 fails with
/// `ExpectedInt`; use `number()` for larger values. Encoding writes only
/// what decoding reads back: an integer longer than 800 digits fails with
/// `ExpectedInt`, and an unsafe JavaScript integer with `UnsafeInteger`.
pub fn int() -> Codec(Int) {
  leaf(int_ops)
}

fn int_ops() -> Ops(Int) {
  int_operations
}

const int_operations =
  Ops(
    text_encode: None,
    encode: encode_checked_int,
    decode: decode_int,
    native_decode: native_decode_int,
    definition: int_definition,
    placeholder: int_placeholder,
  )

fn int_definition() -> Result(Tree, List(Unopened)) {
  Ok(tree.IntSchema)
}

/// The most digits `int()` reads or writes. It is the default number
/// parser's bound on significant digits as written.
const int_digits = native.int_digits

fn encode_checked_int(item: Int) -> Result(Value, EncodeError) {
  use encoded <- result.try(encode_int(item))
  case digit_count(item) <= int_digits {
    True -> Ok(encoded)
    False -> refuse(ExpectedInt)
  }
}

fn native_decode_int(raw: native.Raw) -> Result(Int, DecodeError) {
  native.int(raw)
  |> result.map_error(fn(error) { native_numeric_failure(error, ExpectedInt) })
}

fn int_placeholder() -> Int {
  0
}

fn encode_int(item: Int) -> Result(Value, EncodeError) {
  case number.from_int(item) {
    Ok(parsed) -> Ok(value.Number(parsed))
    Error(_) -> refuse(UnsafeInteger)
  }
}

fn decode_int(raw: Value) -> Result(Int, DecodeError) {
  case raw {
    value.Number(item) ->
      case number.to_int(item, int_digits) {
        Ok(integer) -> Ok(integer)
        Error(_) -> fail(ExpectedInt)
      }
    _ -> fail(ExpectedInt)
  }
}

/// A JSON number as a `Float`, with the schema `{"type": "number"}`.
///
/// Decoding rounds to the nearest float, so `0.1` decodes to `0.1` although
/// that float is not exactly one tenth; a number beyond the float range
/// fails with `FloatOutOfRange`. Encoding writes the shortest decimal that
/// reads back as the same float. Use `number()` to keep numbers exact.
pub fn float() -> Codec(Float) {
  leaf(float_ops)
}

fn float_ops() -> Ops(Float) {
  float_operations
}

const float_operations =
  Ops(
    text_encode: None,
    encode: encode_float,
    decode: decode_float,
    native_decode: native_decode_float,
    definition: float_definition,
    placeholder: float_placeholder,
  )

fn float_definition() -> Result(Tree, List(Unopened)) {
  Ok(tree.NumberSchema)
}

fn encode_float(item: Float) -> Result(Value, EncodeError) {
  case number.from_float(item) {
    Ok(parsed) -> Ok(value.Number(parsed))
    Error(_) -> refuse(NonFiniteFloat)
  }
}

fn decode_float(raw: Value) -> Result(Float, DecodeError) {
  case raw {
    value.Number(item) ->
      case number.to_float(item) {
        Ok(float) -> Ok(float)
        Error(_) -> fail(FloatOutOfRange)
      }
    _ -> fail(ExpectedNumber)
  }
}

fn native_decode_float(raw: native.Raw) -> Result(Float, DecodeError) {
  case native.float(raw) {
    Ok(item) -> Ok(item)
    Error(native.NotNumber) -> fail(ExpectedNumber)
    Error(native.Unrepresentable) -> fail(FloatOutOfRange)
    Error(native.ProjectionCapacity) ->
      Error(native_numeric_failure(native.ProjectionCapacity, FloatOutOfRange))
  }
}

fn float_placeholder() -> Float {
  0.0
}

/// A JSON number, exactly, as a `number.Number`.
pub fn number() -> Codec(Number) {
  leaf(number_ops)
}

fn number_ops() -> Ops(Number) {
  number_operations
}

const number_operations =
  Ops(
    text_encode: None,
    encode: encode_number,
    decode: decode_number,
    native_decode: native_number,
    definition: number_definition,
    placeholder: zero,
  )

fn number_definition() -> Result(Tree, List(Unopened)) {
  Ok(tree.NumberSchema)
}

fn encode_number(item: Number) -> Result(Value, EncodeError) {
  Ok(value.Number(item))
}

fn decode_number(raw: Value) -> Result(Number, DecodeError) {
  case raw {
    value.Number(item) -> Ok(item)
    _ -> fail(ExpectedNumber)
  }
}

fn zero() -> Number {
  let assert Ok(found) = number.from_int(0)
  found
}

// Capacity exhaustion is neither invalid JSON number syntax nor a wrong type.
fn native_numeric_failure(
  error: native.NumericError,
  fallback: Reason,
) -> DecodeError {
  case error {
    native.ProjectionCapacity ->
      DecodeError(
        [],
        InvalidJson(value.ParseError(
          value.Location(0, 0, 0),
          value.RuntimeCapacityExceeded,
        )),
      )
    _ -> DecodeError([], fallback)
  }
}

fn native_number(raw: native.Raw) -> Result(Number, DecodeError) {
  native.number(raw)
  |> result.map_error(fn(error) {
    native_numeric_failure(error, ExpectedNumber)
  })
}

fn native_value(raw: native.Raw) -> Result(Value, DecodeError) {
  value.from_native(raw)
  |> result.map_error(fn(error) { DecodeError([], InvalidJson(error)) })
}

/// A JSON boolean.
pub fn bool() -> Codec(Bool) {
  leaf(bool_ops)
}

fn bool_ops() -> Ops(Bool) {
  bool_operations
}

const bool_operations =
  Ops(
    text_encode: None,
    encode: encode_bool,
    decode: decode_bool,
    native_decode: native_decode_bool,
    definition: bool_definition,
    placeholder: bool_placeholder,
  )

fn bool_definition() -> Result(Tree, List(Unopened)) {
  Ok(tree.BoolSchema)
}

fn encode_bool(item: Bool) -> Result(Value, EncodeError) {
  Ok(value.Bool(item))
}

fn decode_bool(raw: Value) -> Result(Bool, DecodeError) {
  case raw {
    value.Bool(item) -> Ok(item)
    _ -> fail(ExpectedBool)
  }
}

fn native_decode_bool(raw: native.Raw) -> Result(Bool, DecodeError) {
  native.bool(raw) |> result.replace_error(DecodeError([], ExpectedBool))
}

fn bool_placeholder() -> Bool {
  False
}

/// Any JSON value, passed through unchanged as a `Value`: for JSON that the
/// application forwards or inspects itself, such as a tool result from a
/// remote peer. Decoding accepts every value and encoding returns it; the
/// parse limits of `decode_json` still bound it.
///
/// Its schema is `AnySchema`, which renders as `{}`, the JSON Schema that
/// accepts every value; a record with a `value()` field describes that field
/// as `{}`. When a narrower schema for the value is known, use
/// `contract.value_codec`, which decodes to a value validated against it and
/// encodes only validated values.
pub fn value() -> Codec(Value) {
  Codec(True, value_ops)
}

fn value_ops() -> Ops(Value) {
  value_operations
}

const value_operations =
  Ops(
    text_encode: None,
    encode: pass_value,
    decode: pass_value,
    native_decode: native_value,
    definition: value_definition,
    placeholder: value_placeholder,
  )

fn value_definition() -> Result(Tree, List(Unopened)) {
  Ok(tree.AnySchema)
}

fn pass_value(item: Value) -> Result(Value, a) {
  Ok(item)
}

fn value_placeholder() -> Value {
  value.Null
}

// --- refinements -------------------------------------------------------------

/// An integer from `minimum` to `maximum` inclusive, with those bounds in the
/// schema. Reversed bounds are a definition mistake.
pub fn integer_between(minimum: Int, maximum: Int) -> Codec(Int) {
  or_stop(try_integer_between(minimum, maximum))
}

/// `integer_between` for bounds known only when the program runs, such as
/// bounds from a configuration: a mistake in them is an error.
pub fn try_integer_between(
  minimum: Int,
  maximum: Int,
) -> Result(Codec(Int), DefinitionError) {
  let defect = case minimum > maximum {
    True -> Some(ReversedIntegerBounds(minimum, maximum))
    False ->
      case number.from_int(minimum), number.from_int(maximum) {
        Ok(_), Ok(_) -> None
        Error(_), _ -> Some(UnsafeIntegerBound(minimum))
        _, Error(_) -> Some(UnsafeIntegerBound(maximum))
      }
  }
  case defect {
    Some(error) -> Error(error)
    None -> Ok(sound_integer_between(minimum, maximum))
  }
}

fn sound_integer_between(minimum: Int, maximum: Int) -> Codec(Int) {
  let lower = number.from_int(minimum) |> result.unwrap(zero())
  let upper = number.from_int(maximum) |> result.unwrap(zero())
  let digits = int.max(digit_count(minimum), digit_count(maximum))
  never_null(fn() {
    Ops(
      text_encode: None,
      encode: fn(item) {
        case item >= minimum && item <= maximum {
          True -> encode_int(item)
          False -> refuse(IntegerOutsideRange(minimum, maximum))
        }
      },
      decode: fn(raw) {
        case raw {
          value.Number(item) ->
            case number.is_integer(item) {
              False -> fail(ExpectedInt)
              True ->
                case within(item, lower, upper) {
                  False -> fail(IntegerOutsideRange(minimum, maximum))
                  True ->
                    number.to_int(item, digits)
                    |> result.replace_error(DecodeError([], ExpectedInt))
                }
            }
          _ -> fail(ExpectedInt)
        }
      },
      native_decode: fn(raw) {
        use item <- result.try(
          native.number(raw)
          |> result.map_error(fn(error) {
            native_numeric_failure(error, ExpectedInt)
          }),
        )
        case number.is_integer(item) {
          False -> fail(ExpectedInt)
          True ->
            case within(item, lower, upper) {
              False -> fail(IntegerOutsideRange(minimum, maximum))
              True ->
                number.to_int(item, digits)
                |> result.replace_error(DecodeError([], ExpectedInt))
            }
        }
      },
      definition: fn() { Ok(tree.IntegerRangeSchema(minimum, maximum)) },
      placeholder: fn() { minimum },
    )
  })
}

fn digit_count(item: Int) -> Int {
  // Digits are ASCII, so bytes count them without walking graphemes.
  bit_array.byte_size(
    bit_array.from_string(int.to_string(int.absolute_value(item))),
  )
}

fn within(item: Number, lower: Number, upper: Number) -> Bool {
  number.compare(item, lower) != order.Lt
  && number.compare(item, upper) != order.Gt
}

/// A number from `minimum` to `maximum` inclusive, exactly, with those bounds
/// in the schema. Reversed bounds are a definition mistake.
pub fn number_between(minimum: Number, maximum: Number) -> Codec(Number) {
  or_stop(try_number_between(minimum, maximum))
}

/// `number_between` for bounds known only when the program runs: a mistake in
/// them is an error.
pub fn try_number_between(
  minimum: Number,
  maximum: Number,
) -> Result(Codec(Number), DefinitionError) {
  let defect = case number.compare(minimum, maximum) {
    order.Gt -> Some(ReversedNumberBounds(minimum, maximum))
    _ -> None
  }
  case defect {
    Some(error) -> Error(error)
    None -> Ok(sound_number_between(minimum, maximum))
  }
}

fn sound_number_between(minimum: Number, maximum: Number) -> Codec(Number) {
  never_null(fn() {
    Ops(
      text_encode: None,
      encode: fn(item) {
        case within(item, minimum, maximum) {
          True -> Ok(value.Number(item))
          False -> refuse(NumberOutsideRange(minimum, maximum))
        }
      },
      decode: fn(raw) {
        case raw {
          value.Number(item) ->
            case within(item, minimum, maximum) {
              True -> Ok(item)
              False -> fail(NumberOutsideRange(minimum, maximum))
            }
          _ -> fail(ExpectedNumber)
        }
      },
      native_decode: fn(raw) {
        use item <- result.try(native_number(raw))
        case within(item, minimum, maximum) {
          True -> Ok(item)
          False -> fail(NumberOutsideRange(minimum, maximum))
        }
      },
      definition: fn() { Ok(tree.NumberRangeSchema(minimum, maximum)) },
      placeholder: fn() { minimum },
    )
  })
}

/// A string from a fixed set of labels, each mapped to a value, such as
/// `string_enum([#("admin", Admin), #("member", Member)])`. The JSON is the
/// bare label. An empty list, a repeated label or two labels with the same
/// value are definition mistakes.
pub fn string_enum(variants: List(#(String, a))) -> Codec(a) {
  or_stop(try_string_enum(variants))
}

/// `string_enum` for labels known only when the program runs, such as labels
/// loaded from a table: a mistake in them is an error.
pub fn try_string_enum(
  variants: List(#(String, a)),
) -> Result(Codec(a), DefinitionError) {
  let defect = case variants {
    [] -> Some(EmptyEnum)
    _ ->
      case list.length(variants) <= small_enum {
        True -> small_enum_defect(variants, [], [])
        False -> enum_defect(variants, set.new(), set.new())
      }
  }
  case defect {
    Some(error) -> Error(error)
    None -> Ok(sound_string_enum(variants))
  }
}

fn sound_string_enum(variants: List(#(String, a))) -> Codec(a) {
  never_null(fn() {
    Ops(
      text_encode: None,
      encode: fn(item) {
        case list.find(variants, fn(variant) { variant.1 == item }) {
          Ok(#(label, _)) -> Ok(value.String(label))
          Error(Nil) -> refuse(UnknownEnumValue)
        }
      },
      decode: fn(raw) {
        case raw {
          value.String(label) ->
            case list.key_find(variants, label) {
              Ok(item) -> Ok(item)
              Error(Nil) -> fail(UnknownEnumLabel)
            }
          _ -> fail(ExpectedString)
        }
      },
      native_decode: fn(raw) {
        use label <- result.try(
          native.string(raw)
          |> result.replace_error(DecodeError([], ExpectedString)),
        )
        list.key_find(variants, label)
        |> result.replace_error(DecodeError([], UnknownEnumLabel))
      },
      definition: fn() {
        Ok(tree.StringEnumSchema(list.map(variants, fn(variant) { variant.0 })))
      },
      placeholder: fn() {
        case variants {
          [#(_, first), ..] -> first
          [] -> definition_panic(EmptyEnum)
        }
      },
    )
  })
}

/// Up to this many labels, scanning the earlier ones is cheaper than sets.
const small_enum = 8

/// The first repeated label or value, found by scanning the earlier ones;
/// reports the same mistake as `enum_defect`.
fn small_enum_defect(
  variants: List(#(String, a)),
  labels: List(String),
  values: List(a),
) -> Option(DefinitionError) {
  case variants {
    [] -> None
    [#(label, item), ..rest] ->
      case list.contains(labels, label), list.contains(values, item) {
        True, _ -> Some(DuplicateEnumLabel(label))
        _, True -> Some(DuplicateEnumValue(label))
        False, False ->
          small_enum_defect(rest, [label, ..labels], [item, ..values])
      }
  }
}

/// Sets keep this linear in the number of labels, which may come from
/// runtime data.
fn enum_defect(
  variants: List(#(String, a)),
  labels: Set(String),
  values: Set(a),
) -> Option(DefinitionError) {
  case variants {
    [] -> None
    [#(label, item), ..rest] ->
      case set.contains(labels, label), set.contains(values, item) {
        True, _ -> Some(DuplicateEnumLabel(label))
        _, True -> Some(DuplicateEnumValue(label))
        False, False ->
          enum_defect(rest, set.insert(labels, label), set.insert(values, item))
      }
  }
}

/// Add a JSON Schema description without changing encoding or decoding. A
/// later description at the same node replaces an earlier one.
pub fn describe(codec: Codec(a), description: String) -> Codec(a) {
  Codec(codec.accepts_null, fn() {
    let inner = ops(codec)
    let definition = inner.definition
    Ops(..inner, definition: fn() {
      result.map(definition(), fn(found) {
        case found {
          tree.DescribedSchema(_, inner) ->
            tree.DescribedSchema(description, inner)
          other -> tree.DescribedSchema(description, other)
        }
      })
    })
  })
}

// --- collections -------------------------------------------------------------

/// A JSON array of items.
pub fn list(of item: Codec(a)) -> Codec(List(a)) {
  never_null(fn() {
    let item_ops = ops(item)
    let encode_item = item_ops.encode
    let decode_item = item_ops.decode
    let decode_native_item = item_ops.native_decode
    let item_definition = item_ops.definition
    Ops(
      text_encode: None,
      encode: fn(items) {
        list.index_map(items, fn(entry, index) { #(index, entry) })
        |> list.try_map(fn(pair) {
          encode_item(pair.1) |> at_encode(Index(pair.0))
        })
        |> result.map(value.Array)
      },
      decode: fn(raw) {
        case raw {
          value.Array(items) -> decode_items(decode_item, items, 0, [])
          _ -> fail(ExpectedArray)
        }
      },
      native_decode: fn(raw) {
        native.array_decode(
          raw,
          fn(raw, index) { decode_native_item(raw) |> at_decode(Index(index)) },
          DecodeError([], ExpectedArray),
        )
      },
      definition: fn() { item_definition() |> result.map(tree.ListSchema) },
      placeholder: fn() { [] },
    )
  })
}

fn decode_items(
  decode_item: fn(Value) -> Result(a, DecodeError),
  items: List(Value),
  index: Int,
  done: List(a),
) -> Result(List(a), DecodeError) {
  case items {
    [] -> Ok(list.reverse(done))
    [raw, ..rest] ->
      case decode_item(raw) |> at_decode(Index(index)) {
        Ok(decoded) ->
          decode_items(decode_item, rest, index + 1, [decoded, ..done])
        Error(error) -> Error(error)
      }
  }
}

/// A two-item JSON array.
pub fn pair(left: Codec(a), right: Codec(b)) -> Codec(#(a, b)) {
  never_null(fn() {
    let left_ops = ops(left)
    let right_ops = ops(right)
    let encode_left = left_ops.encode
    let encode_right = right_ops.encode
    let decode_left = left_ops.decode
    let decode_right = right_ops.decode
    let decode_native_left = left_ops.native_decode
    let decode_native_right = right_ops.native_decode
    let left_definition = left_ops.definition
    let right_definition = right_ops.definition
    let left_placeholder = left_ops.placeholder
    let right_placeholder = right_ops.placeholder
    Ops(
      text_encode: None,
      encode: fn(items: #(a, b)) {
        use first <- result.try(encode_left(items.0) |> at_encode(Index(0)))
        use second <- result.try(encode_right(items.1) |> at_encode(Index(1)))
        Ok(value.Array([first, second]))
      },
      decode: fn(raw) {
        case raw {
          value.Array([first, second]) -> {
            use first <- result.try(decode_left(first) |> at_decode(Index(0)))
            use second <- result.try(
              decode_right(second) |> at_decode(Index(1)),
            )
            Ok(#(first, second))
          }
          value.Array(items) -> fail(WrongLength(2, list.length(items)))
          _ -> fail(ExpectedArray)
        }
      },
      native_decode: fn(raw) {
        case native.array_items(raw) {
          Ok([first, second]) -> {
            use first <- result.try(
              decode_native_left(first) |> at_decode(Index(0)),
            )
            use second <- result.try(
              decode_native_right(second) |> at_decode(Index(1)),
            )
            Ok(#(first, second))
          }
          Ok(items) -> fail(WrongLength(2, list.length(items)))
          Error(Nil) -> fail(ExpectedArray)
        }
      },
      definition: fn() {
        case left_definition(), right_definition() {
          Ok(first), Ok(second) -> Ok(tree.PairSchema(first, second))
          first, second ->
            Error(list.append(
              result.unwrap_error(first, []),
              result.unwrap_error(second, []),
            ))
        }
      },
      placeholder: fn() { #(left_placeholder(), right_placeholder()) },
    )
  })
}

/// `null` or the inner codec's JSON, as an `Option`.
///
/// The inner codec's JSON must not be `null` itself, or `Some` of it would
/// decode as `None`: `nullable` of a `nullable`, of `value()`, or of a codec
/// whose schema accepts `null` is a definition mistake, `NestedNullable`.
/// Use `optional_field` with `nullable` to tell an absent field from `null`.
/// A `custom` codec without a schema and a `recursive` cannot be checked where
/// they are defined; `Some(x)` whose inner encoding is `null` then fails with
/// `NullInsideNullable`.
pub fn nullable(inner: Codec(a)) -> Codec(Option(a)) {
  or_stop(try_nullable(inner))
}

/// `nullable` for a codec known only when the program runs, such as
/// `contract.value_codec` of a loaded contract: a codec whose JSON can already
/// be `null` is an error.
pub fn try_nullable(
  inner: Codec(a),
) -> Result(Codec(Option(a)), DefinitionError) {
  case inner.accepts_null {
    True -> Error(NestedNullable)
    False -> Ok(sound_nullable(inner))
  }
}

fn sound_nullable(inner: Codec(a)) -> Codec(Option(a)) {
  Codec(True, fn() {
    let inner_ops = ops(inner)
    let encode_inner = inner_ops.encode
    let decode_inner = inner_ops.decode
    let decode_native_inner = inner_ops.native_decode
    let inner_definition = inner_ops.definition
    Ops(
      text_encode: None,
      encode: fn(item) {
        case item {
          None -> Ok(value.Null)
          Some(item) ->
            case encode_inner(item) {
              Ok(value.Null) -> refuse(NullInsideNullable)
              other -> other
            }
        }
      },
      decode: fn(raw) {
        case raw {
          value.Null -> Ok(None)
          _ -> decode_inner(raw) |> result.map(Some)
        }
      },
      native_decode: fn(raw) {
        case native.is_null(raw) {
          True -> Ok(None)
          False -> decode_native_inner(raw) |> result.map(Some)
        }
      },
      definition: fn() { inner_definition() |> result.map(tree.NullableSchema) },
      placeholder: fn() { None },
    )
  })
}

fn at_encode(
  outcome: Result(a, EncodeError),
  segment: PathSegment,
) -> Result(a, EncodeError) {
  result.map_error(outcome, fn(error) {
    EncodeError([segment, ..error.path], error.reason)
  })
}

fn at_decode(
  outcome: Result(a, DecodeError),
  segment: PathSegment,
) -> Result(a, DecodeError) {
  result.map_error(outcome, fn(error) {
    DecodeError([segment, ..error.path], error.reason)
  })
}

// --- records -----------------------------------------------------------------

/// The decoded fields of one record of type `r`. Only the readers that
/// `field` and `optional_field` hand over look into it.
pub opaque type Row(r) {
  Row(record: Identity, values: Cells)
}

/// The values of a row, in the order of the fields.
type Cells

@external(erlang, "erlang", "list_to_tuple")
@external(javascript, "../../json_blueprint_ffi.mjs", "cells")
fn cells(values: List(Dynamic)) -> Cells

/// The value at `position`, counted from 1.
@external(erlang, "erlang", "element")
@external(javascript, "../../json_blueprint_ffi.mjs", "cell")
fn cell(position: Int, values: Cells) -> a

/// Fields that no `record` has closed into an object yet: what `field` and
/// `build` return. It is not a codec.
///
/// When the compiler expects a `Codec` and finds a `Record`, the block lacks
/// its first line, `use <- codec.record`. A function that adds fields to
/// somebody else's record returns a `Record` on purpose.
pub opaque type Record(r) {
  // The record's identity and the position of the next field come from the
  // front, so a field can make its reader before the rest of the block runs.
  // No document is involved.
  Record(parts: fn(Identity, Int) -> Parts(r))
}

type Parts(r) {
  Parts(
    fields: List(Member(r)),
    construct: fn(Row(r)) -> r,
    checks: List(Check(r)),
  )
}

type Check(r) {
  Check(at: String, run: fn(r) -> Result(Nil, String))
}

/// One field, opened for one use. Its type is erased: only the field's own
/// reader, made with it, takes the value out of a row again.
type Member(r) {
  Member(
    name: String,
    // `None` leaves the member out.
    encode: fn(r) -> Result(Option(Value), EncodeError),
    decode: fn(Value) -> Result(Dynamic, DecodeError),
    native_decode: fn(native.Raw) -> Result(Dynamic, DecodeError),
    // The value of an absent member, or `None` when it is required.
    missing: Option(Dynamic),
    definition: fn() -> Result(Tree, List(Unopened)),
    placeholder: fn() -> Dynamic,
  )
}

/// The codec of one JSON object with a fixed set of fields. An object with
/// any other field is refused.
///
/// ```gleam
/// pub fn user_codec() -> Codec(User) {
///   use <- codec.record
///   use name <- codec.field("name", codec.string(), get: fn(u) { u.name })
///   use age <- codec.field("age", codec.int(), get: fn(u) { u.age })
///   codec.build(fn(row) { User(name: name(row), age: age(row)) })
/// }
/// ```
///
/// Write `use <- codec.record` once for each object, as the first line of its
/// block, and end the block with `build`. An object inside another has a block
/// and a first line of its own. A function that only adds fields to somebody
/// else's record does not write it, and returns a `Record`.
///
/// Without the line the block is a `Record` and not a `Codec`, and the program
/// does not compile: "Expected type: Codec(User). Found type:
/// codec.Record(User)". The compiler points at the first field when the
/// function has a return type, and otherwise at the place that needs the
/// codec.
///
/// Each field hands over a reader, not a value, so a document can never
/// change the record's fields, bounds or labels: the schema is the shape
/// that is enforced. When a field such as `kind` decides the shape, write one
/// record for each kind and join them with `formats`; `union` writes a tagged
/// envelope of its own.
///
/// The block runs again each time the codec is used, so it must be pure.
/// Make a codec that is costly to build, such as a run-time enum, before
/// `use <- codec.record`.
///
/// A mistake in the record, such as a field named twice, is found when the
/// record is first used, and at the latest when `schema` is asked for.
pub fn record(body: fn() -> Record(r)) -> Codec(r) {
  use <- never_null
  use <- inside_a_record
  record_ops(body())
}

/// A required field of a record, followed by the rest of the record:
///
/// ```gleam
/// use name <- codec.field("name", codec.string(), get: fn(u) { u.name })
/// ```
///
/// `get` reads the field when encoding. `name` is a reader: in `build`,
/// `name(row)` is the decoded value.
///
/// Pass the getter with its `get:` label. Gleam checks arguments in
/// parameter order, and `next` (the rest of the `use` block) comes before
/// `get`, so the record type is known from `build` by the time the getter
/// is checked and the getter needs no annotation. Without the label the
/// getter fills the `then` slot and the call fails to type-check.
pub fn field(
  named name: String,
  of codec: Codec(a),
  then next: fn(fn(Row(r)) -> a) -> Record(r),
  get get: fn(r) -> a,
) -> Record(r) {
  use <- member(next)
  let found = ops(codec)
  let encode_item = found.encode
  Member(
    name:,
    encode: fn(item) { encode_item(get(item)) |> result.map(Some) },
    // The functions themselves, with their type erased: a function around
    // each would run for every value and do nothing.
    decode: coerce(found.decode),
    native_decode: coerce(found.native_decode),
    missing: None,
    definition: found.definition,
    placeholder: coerce(found.placeholder),
  )
}

/// An optional field of a record: absent decodes as `None`, and `None`
/// encodes as an absent field. JSON `null` fails to decode unless the inner
/// codec is `nullable`; with `nullable(c)`, absent, `null` and a value decode
/// as `None`, `Some(None)` and `Some(Some(x))`. Pass the getter with its
/// `get:` label, as for `field`:
///
/// ```gleam
/// use email <- codec.optional_field("email", codec.string(), get: fn(u) {
///   u.email
/// })
/// ```
pub fn optional_field(
  named name: String,
  of codec: Codec(a),
  then next: fn(fn(Row(r)) -> Option(a)) -> Record(r),
  get get: fn(r) -> Option(a),
) -> Record(r) {
  use <- member(next)
  let found = ops(codec)
  let encode_item = found.encode
  let decode_item = found.decode
  let decode_native_item = found.native_decode
  Member(
    name:,
    encode: fn(item) {
      case get(item) {
        None -> Ok(None)
        Some(item) -> encode_item(item) |> result.map(Some)
      }
    },
    decode: fn(raw) {
      decode_item(raw) |> result.map(fn(item) { coerce(Some(item)) })
    },
    native_decode: fn(raw) {
      decode_native_item(raw) |> result.map(fn(item) { coerce(Some(item)) })
    },
    missing: Some(coerce(None)),
    definition: found.definition,
    placeholder: fn() { coerce(None) },
  )
}

fn member(
  next: fn(fn(Row(r)) -> a) -> Record(r),
  open: fn() -> Member(r),
) -> Record(r) {
  use identity, position <- Record
  // Before the later fields, so the first mistaken record is the one named.
  let field = open()
  let Record(rest) = next(reader(identity, position))
  let parts = rest(identity, position + 1)
  Parts(..parts, fields: [field, ..parts.fields])
}

/// The one way from an erased value back to its type. The identity proves
/// that the row was decoded by the record this field belongs to.
fn reader(identity: Identity, position: Int) -> fn(Row(r)) -> a {
  fn(row) {
    let Row(record:, values:) = row
    case record == identity {
      True -> cell(position, values)
      False ->
        panic as "json_blueprint: a field was read from another record's row"
    }
  }
}

/// The end of a record: how to make the value from its decoded fields. Each
/// field's reader takes the value out of `row`:
///
/// ```gleam
/// codec.build(fn(row) { User(name: name(row), age: age(row)) })
/// ```
///
/// A record without fields is the empty object `{}`:
/// `codec.record(fn() { codec.build(fn(_) { Nil }) })`.
///
/// The compiler does not find two mistakes. Two readers of one type in each
/// other's place compile, and swap the fields. A reader of another record of
/// the same type compiles too, and panics when the record is read.
///
/// `construct` also runs with placeholder values when a value is needed
/// without input, as `placeholder` does, so keep it a plain constructor
/// call.
pub fn build(construct: fn(Row(r)) -> r) -> Record(r) {
  use _, _ <- Record
  Parts([], construct, [])
}

/// Check a record across its fields, in both directions. A failure is
/// `Custom(message)` at the field named `at`:
///
/// ```gleam
/// codec.build(fn(row) { Order(items: items(row), total: total(row)) })
/// |> codec.verify(at: "total", check: fn(order) {
///   case order.total == int.sum(order.items) {
///     True -> Ok(Nil)
///     False -> Error("total differs from the item sum")
///   }
/// })
/// ```
///
/// Checks run in the order written: on decoding after every field was
/// decoded and unknown fields were refused, on encoding before any field is
/// encoded. The schema does not describe them. `check` must be pure.
///
/// `at` must name a field of the record; another name is the definition
/// mistake `CheckAtNoField`.
pub fn verify(
  record: Record(r),
  at name: String,
  check check: fn(r) -> Result(Nil, String),
) -> Record(r) {
  use identity, position <- Record
  let parts = record.parts(identity, position)
  Parts(..parts, checks: list.append(parts.checks, [Check(name, check)]))
}

/// A codec for a type that contains itself. `make` is called only when a
/// value reaches the codec or its `schema` is asked for, so put it around the
/// inner use:
///
/// ```gleam
/// pub fn tree_codec() -> Codec(Tree) {
///   use <- codec.record
///   use id <- codec.field("id", codec.int(), get: fn(t) { t.id })
///   use kids <- codec.field(
///     "kids",
///     codec.list(codec.recursive(tree_codec)),
///     get: fn(t) { t.kids },
///   )
///   codec.build(fn(row) { Tree(id: id(row), kids: kids(row)) })
/// }
/// ```
///
/// Without it, a record that contains itself panics at its first use, with a
/// message that names this function. A union outside any record that contains
/// itself without it calls itself before the library is reached, and uses up
/// memory.
///
/// `make` runs again for each value that reaches the codec. Pass a codec that
/// is costly to build, such as a run-time enum, as a parameter:
/// `codec.recursive(fn() { tree_codec(labels) })`. Made inside `tree_codec`,
/// it is made again for each value, also before `use <- codec.record`. Without
/// such a parameter, give the named function, as above; `schema` says why.
///
/// The schema profile has no references, so a codec that holds a `recursive`
/// has no schema: `schema` returns `UnknownSchema`, after it has opened what
/// is inside to find a mistake. How deep a document may nest is the parser's
/// limit.
///
/// The placeholder of a union is its first variant, so the first variant must
/// not need the union itself. Otherwise `schema` panics, and so do
/// `placeholder` and a `decoder` that refuses a document. A placeholder that
/// opens more than 128 `recursive` inside each other counts as one without an
/// end.
pub fn recursive(make: fn() -> Codec(a)) -> Codec(a) {
  use <- never_null
  Ops(
    text_encode: None,
    encode: fn(item) { ops(make()).encode(item) },
    decode: fn(raw) { ops(make()).decode(raw) },
    native_decode: fn(raw) { ops(make()).native_decode(raw) },
    definition: fn() {
      Error([Unopened(coerce(make), fn() { ops(make()).definition() })])
    },
    placeholder: fn() {
      nested(max_open_records, fn() { ops(make()).placeholder() }, fn() {
        panic as "json_blueprint: invalid codec definition: a `codec.recursive` has no finite placeholder; make the union's first variant one that does not contain the union"
      })
    },
  )
}

/// Records open inside each other only as deep as they are written inside
/// each other, whatever the document. Nobody writes this many levels.
const max_open_records = 128

/// Run a step that opens the records inside a record. A record that contains
/// itself would otherwise never end.
fn inside_a_record(open: fn() -> a) -> a {
  use <- nested(max_open_records, open)
  panic as "json_blueprint: invalid codec definition: a record contains itself; put `codec.recursive` around the inner codec, as in codec.list(codec.recursive(tree_codec))"
}

/// Run `open` unless `limit` calls of `nested` are already running here.
@external(erlang, "json_blueprint_ffi", "nested")
@external(javascript, "../../json_blueprint_ffi.mjs", "nested")
fn nested(limit: Int, open: fn() -> a, too_deep: fn() -> a) -> a

fn record_ops(record: Record(r)) -> Ops(r) {
  let identity = new_identity()
  let Parts(fields:, construct:, checks:) = record.parts(identity, 1)
  // This runs on every use, so the names become a list only for a message.
  case distinct(fields), checks {
    True, [] -> Nil
    _, _ -> {
      let names = names(fields)
      ensure_record(names, {
        use <- option.lazy_or(repeated_field(names))
        misplaced_check(checks, names)
      })
    }
  }
  let make = fn(values) { construct(Row(identity, cells(values))) }
  Ops(
    text_encode: None,
    encode: fn(item) {
      use Nil <- result.try(
        run_checks(checks, item)
        |> result.map_error(fn(failure) {
          EncodeError([Field(failure.0)], Custom(failure.1))
        }),
      )
      encode_members(fields, item, []) |> result.map(value.Object)
    },
    decode: fn(raw) {
      case raw {
        value.Object(present) -> {
          use #(values, used) <- result.try(decode_members(
            fields,
            present,
            [],
            0,
          ))
          use Nil <- result.try(case used == list.length(present) {
            True -> Ok(Nil)
            // A member was not used: name it, as an unknown or repeated key.
            False -> check_members(present, names(fields), [])
          })
          checked(make(values), checks)
        }
        _ -> fail(ExpectedObject)
      }
    },
    native_decode: fn(raw) {
      case native.size(raw) {
        Error(Nil) -> fail(ExpectedObject)
        Ok(present) -> {
          use #(values, used) <- result.try(decode_native_members(
            fields,
            raw,
            [],
            0,
          ))
          use Nil <- result.try(case used == present {
            True -> Ok(Nil)
            // A member was not used: only now are the names needed.
            False -> {
              use present <- result.try(native_keys(raw))
              check_native_members(present, names(fields))
            }
          })
          checked(make(values), checks)
        }
      }
    },
    definition: fn() {
      use <- inside_a_record
      // Every field is described before one without a schema ends it, so a
      // mistake in a later field is found too.
      list.map(fields, fn(field) {
        use schema <- result.map(field.definition())
        tree.PropertySchema(field.name, field.missing == None, schema)
      })
      |> all_described
      |> result.map(tree.ObjectSchema)
    },
    placeholder: fn() {
      make(list.map(fields, fn(field) { field.placeholder() }))
    },
  )
}

fn names(fields: List(Member(r))) -> List(String) {
  list.map(fields, fn(field) { field.name })
}

/// The first field name listed twice, as a mistake.
@internal
pub fn repeated_field(names: List(String)) -> Option(DefinitionError) {
  first_repeated(names, set.new()) |> option.map(DuplicateFieldName)
}

fn misplaced_check(
  checks: List(Check(r)),
  names: List(String),
) -> Option(DefinitionError) {
  list.find(checks, fn(check) { !list.contains(names, check.at) })
  |> option.from_result
  |> option.map(fn(check) { CheckAtNoField(check.at) })
}

/// Whether no two fields share a name. Comparing each field with the later
/// ones needs no memory, but its time grows with the square of their number.
fn distinct(fields: List(Member(r))) -> Bool {
  case list.drop(fields, 64) {
    [] -> distinct_few(fields)
    _ -> first_repeated(names(fields), set.new()) == None
  }
}

fn distinct_few(fields: List(Member(r))) -> Bool {
  case fields {
    [] -> True
    [field, ..rest] -> !names_field(rest, field.name) && distinct_few(rest)
  }
}

fn names_field(fields: List(Member(r)), name: String) -> Bool {
  case fields {
    [] -> False
    [field, ..rest] -> field.name == name || names_field(rest, name)
  }
}

fn encode_members(
  members: List(Member(r)),
  item: r,
  done: List(#(String, Value)),
) -> Result(List(#(String, Value)), EncodeError) {
  case members {
    [] -> Ok(list.reverse(done))
    [member, ..rest] ->
      case member.encode(item) {
        Ok(Some(encoded)) ->
          encode_members(rest, item, [#(member.name, encoded), ..done])
        Ok(None) -> encode_members(rest, item, done)
        Error(error) -> Error(error) |> at_encode(Field(member.name))
      }
  }
}

fn decode_members(
  members: List(Member(r)),
  present: List(#(String, Value)),
  done: List(Dynamic),
  used: Int,
) -> Result(#(List(Dynamic), Int), DecodeError) {
  case members {
    [] -> Ok(#(list.reverse(done), used))
    [member, ..rest] ->
      case list.key_find(present, member.name), member.missing {
        Ok(raw), _ ->
          case member.decode(raw) {
            Ok(item) -> decode_members(rest, present, [item, ..done], used + 1)
            Error(error) -> Error(error) |> at_decode(Field(member.name))
          }
        Error(Nil), Some(item) ->
          decode_members(rest, present, [item, ..done], used)
        Error(Nil), None ->
          Error(DecodeError([Field(member.name)], MissingField))
      }
  }
}

fn decode_native_members(
  members: List(Member(r)),
  raw: native.Raw,
  done: List(Dynamic),
  used: Int,
) -> Result(#(List(Dynamic), Int), DecodeError) {
  case members {
    [] -> Ok(#(list.reverse(done), used))
    [member, ..rest] ->
      case native.field(raw, member.name), member.missing {
        Ok(found), _ ->
          case member.native_decode(found) {
            Ok(item) ->
              decode_native_members(rest, raw, [item, ..done], used + 1)
            Error(error) -> Error(error) |> at_decode(Field(member.name))
          }
        Error(Nil), Some(item) ->
          decode_native_members(rest, raw, [item, ..done], used)
        Error(Nil), None ->
          Error(DecodeError([Field(member.name)], MissingField))
      }
  }
}

/// The field and the message of the first check that fails.
fn run_checks(
  checks: List(Check(r)),
  item: r,
) -> Result(Nil, #(String, String)) {
  use check <- list.try_each(checks)
  check.run(item)
  |> result.map_error(fn(message) { #(check.at, message) })
}

fn checked(item: r, checks: List(Check(r))) -> Result(r, DecodeError) {
  run_checks(checks, item)
  |> result.map_error(fn(failure) {
    DecodeError([Field(failure.0)], Custom(failure.1))
  })
  |> result.replace(item)
}

fn check_members(
  members: List(#(String, Value)),
  names: List(String),
  seen: List(String),
) -> Result(Nil, DecodeError) {
  case members {
    [] -> Ok(Nil)
    [#(name, _), ..rest] ->
      case list.contains(seen, name), list.contains(names, name) {
        True, _ -> Error(DecodeError([Field(name)], DuplicateField))
        _, False -> Error(DecodeError([Field(name)], UnknownField))
        False, True -> check_members(rest, names, [name, ..seen])
      }
  }
}

fn native_keys(raw: native.Raw) -> Result(List(String), DecodeError) {
  native.keys(raw) |> result.replace_error(DecodeError([], ExpectedObject))
}

fn check_native_members(
  names: List(String),
  allowed: List(String),
) -> Result(Nil, DecodeError) {
  case names {
    [] -> Ok(Nil)
    [name, ..rest] ->
      case list.contains(allowed, name) {
        True -> check_native_members(rest, allowed)
        False -> Error(DecodeError([Field(name)], UnknownField))
      }
  }
}

// --- unions ------------------------------------------------------------------

/// The variants of a union under construction; see `union`.
pub opaque type Union(t) {
  Union(
    // In declaration order.
    variants: List(Variant(t)),
    select: fn(t) -> Tagged(t),
    defect: Option(DefinitionError),
  )
}

/// A case of a union. One closure holds the payload codec once and builds
/// the variant's operations when the union is used.
type Variant(t) {
  Variant(
    tag: String,
    token: Identity,
    has_payload: Bool,
    ops: fn() -> VariantOps(t),
  )
}

type VariantOps(t) {
  VariantOps(
    // The payload of a value this variant tagged; see `encode_union`.
    encode: fn(Dynamic) -> Result(Value, EncodeError),
    decode: fn(Value) -> Result(t, DecodeError),
    native_decode: fn(native.Raw) -> Result(t, DecodeError),
    definition: fn() -> Result(Tree, List(Unopened)),
    placeholder: fn() -> t,
  )
}

/// A value of a union with its tag, made by the function that `variant` or
/// `unit_variant` passes on.
pub opaque type Tagged(t) {
  Tagged(token: Identity, payload: Option(Dynamic))
}

/// A variant's identity: an Erlang reference or a JavaScript symbol, unique
/// across runtimes and nodes, that ties a tagged value to the variant that
/// tagged it.
type Identity

@external(erlang, "erlang", "make_ref")
@external(javascript, "../../json_blueprint_ffi.mjs", "identity")
fn new_identity() -> Identity

@external(erlang, "json_blueprint_ffi", "coerce")
@external(javascript, "../../json_blueprint_ffi.mjs", "coerce")
fn coerce(item: a) -> b

/// A codec for a sum type. Each case is a `variant` with a payload or a
/// `unit_variant` without one, and `match` maps each value to its case:
///
/// ```gleam
/// codec.union({
///   use circle <- codec.variant("circle", codec.int(), Circle)
///   use square <- codec.variant("square", codec.int(), Square)
///   use empty <- codec.unit_variant("empty", Empty)
///   codec.match(fn(shape) {
///     case shape {
///       Circle(radius) -> circle(radius)
///       Square(side) -> square(side)
///       Empty -> empty
///     }
///   })
/// })
/// ```
///
/// The JSON is `{"tag": "circle", "value": 2}`; a unit variant has no
/// `"value"`. Gleam checks the `case` for exhaustiveness. A repeated tag or a
/// union with no variants is a definition mistake.
///
/// `match` must return only what this union's own `variant` and
/// `unit_variant` pass on. A value tagged by another union's tagging function
/// or tagged value, such as one captured from an enclosing union, panics when
/// it is encoded, and `schema` cannot see it. A payload is encoded when the
/// union encodes the value `match` returned, not when a tagging function is
/// called, in `match` or elsewhere in the union block.
pub fn union(variants: Union(t)) -> Codec(t) {
  let Union(variants:, select:, defect:) = variants
  ensure(case variants {
    [] -> Some(EmptyUnion)
    _ -> defect
  })
  never_null(fn() {
    Ops(
      text_encode: None,
      encode: fn(item) { encode_union(variants, select(item)) },
      decode: fn(raw) { decode_union(variants, raw) },
      native_decode: fn(raw) { decode_native_union(variants, raw) },
      definition: fn() { union_schema(variants) },
      placeholder: fn() {
        case variants {
          [first, ..] -> first.ops().placeholder()
          [] -> definition_panic(EmptyUnion)
        }
      },
    )
  })
}

/// A case of a union whose JSON carries a payload. `next` receives the
/// function that tags a payload as this case, for use in `match`.
pub fn variant(
  tag: String,
  of payload: Codec(p),
  construct construct: fn(p) -> t,
  then next: fn(fn(p) -> Tagged(t)) -> Union(t),
) -> Union(t) {
  // The tagging function holds only the token, never the payload codec,
  // which the variant holds once.
  let token = new_identity()
  let rest = next(fn(item) { Tagged(token, Some(coerce(item))) })
  add_variant(
    rest,
    Variant(tag, token, True, fn() {
      let payload_ops = ops(payload)
      VariantOps(
        // `encode_union` checked the token, so the value is a `p`.
        encode: fn(item) { payload_ops.encode(coerce(item)) },
        decode: fn(raw) { payload_ops.decode(raw) |> result.map(construct) },
        native_decode: fn(raw) {
          payload_ops.native_decode(raw) |> result.map(construct)
        },
        definition: payload_ops.definition,
        placeholder: fn() { construct(payload_ops.placeholder()) },
      )
    }),
  )
}

/// A case of a union without a payload, such as `Empty`. `next` receives the
/// tagged value, for use in `match`.
pub fn unit_variant(
  tag: String,
  value item: t,
  then next: fn(Tagged(t)) -> Union(t),
) -> Union(t) {
  let token = new_identity()
  let rest = next(Tagged(token, None))
  add_variant(
    rest,
    Variant(tag, token, False, fn() {
      VariantOps(
        encode: fn(_) { Ok(value.Null) },
        decode: fn(_) { Ok(item) },
        native_decode: fn(_) { Ok(item) },
        definition: fn() { Error([]) },
        placeholder: fn() { item },
      )
    }),
  )
}

/// The end of a union: the function that maps each value to its case,
/// using the tagging functions and tagged values this union passed on.
pub fn match(encode: fn(t) -> Tagged(t)) -> Union(t) {
  Union([], encode, None)
}

fn add_variant(rest: Union(t), variant: Variant(t)) -> Union(t) {
  let tag = variant.tag
  let repeated = list.any(rest.variants, fn(other) { other.tag == tag })
  let defect = case rest.defect, repeated {
    Some(_), _ -> rest.defect
    None, True -> Some(DuplicateTag(tag))
    None, False -> None
  }
  Union([variant, ..rest.variants], rest.select, defect)
}

fn find_variant(
  variants: List(Variant(t)),
  tag: String,
) -> Result(Variant(t), Nil) {
  list.find(variants, fn(variant) { variant.tag == tag })
}

fn encode_union(
  variants: List(Variant(t)),
  tagged: Tagged(t),
) -> Result(Value, EncodeError) {
  let Tagged(token, payload) = tagged
  case list.find(variants, fn(variant) { variant.token == token }), payload {
    Ok(Variant(tag:, has_payload: False, ..)), None ->
      Ok(value.Object([#("tag", value.String(tag))]))
    Ok(Variant(tag:, has_payload: True, ops:, ..)), Some(item) ->
      case ops().encode(item) {
        Ok(encoded) ->
          Ok(
            value.Object([
              #("tag", value.String(tag)),
              #("value", encoded),
            ]),
          )
        Error(error) -> Error(error) |> at_encode(Field("value"))
      }
    _, _ -> foreign_tag_panic(variants)
  }
}

/// A tagging function or tagged value belongs to the union whose `variant`
/// or `unit_variant` passed it on.
fn foreign_tag_panic(variants: List(Variant(t))) -> b {
  panic as {
    "json_blueprint: the union with tags "
    <> string.join(list.map(variants, fn(variant) { quote(variant.tag) }), ", ")
    <> " was given a value tagged by a tagging function or tagged value from "
    <> "another codec.union; in `match`, use only what this union's "
    <> "`variant` and `unit_variant` pass on"
  }
}

fn union_schema(variants: List(Variant(t))) -> Result(Tree, List(Unopened)) {
  // Every variant is described before one without a schema ends the union, so
  // a mistake in a later one is found too.
  list.map(variants, fn(variant) {
    case variant.has_payload {
      True ->
        variant.ops().definition()
        |> result.map(fn(payload) {
          tree.VariantSchema(variant.tag, Some(payload))
        })
      False -> Ok(tree.VariantSchema(variant.tag, None))
    }
  })
  |> all_described
  |> result.map(tree.UnionSchema)
}

fn decode_union(
  variants: List(Variant(t)),
  raw: Value,
) -> Result(t, DecodeError) {
  case raw {
    value.Object(members) -> {
      use Nil <- result.try(check_members(members, ["tag", "value"], []))
      case list.key_find(members, "tag") {
        Error(Nil) -> Error(DecodeError([Field("tag")], MissingField))
        Ok(value.String(tag)) ->
          case find_variant(variants, tag) {
            Error(Nil) -> Error(DecodeError([Field("tag")], UnknownTag))
            Ok(variant) ->
              case variant.has_payload, list.key_find(members, "value") {
                True, Ok(payload) ->
                  variant.ops().decode(payload)
                  |> at_decode(Field("value"))
                True, Error(Nil) ->
                  Error(DecodeError([Field("value")], MissingField))
                False, Ok(_) ->
                  Error(DecodeError([Field("value")], UnknownField))
                False, Error(Nil) -> variant.ops().decode(value.Null)
              }
          }
        Ok(_) -> Error(DecodeError([Field("tag")], ExpectedString))
      }
    }
    _ -> fail(ExpectedObject)
  }
}

fn decode_native_union(
  variants: List(Variant(t)),
  raw: native.Raw,
) -> Result(t, DecodeError) {
  use names <- result.try(native_keys(raw))
  use Nil <- result.try(check_native_members(names, ["tag", "value"]))
  use tag_raw <- result.try(
    native.field(raw, "tag")
    |> result.replace_error(DecodeError([Field("tag")], MissingField)),
  )
  use tag <- result.try(
    native.string(tag_raw)
    |> result.replace_error(DecodeError([Field("tag")], ExpectedString)),
  )
  use variant <- result.try(
    find_variant(variants, tag)
    |> result.replace_error(DecodeError([Field("tag")], UnknownTag)),
  )
  case variant.has_payload, native.field(raw, "value") {
    True, Ok(payload) ->
      variant.ops().native_decode(payload)
      |> at_decode(Field("value"))
    True, Error(Nil) -> Error(DecodeError([Field("value")], MissingField))
    False, Ok(_) -> Error(DecodeError([Field("value")], UnknownField))
    False, Error(Nil) -> variant.ops().native_decode(raw)
  }
}

// --- formats -----------------------------------------------------------------

/// The formats of a codec under construction; see `formats`.
pub opaque type Formats(t) {
  Formats(formats: List(Format(t)), select: fn(t) -> Tagged(t))
}

/// A format: a union variant without a tag. Its identity ties a value to it,
/// and one closure holds its codec once.
type Format(t) {
  Format(token: Identity, accepts_null: Bool, ops: fn() -> VariantOps(t))
}

/// A codec over a set of formats: it reads a document in any format it
/// lists and writes each value in the format the value is in, so a value
/// read in one format is written back in that format, with nothing lost.
/// Each `format` gives a codec and the constructor of your type that holds
/// what it reads, and `format_of` maps each value to its format:
///
/// ```gleam
/// codec.formats({
///   use v1 <- codec.format(v1_codec(), NoteV1)
///   use v2 <- codec.format(v2_codec(), NoteV2)
///   codec.format_of(fn(note) {
///     case note {
///       NoteV1(note) -> v1(note)
///       NoteV2(note) -> v2(note)
///     }
///   })
/// })
/// ```
///
/// Your type is a union of its formats, so a value names its format and
/// cannot hold what its format does not write; a new value is written in
/// the format of the constructor that built it. This is how a format
/// changes readers first: one release reads the old and the new format and
/// builds new values in the old one, and a later release builds them in
/// the new one.
///
/// The JSON is the format's own, with no envelope, and the schema is
/// `{"anyOf": [...]}` of the formats' schemas, in the listed order; a
/// single format's schema is that format's. Decoding tries the formats in
/// the listed order and keeps the first that reads the document. When none
/// does, the failure is `NoMatchingFormat` with each format's failure.
///
/// No document may match two formats, so the format a document is in is
/// never a matter of order. Formats that can match one document, such as a
/// format listed twice or a record and the same record with an optional
/// field more, are the definition mistake `OverlappingFormats`, and no
/// formats at all is `EmptyFormats`. The check reads the formats' schemas
/// and is exact except between an integer and a range of non-integer
/// numbers, which it takes to overlap. A format without a schema, because it
/// holds a `custom` without one or a `recursive`, cannot be compared with the
/// others; the format set then has no schema either, and the first listed
/// format that reads a document wins.
///
/// The check runs once, when the set is built, and costs about as much as
/// describing every format. Keep the codec instead of building it for each
/// conversion, also when the set is inside a union or a record.
///
/// As in `union`, `format_of` must return only what this set's `format`
/// passes on; a value tagged by another `union` or `formats` panics when it
/// is encoded.
pub fn formats(formats: Formats(t)) -> Codec(t) {
  or_stop(try_formats(formats))
}

/// `formats` for a set with a format known only when the program runs, such as
/// `contract.value_codec` of a loaded contract: an empty set or two formats
/// that can match one document are an error. A mistake inside a record of a
/// format still panics.
pub fn try_formats(formats: Formats(t)) -> Result(Codec(t), DefinitionError) {
  // Checked here, once: a schema comparison on every use costs more than the
  // conversion itself.
  let definitions = format_definitions(formats.formats)
  case formats_defect(list.map(definitions, option.from_result)) {
    Some(error) -> Error(error)
    None -> Ok(sound_formats(formats))
  }
}

fn sound_formats(formats: Formats(t)) -> Codec(t) {
  let Formats(formats:, select:) = formats
  let accepts_null = list.any(formats, fn(found) { found.accepts_null })
  Codec(accepts_null, fn() {
    Ops(
      text_encode: None,
      encode: fn(item) { encode_format(formats, select(item)) },
      decode: fn(raw) {
        decode_formats(formats, fn(found) { found.ops().decode(raw) }, [])
      },
      native_decode: fn(raw) {
        decode_formats(
          formats,
          fn(found) { found.ops().native_decode(raw) },
          [],
        )
      },
      definition: fn() {
        format_definitions(formats)
        |> all_described
        |> result.map(formats_schema)
      },
      placeholder: fn() {
        case formats {
          [first, ..] -> first.ops().placeholder()
          [] -> definition_panic(EmptyFormats)
        }
      },
    )
  })
}

/// A format of a format set: `codec` reads and writes it, and `construct`
/// makes your value from what it reads. `next` receives the function that
/// puts a value in this format, for use in `format_of`.
pub fn format(
  of codec: Codec(p),
  construct construct: fn(p) -> t,
  then next: fn(fn(p) -> Tagged(t)) -> Formats(t),
) -> Formats(t) {
  // As in `variant`, the function passed on holds only the token.
  let token = new_identity()
  let rest = next(fn(item) { Tagged(token, Some(coerce(item))) })
  let found =
    Format(token, codec.accepts_null, fn() {
      let format_ops = ops(codec)
      VariantOps(
        // `encode_format` checked the token, so the value is a `p`.
        encode: fn(item) { format_ops.encode(coerce(item)) },
        decode: fn(raw) { format_ops.decode(raw) |> result.map(construct) },
        native_decode: fn(raw) {
          format_ops.native_decode(raw) |> result.map(construct)
        },
        definition: format_ops.definition,
        placeholder: fn() { construct(format_ops.placeholder()) },
      )
    })
  Formats([found, ..rest.formats], rest.select)
}

/// The end of a format set: the function that gives each value's format,
/// using the functions this set's `format` passed on.
pub fn format_of(select: fn(t) -> Tagged(t)) -> Formats(t) {
  Formats([], select)
}

fn encode_format(
  formats: List(Format(t)),
  tagged: Tagged(t),
) -> Result(Value, EncodeError) {
  let Tagged(token, payload) = tagged
  case list.find(formats, fn(found) { found.token == token }), payload {
    Ok(found), Some(item) -> found.ops().encode(item)
    _, _ ->
      panic as {
        "json_blueprint: a codec.formats was given a value tagged by another "
        <> "codec.union or codec.formats; in `format_of`, use only what this "
        <> "set's `format` passes on"
      }
  }
}

fn decode_formats(
  formats: List(Format(t)),
  read: fn(Format(t)) -> Result(t, DecodeError),
  failures: List(DecodeError),
) -> Result(t, DecodeError) {
  case formats {
    [] -> fail(NoMatchingFormat(list.reverse(failures)))
    [found, ..rest] ->
      case read(found) {
        Ok(item) -> Ok(item)
        Error(failure) -> decode_formats(rest, read, [failure, ..failures])
      }
  }
}

fn formats_schema(schemas: List(Tree)) -> Tree {
  case schemas {
    [single] -> single
    _ -> tree.FormatsSchema(schemas)
  }
}

fn format_definitions(
  formats: List(Format(t)),
) -> List(Result(Tree, List(Unopened))) {
  list.map(formats, fn(found) { found.ops().definition() })
}

/// No formats, or two formats that can match one document.
fn formats_defect(schemas: List(Option(Tree))) -> Option(DefinitionError) {
  case schemas {
    [] -> Some(EmptyFormats)
    _ ->
      first_overlap(schemas, 0)
      |> option.map(fn(pair) { OverlappingFormats(pair.0, pair.1) })
  }
}

/// The positions of the first two known schemas, in the listed order, that
/// the disjointness check cannot keep apart. `None` is a format without a
/// schema, which cannot be compared.
@internal
pub fn first_overlap(
  schemas: List(Option(Tree)),
  index: Int,
) -> Option(#(Int, Int)) {
  case schemas {
    [] -> None
    [None, ..rest] -> first_overlap(rest, index + 1)
    [Some(first), ..rest] -> {
      let found =
        list.index_map(rest, fn(other, offset) { #(other, offset) })
        |> list.find(fn(pair) {
          case pair.0 {
            Some(other) -> !disjoint(first, other)
            None -> False
          }
        })
      case found {
        Ok(#(_, offset)) -> Some(#(index, index + 1 + offset))
        Error(Nil) -> first_overlap(rest, index + 1)
      }
    }
  }
}

/// A nullable of `inner`, or `inner` itself when it already accepts `null`.
@internal
pub fn nullable_tree(inner: Tree) -> Tree {
  case tree_accepts_null(inner) {
    True -> inner
    False -> tree.NullableSchema(inner)
  }
}

/// Whether a schema accepts `null`, so `nullable` of its codec is a mistake.
fn tree_accepts_null(node: Tree) -> Bool {
  case node {
    tree.DescribedSchema(_, inner) -> tree_accepts_null(inner)
    tree.NullableSchema(_) | tree.AnySchema -> True
    tree.FormatsSchema(formats) -> list.any(formats, tree_accepts_null)
    _ -> False
  }
}

/// Whether no JSON value matches both schemas. `False` when it cannot tell:
/// only an integer schema against a number range with no integer in it is
/// disjoint and still `False`.
fn disjoint(left: Tree, right: Tree) -> Bool {
  case left, right {
    tree.DescribedSchema(_, inner), _ -> disjoint(inner, right)
    _, tree.DescribedSchema(_, inner) -> disjoint(left, inner)
    tree.AnySchema, _ | _, tree.AnySchema -> False
    tree.FormatsSchema(formats), _ -> list.all(formats, disjoint(_, right))
    _, tree.FormatsSchema(formats) -> list.all(formats, disjoint(left, _))
    tree.NullableSchema(inner), _ ->
      !tree_accepts_null(right) && disjoint(inner, right)
    _, tree.NullableSchema(inner) ->
      !tree_accepts_null(left) && disjoint(left, inner)
    tree.UnionSchema(variants), _ ->
      list.all(variants, fn(found) { disjoint(variant_object(found), right) })
    _, tree.UnionSchema(variants) ->
      list.all(variants, fn(found) { disjoint(left, variant_object(found)) })
    tree.StringEnumSchema(labels), tree.StringEnumSchema(others) ->
      !list.any(labels, list.contains(others, _))
    tree.StringSchema, tree.StringSchema
    | tree.StringSchema, tree.StringEnumSchema(_)
    | tree.StringEnumSchema(_), tree.StringSchema
    -> False
    tree.BoolSchema, tree.BoolSchema -> False
    tree.ListSchema(_), tree.ListSchema(_) -> False
    tree.ListSchema(items), tree.PairSchema(first, second)
    | tree.PairSchema(first, second), tree.ListSchema(items)
    -> disjoint(items, first) || disjoint(items, second)
    tree.PairSchema(first, second), tree.PairSchema(other_first, other_second)
    -> disjoint(first, other_first) || disjoint(second, other_second)
    tree.ObjectSchema(properties), tree.ObjectSchema(others) ->
      objects_disjoint(properties, others)
    _, _ ->
      case number_interval(left), number_interval(right) {
        Ok(#(lower, upper)), Ok(#(other_lower, other_upper)) ->
          number.compare(upper, other_lower) == order.Lt
          || number.compare(other_upper, lower) == order.Lt
        _, _ -> kind(left) != kind(right)
      }
  }
}

/// Two closed objects share a document unless a member one requires is not
/// a property of the other, or a member either requires has disjoint
/// schemas: the members neither requires can be left out.
fn objects_disjoint(
  properties: List(tree.PropertySchema),
  others: List(tree.PropertySchema),
) -> Bool {
  list.append(properties, others)
  |> list.filter(fn(property) { property.required })
  |> list.any(fn(property) {
    let name = property.name
    case
      list.find(properties, fn(found) { found.name == name }),
      list.find(others, fn(found) { found.name == name })
    {
      Ok(found), Ok(other) -> disjoint(found.schema, other.schema)
      _, _ -> True
    }
  })
}

/// A union variant as the closed object it is in a document.
fn variant_object(variant: tree.VariantSchema) -> Tree {
  let tag =
    tree.PropertySchema("tag", True, tree.StringEnumSchema([variant.tag]))
  case variant.payload {
    None -> tree.ObjectSchema([tag])
    Some(payload) ->
      tree.ObjectSchema([tag, tree.PropertySchema("value", True, payload)])
  }
}

/// The bounds of a numeric range.
fn number_interval(node: Tree) -> Result(#(Number, Number), Nil) {
  case node {
    tree.NumberRangeSchema(minimum, maximum) -> Ok(#(minimum, maximum))
    tree.IntegerRangeSchema(minimum, maximum) ->
      case number.from_int(minimum), number.from_int(maximum) {
        Ok(lower), Ok(upper) -> Ok(#(lower, upper))
        _, _ -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

/// The JSON type a schema's values have, after descriptions, nullables,
/// unions and format sets are taken apart by `disjoint`.
fn kind(node: Tree) -> String {
  case node {
    tree.StringSchema | tree.StringEnumSchema(_) -> "string"
    tree.IntSchema
    | tree.NumberSchema
    | tree.IntegerRangeSchema(_, _)
    | tree.NumberRangeSchema(_, _) -> "number"
    tree.BoolSchema -> "boolean"
    tree.ListSchema(_) | tree.PairSchema(_, _) -> "array"
    tree.ObjectSchema(_) | tree.UnionSchema(_) -> "object"
    tree.NullableSchema(_) -> "nullable"
    tree.DescribedSchema(_, inner) -> kind(inner)
    tree.AnySchema | tree.FormatsSchema(_) -> "any"
  }
}

// --- mapping -----------------------------------------------------------------

/// Convert a codec to another type with total conversions in both
/// directions, such as `map(codec.string(), decode: Email, encode: fn(e) {
/// e.address })`. The schema is unchanged.
pub fn map(
  codec: Codec(a),
  decode from: fn(a) -> b,
  encode to: fn(b) -> a,
) -> Codec(b) {
  Codec(codec.accepts_null, fn() {
    let codec_ops = ops(codec)
    let encode_inner = codec_ops.encode
    let decode_inner = codec_ops.decode
    let decode_native_inner = codec_ops.native_decode
    let inner_placeholder = codec_ops.placeholder
    Ops(
      text_encode: None,
      encode: fn(item) { encode_inner(to(item)) },
      decode: fn(raw) { decode_inner(raw) |> result.map(from) },
      native_decode: fn(raw) { decode_native_inner(raw) |> result.map(from) },
      definition: codec_ops.definition,
      placeholder: fn() { from(inner_placeholder()) },
    )
  })
}

/// Like `map`, with conversions that may fail with a message. A failure is
/// `Custom(message)` at the codec's path. `placeholder` is any value of `b`,
/// used where a value is needed without input, as `decode.failure` does.
///
/// Over a whole record, the path of a failure is the record's own, `[]` at
/// the root. To report a check across fields at the field it concerns, use
/// `verify`.
pub fn try_map(
  codec: Codec(a),
  decode from: fn(a) -> Result(b, String),
  encode to: fn(b) -> Result(a, String),
  placeholder placeholder: b,
) -> Codec(b) {
  Codec(codec.accepts_null, fn() {
    let codec_ops = ops(codec)
    let encode_inner = codec_ops.encode
    let decode_inner = codec_ops.decode
    let decode_native_inner = codec_ops.native_decode
    Ops(
      text_encode: None,
      encode: fn(item) {
        case to(item) {
          Ok(inner) -> encode_inner(inner)
          Error(message) -> refuse(Custom(message))
        }
      },
      decode: fn(raw) {
        use inner <- result.try(decode_inner(raw))
        from(inner)
        |> result.map_error(fn(message) { DecodeError([], Custom(message)) })
      },
      native_decode: fn(raw) {
        use inner <- result.try(decode_native_inner(raw))
        from(inner)
        |> result.map_error(fn(message) { DecodeError([], Custom(message)) })
      },
      definition: codec_ops.definition,
      placeholder: fn() { placeholder },
    )
  })
}

/// A codec from your own functions over `Value`. `schema` is its schema, or
/// `None` when it has none, in which case `schema` returns `UnknownSchema`
/// and so does every codec built from this one. Take the schema from the
/// codec whose JSON yours matches, such as
/// `option.from_result(codec.schema(codec.string()))`, or from a contract
/// with `contract.schema`. Build errors with `decode_failure` and
/// `encode_failure`, or return those of other codecs. `placeholder` is any
/// value of `a`.
pub fn custom(
  encode encode: fn(a) -> Result(Value, EncodeError),
  decode decode: fn(Value) -> Result(a, DecodeError),
  schema schema: Option(Schema),
  placeholder placeholder: a,
) -> Codec(a) {
  custom_with(encode:, decode:, schema:, placeholder: fn() { placeholder })
}

/// `custom` with a placeholder built only when it is asked for.
@internal
pub fn custom_with(
  encode encode: fn(a) -> Result(Value, EncodeError),
  decode decode: fn(Value) -> Result(a, DecodeError),
  schema schema: Option(Schema),
  placeholder placeholder: fn() -> a,
) -> Codec(a) {
  let accepts_null = case schema {
    Some(found) -> tree_accepts_null(found.tree)
    None -> False
  }
  Codec(accepts_null, fn() {
    Ops(
      text_encode: None,
      encode:,
      decode:,
      native_decode: fn(raw) {
        use raw <- result.try(native_value(raw))
        decode(raw)
      },
      definition: fn() {
        case schema {
          Some(found) -> Ok(found.tree)
          None -> Error([])
        }
      },
      placeholder:,
    )
  })
}

/// The first definition mistake in a schema tree. Every `Schema` that this
/// package hands out passes.
@internal
pub fn validate_tree(schema: Tree) -> Result(Nil, DefinitionError) {
  case schema {
    tree.DescribedSchema(_, inner)
    | tree.ListSchema(inner)
    | tree.NullableSchema(inner) -> validate_tree(inner)
    tree.StringSchema
    | tree.IntSchema
    | tree.NumberSchema
    | tree.BoolSchema
    | tree.AnySchema -> Ok(Nil)
    tree.StringEnumSchema([]) -> Error(EmptyEnum)
    tree.StringEnumSchema(labels) ->
      case first_repeated(labels, set.new()) {
        Some(label) -> Error(DuplicateEnumLabel(label))
        None -> Ok(Nil)
      }
    tree.PairSchema(left, right) -> {
      use Nil <- result.try(validate_tree(left))
      validate_tree(right)
    }
    tree.ObjectSchema(properties) -> {
      let names = list.map(properties, fn(property) { property.name })
      case first_repeated(names, set.new()) {
        Some(name) -> Error(DuplicateFieldName(name))
        None ->
          list.try_each(properties, fn(property) {
            validate_tree(property.schema)
          })
      }
    }
    tree.UnionSchema([]) -> Error(EmptyUnion)
    tree.UnionSchema(variants) -> {
      let tags = list.map(variants, fn(variant) { variant.tag })
      case first_repeated(tags, set.new()) {
        Some(tag) -> Error(DuplicateTag(tag))
        None ->
          list.try_each(variants, fn(variant) {
            case variant.payload {
              Some(payload) -> validate_tree(payload)
              None -> Ok(Nil)
            }
          })
      }
    }
    tree.IntegerRangeSchema(minimum, maximum) if minimum > maximum ->
      Error(ReversedIntegerBounds(minimum, maximum))
    tree.IntegerRangeSchema(_, _) -> Ok(Nil)
    tree.NumberRangeSchema(minimum, maximum) ->
      case number.compare(minimum, maximum) {
        order.Gt -> Error(ReversedNumberBounds(minimum, maximum))
        _ -> Ok(Nil)
      }
    tree.FormatsSchema([]) -> Error(EmptyFormats)
    tree.FormatsSchema(formats) -> {
      use Nil <- result.try(list.try_each(formats, validate_tree))
      case first_overlap(list.map(formats, Some), 0) {
        Some(#(first, second)) -> Error(OverlappingFormats(first, second))
        None -> Ok(Nil)
      }
    }
  }
}

fn first_repeated(items: List(String), seen: Set(String)) -> Option(String) {
  case items {
    [] -> None
    [item, ..rest] ->
      case set.contains(seen, item) {
        True -> Some(item)
        False -> first_repeated(rest, set.insert(seen, item))
      }
  }
}

// --- rendering ---------------------------------------------------------------

/// Render a decode error as text such as
/// `$["user"]["age"]: integer outside range 0 to 150`. The library writes the
/// path and the text of its own reasons, which contain no input values and no
/// unknown or repeated keys from the input. A `Custom(message)` renders as
/// the message, verbatim, such as `$["total"]: total 4 differs from 3`, so
/// leave input values out of the messages that must not show them. An empty
/// message renders as `custom validation failed`.
pub fn describe_decode_error(error: DecodeError) -> String {
  describe_failure(error.path, error.reason)
}

/// Render an encode error as text such as
/// `$["role"]: value is not in the enum`, like `describe_decode_error`.
pub fn describe_encode_error(error: EncodeError) -> String {
  describe_failure(error.path, error.reason)
}

fn describe_failure(path: List(PathSegment), reason: Reason) -> String {
  case reason {
    InvalidJson(error) -> value.describe_parse_error(error)
    // The last segment of these is a key from the input.
    UnknownField | DuplicateField ->
      path_text(list.take(path, list.length(path) - 1))
      <> ": "
      <> describe_reason(reason)
    _ -> path_text(path) <> ": " <> describe_reason(reason)
  }
}

@internal
pub fn path_text(path: List(PathSegment)) -> String {
  list.fold(path, "$", fn(text, segment) {
    case segment {
      Field(name) -> text <> "[" <> json.to_string(json.string(name)) <> "]"
      Index(index) -> text <> "[" <> int.to_string(index) <> "]"
    }
  })
}

fn describe_reason(reason: Reason) -> String {
  case reason {
    InvalidJson(error) -> value.describe_parse_error(error)
    ExpectedString -> "expected a string"
    ExpectedInt -> "expected an integer"
    ExpectedNumber -> "expected a number"
    ExpectedBool -> "expected a boolean"
    ExpectedArray -> "expected an array"
    ExpectedObject -> "expected an object"
    WrongLength(expected, _) ->
      "expected exactly " <> int.to_string(expected) <> " items"
    MissingField -> "missing field"
    UnknownField -> "unknown field"
    DuplicateField -> "duplicate field"
    UnknownEnumLabel -> "unknown enum label"
    UnknownTag -> "unknown tag"
    FloatOutOfRange -> "number outside the float range"
    ContractMismatch -> "the codec's schema differs from the contract's"
    UnknownEnumValue -> "value is not in the enum"
    UnsafeInteger -> "integer outside the JavaScript safe range"
    NonFiniteFloat -> "float is not finite"
    NullInsideNullable -> "the inner value of a nullable encoded as null"
    UnrepresentableNumber(_) -> "number has no exact gleam/json form"
    IntegerOutsideRange(minimum, maximum) ->
      "integer outside range "
      <> int.to_string(minimum)
      <> " to "
      <> int.to_string(maximum)
    NumberOutsideRange(minimum, maximum) ->
      "number outside range "
      <> number.to_string(minimum)
      <> " to "
      <> number.to_string(maximum)
    Custom("") -> "custom validation failed"
    Custom(message) -> message
    NoMatchingFormat(failures) ->
      "in none of the formats ("
      <> {
        list.index_map(failures, fn(failure, index) {
          "format "
          <> int.to_string(index)
          <> ": "
          <> describe_decode_error(failure)
        })
        |> string.join("; ")
      }
      <> ")"
  }
}

/// Render a definition error as text such as `field "name" appears twice`.
pub fn describe_definition_error(error: DefinitionError) -> String {
  case error {
    DuplicateFieldName(name) -> "field " <> quote(name) <> " appears twice"
    CheckAtNoField(name) ->
      "a `verify` reports at " <> quote(name) <> ", which is no field"
    DuplicateTag(tag) -> "union tag " <> quote(tag) <> " appears twice"
    EmptyUnion -> "union has no variants"
    EmptyEnum -> "string enum has no labels"
    DuplicateEnumLabel(label) ->
      "enum label " <> quote(label) <> " appears twice"
    DuplicateEnumValue(label) ->
      "enum label " <> quote(label) <> " repeats the value of an earlier label"
    ReversedIntegerBounds(minimum, maximum) ->
      "integer bounds "
      <> int.to_string(minimum)
      <> " to "
      <> int.to_string(maximum)
      <> " are reversed"
    ReversedNumberBounds(minimum, maximum) ->
      "number bounds "
      <> number.to_string(minimum)
      <> " to "
      <> number.to_string(maximum)
      <> " are reversed"
    UnsafeIntegerBound(bound) ->
      "integer bound "
      <> int.to_string(bound)
      <> " is outside the JavaScript safe range"
    NestedNullable ->
      "nullable wraps a codec whose JSON can already be null, such as "
      <> "another nullable or value()"
    EmptyFormats -> "formats lists no format"
    OverlappingFormats(first, second) ->
      "formats "
      <> int.to_string(first)
      <> " and "
      <> int.to_string(second)
      <> " can match the same document"
  }
}

@internal
pub fn quote(text: String) -> String {
  json.to_string(json.string(text))
}

/// Whether decoding failed because the text exceeded a parse limit, such as
/// the 1 MiB byte limit, rather than being invalid.
pub fn is_limit_exceeded(error: DecodeError) -> Bool {
  case error.reason {
    InvalidJson(parse_error) -> value.is_limit_exceeded(parse_error)
    _ -> False
  }
}

// --- schema documents --------------------------------------------------------

/// The schema as a JSON Schema object, without `$schema`. `AnySchema` is
/// `{}`.
pub fn schema_value(schema: Schema) -> Value {
  tree_value(schema.tree)
}

fn tree_value(schema: Tree) -> Value {
  case schema {
    tree.DescribedSchema(description, tree.DescribedSchema(_, inner)) ->
      tree_value(tree.DescribedSchema(description, inner))
    tree.DescribedSchema(description, inner) -> {
      let assert value.Object(members) = tree_value(inner)
      value.Object([#("description", value.String(description)), ..members])
    }
    tree.StringSchema -> typed("string", [])
    tree.StringEnumSchema(labels) ->
      typed("string", [#("enum", value.Array(list.map(labels, value.String)))])
    tree.IntSchema -> typed("integer", [])
    tree.NumberSchema -> typed("number", [])
    tree.BoolSchema -> typed("boolean", [])
    tree.PairSchema(left, right) ->
      typed("array", [
        #("prefixItems", value.Array([tree_value(left), tree_value(right)])),
        #("minItems", integer(2)),
        #("maxItems", integer(2)),
      ])
    tree.ListSchema(items) -> typed("array", [#("items", tree_value(items))])
    tree.NullableSchema(inner) ->
      value.Object([
        #("anyOf", value.Array([typed("null", []), tree_value(inner)])),
      ])
    tree.ObjectSchema(properties) ->
      closed_object(
        list.map(properties, fn(property) {
          #(property.name, tree_value(property.schema))
        }),
        list.filter_map(properties, fn(property) {
          case property.required {
            True -> Ok(property.name)
            False -> Error(Nil)
          }
        }),
      )
    tree.UnionSchema(variants) ->
      typed("object", [
        #("oneOf", value.Array(list.map(variants, variant_schema_value))),
      ])
    tree.IntegerRangeSchema(minimum, maximum) ->
      typed("integer", [
        #("minimum", integer(minimum)),
        #("maximum", integer(maximum)),
      ])
    tree.NumberRangeSchema(minimum, maximum) ->
      typed("number", [
        #("minimum", value.Number(minimum)),
        #("maximum", value.Number(maximum)),
      ])
    tree.AnySchema -> value.Object([])
    tree.FormatsSchema(formats) ->
      value.Object([#("anyOf", value.Array(list.map(formats, tree_value)))])
  }
}

/// The complete Draft 2020-12 schema document: `schema_value` with `$schema`.
pub fn schema_document(schema: Schema) -> Value {
  let assert value.Object(members) = schema_value(schema)
  value.Object([
    #("$schema", value.String("https://json-schema.org/draft/2020-12/schema")),
    ..members
  ])
}

fn typed(kind: String, members: List(#(String, Value))) -> Value {
  value.Object([#("type", value.String(kind)), ..members])
}

fn integer(item: Int) -> Value {
  let assert Ok(found) = number.from_int(item)
  value.Number(found)
}

fn closed_object(
  properties: List(#(String, Value)),
  required: List(String),
) -> Value {
  typed("object", [
    #("properties", value.Object(properties)),
    #("required", value.Array(list.map(required, value.String))),
    #("additionalProperties", value.Bool(False)),
  ])
}

fn variant_schema_value(variant: tree.VariantSchema) -> Value {
  let tag = #("tag", value.Object([#("const", value.String(variant.tag))]))
  case variant.payload {
    None -> closed_object([tag], ["tag"])
    Some(payload) ->
      closed_object([tag, #("value", tree_value(payload))], ["tag", "value"])
  }
}

/// A codec that `build` makes each time it is used. The one stored closure
/// holds what `build` captures once, so library code that would otherwise
/// capture an input in several closures, such as `contract.value_codec`,
/// keeps the copy promise of ADR 0018. `build` must make the same codec on
/// every call and run no caller callback.
@internal
pub fn deferred(
  accepts_null accepts_null: Bool,
  build build: fn() -> Codec(a),
) -> Codec(a) {
  Codec(accepts_null, fn() { ops(build()) })
}

/// Register compiler-checked generated operations and their checked schema.
/// Generated modules share the strict parser and decode its retained evidence
/// directly. The placeholder stays lazy, as it is for ordinary codecs.
@internal
pub fn generated(
  encode encode: fn(a) -> Result(Value, EncodeError),
  decode decode: fn(Value) -> Result(a, DecodeError),
  strict_decode strict_decode: fn(native.Raw) -> Result(a, DecodeError),
  text_encode text_encode: fn(a) -> Result(String, EncodeError),
  schema schema: Schema,
  placeholder placeholder: fn() -> a,
) -> Codec(a) {
  Codec(tree_accepts_null(schema.tree), fn() {
    Ops(
      text_encode: Some(text_encode),
      encode:,
      decode:,
      native_decode: strict_decode,
      definition: fn() { Ok(schema.tree) },
      placeholder:,
    )
  })
}
