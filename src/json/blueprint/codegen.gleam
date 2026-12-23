//// Codec definitions that run as a `Codec(a)` and compile to a Gleam module
//// with the same encoder, decoders and schema.
////
//// This module is included in `json_blueprint`. Use it in an explicit build
//// task or a test. A `Definition(a)` is built
//// from the same shapes as `json/blueprint/codec`; mappings to your own types
//// name their functions (`named_mapping`, `enum_variant`) because the
//// generated source must call them. `runtime` returns the definition's codec.
//// `compile` returns a `GeneratedModule` whose content the caller writes
//// under `src/`, formats with `gleam format`, and keeps fresh with a test
//// that compiles again and compares. A definition mistake, such as a
//// property named twice, is a `CompileError`.
////
//// Generated modules call `json/blueprint/internal/generated`, whose names
//// json_blueprint keeps stable within a major version. They decode text with
//// the shared strict parser and decode its retained native evidence directly.
//// The codec accessor also retains the specialized text encoder and schema.
//// Text decoding has one path, `decode_<name>_json`, which applies
//// `value.default_limits()`; use `codec.decode_json_with_limits` on the codec
//// accessor for other bounds.
////
//// ```gleam
//// import json/blueprint/codec
//// import json/blueprint/codegen
////
//// pub fn names_definition() -> codegen.Definition(List(String)) {
////   codegen.list(codegen.string())
//// }
////
//// pub fn example() {
////   let assert Ok(["a", "b"]) =
////     codec.decode_json(codegen.runtime(names_definition()), "[\"a\",\"b\"]")
////   // In a build task: write `content` to "src/" <> path.
////   let assert Ok(codegen.GeneratedModule(path:, content:, fingerprint: _)) =
////     codegen.compile("generated/names_codec", "names", names_definition())
////   #(path, content)
//// }
//// ```

import gleam/bit_array
import gleam/crypto
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import json/blueprint/codec
import json/blueprint/codegen/internal/schema_materialize
import json/blueprint/number

// Inspectable definitions for primitives, bounded integers, pairs, lists,
// nullable/optional fields, objects, enums, and named imap mappings.
// Opaque arbitrary Codec closures are intentionally not accepted as compiler
// input because Gleam cannot inspect their source.
pub opaque type Definition(a) {
  Definition(
    codec: codec.Codec(a),
    gleam_type: String,
    lower: fn(String) -> Lowered,
  )
}

/// The properties of an object definition whose record type is `r`, with
/// values of type `a`. `combine` pairs them; `object` closes them.
pub opaque type Properties(r, a) {
  Properties(
    // Continue a record codec of `r` with these properties: `get` reads them
    // from the record and `next` builds the rest from their values.
    build: fn(fn(r) -> a, fn(a) -> codec.Codec(r)) -> codec.Codec(r),
    gleam_type: String,
    names: List(String),
    lower: fn(String) -> Lowered,
  )
}

// Gleam cannot recover a source name from a function value. The caller pairs
// runtime functions with their fully qualified names. Generated compilation
// type-checks the referenced functions, and parity tests check agreement, but
// a same-typed mismatch between either callback and its reference is trusted.
pub opaque type Mapping(a, b) {
  Mapping(
    from: fn(a) -> b,
    to: fn(b) -> a,
    from_reference: String,
    to_reference: String,
  )
}

pub opaque type EnumVariant(a) {
  EnumVariant(label: String, value: a, reference: String)
}

pub type GeneratedModule {
  GeneratedModule(path: String, content: String, fingerprint: String)
}

pub type CompileError {
  InvalidCodecName(String, String)
  InvalidModulePath(String, String)
  InvalidTypeReference(String)
  MissingTypeImport(String)
  InvalidFunctionReference(String)
  ConflictingImportAlias(String, String, String)
  DuplicateSchemaAccessor(String)
  UnsupportedSchemaConstructor(List(String), String)
  NativeNumberUnsupported
  InvalidDefinition(codec.DefinitionError)
  UnknownSchema(String)
}

/// The generated functions of one definition or group of properties. Each
/// function is named `prefix` plus a suffix, which is how a parent calls it.
type Lowered {
  Lowered(
    prefix: String,
    native_supported: Bool,
    declarations: List(String),
    imports: List(String),
    placeholder: String,
  )
}

/// What the four functions of one `Lowered` convert: a Gleam value of
/// `gleam_type`, named `item` in the encoders, to and from a whole JSON value
/// or, for properties, the members of an object.
type Signature {
  Signature(item: String, gleam_type: String, members: Bool)
}

/// The bodies of the four functions, by the suffix of their names.
type Bodies {
  Bodies(
    encode: String,
    decode: String,
    native_encode: String,
    strict_decode: String,
  )
}

fn value_of(gleam_type: String) -> Signature {
  Signature(item: "item", gleam_type:, members: False)
}

fn members_of(gleam_type: String) -> Signature {
  Signature(item: "item", gleam_type:, members: True)
}

/// Bodies that call the four `generated` helpers of one operation.
/// `encode` and `decode` give a call's arguments from the suffix of the
/// function it is in, so that a child is passed by the same suffix.
///
/// The strict decoders consume the evidence of the shared strict parser, the
/// one parser behind `codec.decode_json`.
fn helper_calls(
  operation: String,
  encode: fn(String) -> List(String),
  decode: fn(String) -> List(String),
) -> Bodies {
  Bodies(
    encode: helper_call("encode_" <> operation, encode("_encode")),
    decode: helper_call("decode_" <> operation, decode("_decode")),
    native_encode: helper_call(
      "encode_native_" <> operation,
      encode("_native_encode"),
    ),
    strict_decode: helper_call(
      "decode_strict_" <> operation,
      decode("_strict_decode"),
    ),
  )
}

fn helper_call(helper: String, arguments: List(String)) -> String {
  "  generated." <> helper <> "(" <> string.join(arguments, ", ") <> ")"
}

/// Lower a definition after the children it calls. Types, helper names and
/// child references are selected before emission; caller references and wire
/// literals stay data.
fn lower_with(
  prefix: String,
  children: List(Lowered),
  signature: Signature,
  bodies: Bodies,
  imports: List(String),
  placeholder: String,
) -> Lowered {
  Lowered(
    prefix:,
    native_supported: list.all(children, fn(child) { child.native_supported }),
    declarations: list.append(
      list.flat_map(children, fn(child) { child.declarations }),
      emit_functions(prefix, signature, bodies),
    ),
    imports: list.append(
      imports,
      list.flat_map(children, fn(child) { child.imports }),
    ),
    placeholder:,
  )
}

fn emit_functions(
  prefix: String,
  signature: Signature,
  bodies: Bodies,
) -> List(String) {
  let Signature(item:, gleam_type:, members:) = signature
  let #(raw, wire) = case members {
    True -> #("fields: ", fn(json) { "List(#(String, " <> json <> "))" })
    False -> #("raw: ", fn(json) { json })
  }
  let emit = fn(suffix, argument, output, error, body) {
    "fn "
    <> prefix
    <> suffix
    <> "("
    <> argument
    <> ") -> Result("
    <> output
    <> ", codec."
    <> error
    <> ") {\n"
    <> body
    <> "\n}"
  }
  let item = item <> ": " <> gleam_type
  let value = wire("value.Value")
  let json = wire("json.Json")
  [
    emit("_encode", item, value, "EncodeError", bodies.encode),
    emit("_decode", raw <> value, gleam_type, "DecodeError", bodies.decode),
    emit("_native_encode", item, json, "EncodeError", bodies.native_encode),
    emit(
      "_strict_decode",
      raw <> "native.Raw",
      gleam_type,
      "DecodeError",
      bodies.strict_decode,
    ),
  ]
}

pub fn named_mapping(
  from: fn(a) -> b,
  from_reference: String,
  to: fn(b) -> a,
  to_reference: String,
) -> Result(Mapping(a, b), CompileError) {
  case
    parse_function_reference(from_reference),
    parse_function_reference(to_reference)
  {
    Ok(_), Ok(_) -> Ok(Mapping(from, to, from_reference, to_reference))
    Error(error), _ -> Error(error)
    _, Error(error) -> Error(error)
  }
}

pub fn enum_variant(
  label: String,
  value: a,
  reference: String,
) -> Result(EnumVariant(a), CompileError) {
  case parse_constructor_reference(reference) {
    Ok(_) -> Ok(EnumVariant(label, value, reference))
    Error(error) -> Error(error)
  }
}

pub fn string() -> Definition(String) {
  Definition(codec.string(), "String", fn(prefix) {
    let bodies =
      Bodies(
        ..helper_calls("string", fn(_) { ["item"] }, fn(_) { ["raw"] }),
        native_encode: "  Ok(json.string(item))",
      )
    lower_with(prefix, [], value_of("String"), bodies, [], "\"\"")
  })
}

pub fn int() -> Definition(Int) {
  Definition(codec.int(), "Int", fn(prefix) {
    let bodies = helper_calls("int", fn(_) { ["item"] }, fn(_) { ["raw"] })
    lower_with(prefix, [], value_of("Int"), bodies, [], "0")
  })
}

/// `compile` refuses a definition that contains this one, because
/// `gleam/json` cannot write an exact number, so it declares no functions.
pub fn number() -> Definition(number.Number) {
  Definition(codec.number(), "number.Number", fn(prefix) {
    Lowered(
      prefix:,
      native_supported: False,
      declarations: [],
      imports: [],
      placeholder: "",
    )
  })
}

pub fn bool() -> Definition(Bool) {
  Definition(codec.bool(), "Bool", fn(prefix) {
    let bodies =
      Bodies(
        ..helper_calls("bool", fn(_) { ["item"] }, fn(_) { ["raw"] }),
        native_encode: "  Ok(json.bool(item))",
      )
    lower_with(prefix, [], value_of("Bool"), bodies, [], "False")
  })
}

/// An integer from `min` to `max` inclusive. Reversed bounds are a
/// definition mistake that `compile` reports.
pub fn integer_between(min: Int, max: Int) -> Definition(Int) {
  let min_text = schema_materialize.format_int_literal(min)
  let max_text = schema_materialize.format_int_literal(max)
  Definition(codec.integer_between(min, max), "Int", fn(prefix) {
    let bodies =
      helper_calls(
        "integer_between",
        fn(_) { [min_text, max_text, "item"] },
        fn(_) { [min_text, max_text, "raw"] },
      )
    lower_with(prefix, [], value_of("Int"), bodies, [], min_text)
  })
}

pub fn pair(left: Definition(a), right: Definition(b)) -> Definition(#(a, b)) {
  let Definition(left_codec, left_type, lower_left) = left
  let Definition(right_codec, right_type, lower_right) = right
  let pair_type = tuple_text(left_type, right_type)
  Definition(codec.pair(left_codec, right_codec), pair_type, fn(prefix) {
    let left = lower_left(prefix <> "_left")
    let right = lower_right(prefix <> "_right")
    let bodies =
      helper_calls(
        "pair",
        fn(suffix) { [left.prefix <> suffix, right.prefix <> suffix, "item"] },
        fn(suffix) { [left.prefix <> suffix, right.prefix <> suffix, "raw"] },
      )
    let placeholder = tuple_text(left.placeholder, right.placeholder)
    let signature = value_of(pair_type)
    lower_with(prefix, [left, right], signature, bodies, [], placeholder)
  })
}

fn tuple_text(left: String, right: String) -> String {
  "#(" <> left <> ", " <> right <> ")"
}

pub fn list(inner: Definition(a)) -> Definition(List(a)) {
  let Definition(inner_codec, inner_type, lower_inner) = inner
  let list_type = "List(" <> inner_type <> ")"
  Definition(codec.list(inner_codec), list_type, fn(prefix) {
    let inner = lower_inner(prefix <> "_item")
    let bodies =
      helper_calls(
        "list",
        fn(suffix) { [inner.prefix <> suffix, "items"] },
        fn(suffix) { [inner.prefix <> suffix, "raw"] },
      )
    let signature = Signature(..value_of(list_type), item: "items")
    lower_with(prefix, [inner], signature, bodies, [], "[]")
  })
}

pub fn nullable(inner: Definition(a)) -> Definition(Option(a)) {
  let Definition(inner_codec, inner_type, lower_inner) = inner
  let option_type = "option.Option(" <> inner_type <> ")"
  Definition(codec.nullable(inner_codec), option_type, fn(prefix) {
    let inner = lower_inner(prefix <> "_inner")
    let bodies =
      helper_calls(
        "nullable",
        fn(suffix) { [inner.prefix <> suffix, "item"] },
        fn(suffix) { [inner.prefix <> suffix, "raw"] },
      )
    let imports = ["gleam/option"]
    let signature = value_of(option_type)
    lower_with(prefix, [inner], signature, bodies, imports, "option.None")
  })
}

pub fn string_enum(
  type_name: String,
  variants: List(EnumVariant(a)),
) -> Result(Definition(a), CompileError) {
  case parse_type_reference(type_name) {
    Error(error) -> Error(error)
    Ok(_) -> {
      let runtime_variants =
        list.map(variants, fn(variant) {
          let EnumVariant(label, item, _) = variant
          #(label, item)
        })
      let runtime_codec = codec.string_enum(runtime_variants)
      let placeholder = case variants {
        [EnumVariant(_, _, reference), ..] ->
          normalize_reference_unchecked(reference)
        [] -> "panic"
      }
      Ok(
        Definition(runtime_codec, type_name, fn(prefix) {
          let encoder_arms = fn(constructor) {
            use label, reference <- emit_enum_arms(variants)
            "    "
            <> reference
            <> " -> Ok("
            <> constructor
            <> "("
            <> label
            <> "))"
          }
          let decoder_arms = {
            use label, reference <- emit_enum_arms(variants)
            "      " <> label <> " -> Ok(" <> reference <> ")"
          }
          let label_case =
            "case label {\n"
            <> decoder_arms
            <> "\n      _ -> generated.unknown_enum_label()\n    }\n"
          let bodies =
            Bodies(
              encode: "  case item {\n"
                <> encoder_arms("value.String")
                <> "\n  }",
              decode: "  case raw {\n    value.String(label) -> "
                <> label_case
                <> "    _ -> generated.expected_string()\n  }",
              native_encode: "  case item {\n"
                <> encoder_arms("json.string")
                <> "\n  }",
              strict_decode: "  case generated.decode_strict_string(raw) {\n"
                <> "    Error(error) -> Error(error)\n    Ok(label) -> "
                <> label_case
                <> "  }",
            )
          let imports =
            list.map(variants, fn(variant) {
              reference_module_unchecked(variant.reference)
            })
          let signature = value_of(type_name)
          lower_with(prefix, [], signature, bodies, imports, placeholder)
        }),
      )
    }
  }
}

/// A required property.
pub fn required(name: String, inner: Definition(a)) -> Properties(r, a) {
  let Definition(inner_codec, inner_type, lower_inner) = inner
  Properties(
    build: fn(get, next) { codec.field(name, inner_codec, then: next, get:) },
    gleam_type: inner_type,
    names: [name],
    lower: fn(prefix) {
      let inner = lower_inner(prefix <> "_value")
      let quoted = schema_materialize.escape_string_literal(name)
      let bodies =
        helper_calls(
          "required",
          fn(suffix) { [quoted, inner.prefix <> suffix, "item"] },
          fn(suffix) { [quoted, "fields", inner.prefix <> suffix] },
        )
      let signature = members_of(inner_type)
      lower_with(prefix, [inner], signature, bodies, [], inner.placeholder)
    },
  )
}

/// An optional property: absent is `None`. With a `nullable` inner
/// definition, absent, `null` and a value are `None`, `Some(None)` and
/// `Some(Some(x))`.
pub fn optional(
  name: String,
  inner: Definition(a),
) -> Properties(r, Option(a)) {
  let Definition(inner_codec, inner_type, lower_inner) = inner
  let optional_type = "option.Option(" <> inner_type <> ")"
  Properties(
    build: fn(get, next) {
      codec.optional_field(name, inner_codec, then: next, get:)
    },
    gleam_type: optional_type,
    names: [name],
    lower: fn(prefix) {
      let inner = lower_inner(prefix <> "_value")
      let quoted = schema_materialize.escape_string_literal(name)
      let bodies =
        helper_calls(
          "optional",
          fn(suffix) { [quoted, inner.prefix <> suffix, "item"] },
          fn(suffix) { [quoted, "fields", inner.prefix <> suffix] },
        )
      let imports = ["gleam/option"]
      let signature = members_of(optional_type)
      lower_with(prefix, [inner], signature, bodies, imports, "option.None")
    },
  )
}

/// Both groups of properties, as a pair. A name in both groups is a
/// definition mistake that `compile` reports.
pub fn combine(
  left: Properties(r, a),
  right: Properties(r, b),
) -> Properties(r, #(a, b)) {
  let Properties(build_left, left_type, left_names, lower_left) = left
  let Properties(build_right, right_type, right_names, lower_right) = right
  let pair_type = tuple_text(left_type, right_type)
  Properties(
    build: fn(get: fn(r) -> #(a, b), next) {
      build_left(fn(record) { get(record).0 }, fn(first) {
        build_right(fn(record) { get(record).1 }, fn(second) {
          next(#(first, second))
        })
      })
    },
    gleam_type: pair_type,
    names: list.append(left_names, right_names),
    lower: fn(prefix) {
      let left = lower_left(prefix <> "_left")
      let right = lower_right(prefix <> "_right")
      let bodies =
        helper_calls(
          "fields_pair",
          fn(suffix) { [left.prefix <> suffix, right.prefix <> suffix, "item"] },
          fn(suffix) {
            [left.prefix <> suffix, right.prefix <> suffix, "fields"]
          },
        )
      let placeholder = tuple_text(left.placeholder, right.placeholder)
      let signature = members_of(pair_type)
      lower_with(prefix, [left, right], signature, bodies, [], placeholder)
    },
  )
}

/// A closed object of the properties.
pub fn object(properties: Properties(a, a)) -> Definition(a) {
  let Properties(build, object_type, names, lower_properties) = properties
  // One stored closure holds the property builders; the record codec they
  // make captures a getter in several closures, so it is built on use.
  let runtime_codec =
    codec.deferred(fn() { build(fn(item) { item }, codec.success) })
  Definition(runtime_codec, object_type, fn(prefix) {
    let inner = lower_properties(prefix <> "_properties")
    let names_name = prefix <> "_property_names"
    let bodies =
      helper_calls(
        "object",
        fn(suffix) { [inner.prefix <> suffix, "item"] },
        fn(suffix) { [names_name, inner.prefix <> suffix, "raw"] },
      )
    let signature = value_of(object_type)
    let lowered =
      lower_with(prefix, [inner], signature, bodies, [], inner.placeholder)
    let property_names =
      "const " <> names_name <> ": List(String) = " <> emit_string_list(names)
    Lowered(..lowered, declarations: [property_names, ..lowered.declarations])
  })
}

pub fn imap(
  inner: Definition(a),
  output_type: String,
  mapping: Mapping(a, b),
) -> Result(Definition(b), CompileError) {
  case parse_type_reference(output_type) {
    Error(error) -> Error(error)
    Ok(_) -> {
      let Definition(inner_codec, _, lower_inner) = inner
      let Mapping(from, to, from_reference, to_reference) = mapping
      Ok(
        Definition(codec.map(inner_codec, from, to), output_type, fn(prefix) {
          let inner = lower_inner(prefix <> "_inner")
          let from_expr = normalize_reference_unchecked(from_reference)
          let to_expr = normalize_reference_unchecked(to_reference)
          let modules = [
            reference_module_unchecked(from_reference),
            reference_module_unchecked(to_reference),
          ]
          let bodies =
            Bodies(
              encode: helper_call("encode_mapped", [
                inner.prefix <> "_encode",
                to_expr,
                "item",
              ]),
              decode: helper_call("decode_mapped", [
                inner.prefix <> "_decode",
                from_expr,
                "raw",
              ]),
              native_encode: "  "
                <> inner.prefix
                <> "_native_encode("
                <> to_expr
                <> "(item))",
              strict_decode: "  case "
                <> inner.prefix
                <> "_strict_decode(raw) {\n    Ok(item) -> Ok("
                <> from_expr
                <> "(item))\n    Error(error) -> Error(error)\n  }",
            )
          let signature = value_of(output_type)
          let placeholder = from_expr <> "(" <> inner.placeholder <> ")"
          lower_with(prefix, [inner], signature, bodies, modules, placeholder)
        }),
      )
    }
  }
}

pub fn runtime(definition: Definition(a)) -> codec.Codec(a) {
  let Definition(runtime_codec, _, _) = definition
  runtime_codec
}

/// Add the same schema description to runtime and generated codecs.
pub fn describe(
  definition: Definition(a),
  description: String,
) -> Definition(a) {
  let Definition(runtime_codec, gleam_type, lower) = definition
  Definition(codec.describe(runtime_codec, description), gleam_type, lower)
}

/// Compile one canonical typed definition into Blueprint Value operations,
/// gleam/json-native text encoding, a schema, and an interchangeable Codec.
/// The generated `decode_<name>_json` parses with Blueprint's strict parser
/// within the default limits; callers needing other bounds pass the codec
/// accessor to `codec.decode_json_with_limits`.
pub fn compile(
  module_path: String,
  name: String,
  definition: Definition(a),
) -> Result(GeneratedModule, CompileError) {
  case schema_materialize.validate_module_path(module_path) {
    Error(error) -> Error(translate_schema_error(error))
    Ok(valid_path) ->
      case schema_materialize.validate_accessor_name(name) {
        Error(schema_materialize.InvalidAccessorName(_, reason)) ->
          Error(InvalidCodecName(name, reason))
        Error(error) -> Error(translate_schema_error(error))
        Ok(valid_name) -> compile_valid(valid_path, valid_name, definition)
      }
  }
}

fn translate_schema_error(
  error: schema_materialize.MaterializationError,
) -> CompileError {
  case error {
    schema_materialize.UnknownSchema(accessor) -> UnknownSchema(accessor)
    schema_materialize.InvalidModuleName(module_path, reason) ->
      InvalidModulePath(module_path, reason)
    schema_materialize.InvalidAccessorName(name, reason) ->
      InvalidCodecName(name, reason)
    schema_materialize.DuplicateAccessor(name) -> DuplicateSchemaAccessor(name)
    schema_materialize.UnsupportedConstructor(path, constructor) ->
      UnsupportedSchemaConstructor(path, constructor)
  }
}

fn compile_valid(
  module_path: String,
  name: String,
  definition: Definition(a),
) -> Result(GeneratedModule, CompileError) {
  let Definition(runtime_codec, type_name, lower) = definition
  use type_reference <- result.try(parse_type_reference(type_name))
  use _ <- result.try(
    codec.check(runtime_codec) |> result.map_error(InvalidDefinition),
  )
  let lowered = lower(name <> "_compiled")
  case lowered.native_supported {
    False -> Error(NativeNumberUnsupported)
    True ->
      compile_supported(
        module_path,
        name,
        runtime_codec,
        type_reference,
        lowered,
      )
  }
}

fn compile_supported(
  module_path: String,
  name: String,
  runtime_codec: codec.Codec(a),
  type_reference: TypeReference,
  lowered: Lowered,
) -> Result(GeneratedModule, CompileError) {
  let imports =
    list.append(
      [
        "gleam/json",
        "json/blueprint/codec",
        "json/blueprint/internal/generated",
        "json/blueprint/internal/native",
        "json/blueprint/internal/schema_tree",
        "json/blueprint/value",
      ],
      lowered.imports,
    )
    |> unique_sorted
  use validated_imports <- result.try(validate_imports(type_reference, imports))
  case codec.schema(runtime_codec) {
    Error(codec.UnknownSchema) -> Error(UnknownSchema(name))
    Ok(schema) ->
      case schema_materialize.emit_schema_expression(schema, [name]) {
        Error(error) -> Error(translate_schema_error(error))
        Ok(schema_expression) -> {
          let declarations = lowered.declarations
          let encoder_name = "encode_" <> name
          let decoder_name = "decode_" <> name
          let json_encoder_name = "encode_" <> name <> "_json"
          let json_decoder_name = "decode_" <> name <> "_json"
          let schema_name = name <> "_schema"
          let codec_name = name <> "_codec"
          let body =
            "// @generated by json_blueprint.codegen; do not edit\n"
            <> string.join(
              list.map(validated_imports, fn(module) { "import " <> module }),
              "\n",
            )
            <> "\n\n"
            <> "const "
            <> schema_name
            <> "_value: schema_tree.Tree = "
            <> schema_expression
            <> "\n\n"
            <> string.join(declarations, "\n\n")
            <> "\n\n"
            <> "pub fn "
            <> encoder_name
            <> "(item: "
            <> type_reference.expression
            <> ") -> Result(value.Value, codec.EncodeError) {\n  "
            <> lowered.prefix
            <> "_encode(item)\n}\n\n"
            <> "pub fn "
            <> decoder_name
            <> "(raw: value.Value) -> Result("
            <> type_reference.expression
            <> ", codec.DecodeError) {\n  "
            <> lowered.prefix
            <> "_decode(raw)\n}\n\n"
            <> "pub fn "
            <> json_encoder_name
            <> "(item: "
            <> type_reference.expression
            <> ") -> Result(String, codec.EncodeError) {\n"
            <> "  case "
            <> lowered.prefix
            <> "_native_encode(item) {\n    Error(error) -> Error(error)\n    Ok(encoded) -> Ok(json.to_string(encoded))\n  }\n}\n\n"
            <> "pub fn "
            <> json_decoder_name
            <> "(source: String) -> Result("
            <> type_reference.expression
            <> ", codec.DecodeError) {\n"
            <> "  codec.decode_json("
            <> codec_name
            <> "(), source)\n}\n\n"
            <> "pub fn "
            <> schema_name
            <> "() -> codec.Schema {\n  generated.schema("
            <> schema_name
            <> "_value)\n}\n\n"
            <> "pub fn "
            <> codec_name
            <> "() -> codec.Codec("
            <> type_reference.expression
            <> ") {\n  codec.generated(\n    encode: "
            <> encoder_name
            <> ",\n    decode: "
            <> decoder_name
            <> ",\n    strict_decode: "
            <> lowered.prefix
            <> "_strict_decode,\n    text_encode: "
            <> json_encoder_name
            <> ",\n    schema: "
            <> schema_name
            <> "(),\n    placeholder: fn() { "
            <> lowered.placeholder
            <> " },\n  )\n}\n"
          let fingerprint = fingerprint(body)
          let content =
            string.replace(
              body,
              "\n\nconst " <> schema_name <> "_value",
              "\n\npub const generated_fingerprint: String = \""
                <> fingerprint
                <> "\"\n\nconst "
                <> schema_name
                <> "_value",
            )
          Ok(GeneratedModule(module_path <> ".gleam", content, fingerprint))
        }
      }
  }
}

fn fingerprint(content: String) -> String {
  content
  |> bit_array.from_string
  |> crypto.hash(crypto.Sha1, _)
  |> bit_array.base16_encode
}

fn validate_imports(
  type_reference: TypeReference,
  imports: List(String),
) -> Result(List(String), CompileError) {
  use aliases_checked <- result.try(check_import_aliases(imports, []))
  case
    missing_type_alias(
      type_module_aliases(type_reference.expression),
      aliases_checked,
    )
  {
    Some(alias) -> Error(MissingTypeImport(alias))
    None -> Ok(imports)
  }
}

fn check_import_aliases(
  imports: List(String),
  seen: List(#(String, String)),
) -> Result(List(#(String, String)), CompileError) {
  case imports {
    [] -> Ok(seen)
    [module, ..rest] -> {
      let alias = module_alias(module)
      case find_alias(seen, alias) {
        Some(#(_, existing)) if existing != module ->
          Error(ConflictingImportAlias(alias, existing, module))
        _ -> check_import_aliases(rest, [#(alias, module), ..seen])
      }
    }
  }
}

fn find_alias(
  seen: List(#(String, String)),
  alias: String,
) -> Option(#(String, String)) {
  case seen {
    [] -> None
    [entry, ..] if entry.0 == alias -> Some(entry)
    [_, ..rest] -> find_alias(rest, alias)
  }
}

fn missing_type_alias(
  aliases: List(String),
  imports: List(#(String, String)),
) -> Option(String) {
  case aliases {
    [] -> None
    [alias, ..rest] ->
      case find_alias(imports, alias) {
        Some(_) -> missing_type_alias(rest, imports)
        None -> Some(alias)
      }
  }
}

fn type_module_aliases(expression: String) -> List(String) {
  type_module_aliases_scan(string.to_graphemes(expression), [], [])
  |> unique_sorted
}

fn type_module_aliases_scan(
  remaining: List(String),
  token_reversed: List(String),
  aliases: List(String),
) -> List(String) {
  case remaining {
    [] -> aliases
    [".", ..rest] -> {
      let token = string.join(list.reverse(token_reversed), "")
      let updated_aliases = case token {
        "" -> aliases
        _ -> [token, ..aliases]
      }
      type_module_aliases_scan(rest, [], updated_aliases)
    }
    [character, ..rest] ->
      case is_type_identifier_character(character) {
        True ->
          type_module_aliases_scan(rest, [character, ..token_reversed], aliases)
        False -> type_module_aliases_scan(rest, [], aliases)
      }
  }
}

fn is_type_identifier_character(character: String) -> Bool {
  is_upper_alpha(character)
  || is_lower_alpha(character)
  || is_digit(character)
  || character == "_"
}

fn module_alias(module: String) -> String {
  case list.reverse(string.split(module, "/")) {
    [alias, ..] -> alias
    [] -> module
  }
}

type TypeReference {
  TypeReference(expression: String)
}

fn parse_type_reference(raw: String) -> Result(TypeReference, CompileError) {
  case valid_type_expression(string.to_graphemes(raw), 0, False) {
    True -> Ok(TypeReference(raw))
    False -> Error(InvalidTypeReference(raw))
  }
}

fn valid_type_expression(
  graphemes: List(String),
  depth: Int,
  has_content: Bool,
) -> Bool {
  case graphemes {
    [] -> depth == 0 && has_content
    ["(", ..rest] -> valid_type_expression(rest, depth + 1, has_content)
    [")", ..rest] if depth > 0 ->
      valid_type_expression(rest, depth - 1, has_content)
    [ch, ..rest] ->
      case is_type_character(ch) {
        True -> valid_type_expression(rest, depth, has_content || ch != " ")
        False -> False
      }
  }
}

fn is_type_character(ch: String) -> Bool {
  is_upper_alpha(ch)
  || is_lower_alpha(ch)
  || is_digit(ch)
  || ch == "_"
  || ch == "."
  || ch == "#"
  || ch == ","
  || ch == " "
}

fn parse_function_reference(
  raw: String,
) -> Result(#(String, String), CompileError) {
  case string.split(raw, ".") {
    [module, name] ->
      case
        schema_materialize.validate_module_path(module),
        schema_materialize.validate_accessor_name(name)
      {
        Ok(_), Ok(_) -> Ok(#(module, module <> "." <> name))
        _, _ -> Error(InvalidFunctionReference(raw))
      }
    _ -> Error(InvalidFunctionReference(raw))
  }
}

fn parse_constructor_reference(
  raw: String,
) -> Result(#(String, String), CompileError) {
  case string.split(raw, ".") {
    [module, name] ->
      case
        schema_materialize.validate_module_path(module),
        is_upper_identifier(name)
      {
        Ok(_), True -> Ok(#(module, module <> "." <> name))
        _, _ -> Error(InvalidFunctionReference(raw))
      }
    _ -> Error(InvalidFunctionReference(raw))
  }
}

fn is_upper_identifier(name: String) -> Bool {
  case string.to_graphemes(name) {
    [] -> False
    [first, ..rest] ->
      is_upper_alpha(first)
      && list.all(rest, fn(ch) {
        is_upper_alpha(ch) || is_lower_alpha(ch) || is_digit(ch) || ch == "_"
      })
  }
}

fn is_upper_alpha(ch: String) -> Bool {
  case ch {
    "A"
    | "B"
    | "C"
    | "D"
    | "E"
    | "F"
    | "G"
    | "H"
    | "I"
    | "J"
    | "K"
    | "L"
    | "M"
    | "N"
    | "O"
    | "P"
    | "Q"
    | "R"
    | "S"
    | "T"
    | "U"
    | "V"
    | "W"
    | "X"
    | "Y"
    | "Z" -> True
    _ -> False
  }
}

fn is_lower_alpha(ch: String) -> Bool {
  case ch {
    "a"
    | "b"
    | "c"
    | "d"
    | "e"
    | "f"
    | "g"
    | "h"
    | "i"
    | "j"
    | "k"
    | "l"
    | "m"
    | "n"
    | "o"
    | "p"
    | "q"
    | "r"
    | "s"
    | "t"
    | "u"
    | "v"
    | "w"
    | "x"
    | "y"
    | "z" -> True
    _ -> False
  }
}

fn is_digit(ch: String) -> Bool {
  case ch {
    "0" | "1" | "2" | "3" | "4" | "5" | "6" | "7" | "8" | "9" -> True
    _ -> False
  }
}

// Encoder arms match constructors, with no catch-all: the compiler checks
// that the variants name every constructor of the type, so a definition
// that misses one fails to compile where the generated module is compiled,
// instead of returning `UnknownEnumValue` when a value reaches it.
fn emit_enum_arms(
  variants: List(EnumVariant(a)),
  arm: fn(String, String) -> String,
) -> String {
  list.map(variants, fn(variant) {
    arm(
      schema_materialize.escape_string_literal(variant.label),
      normalize_reference_unchecked(variant.reference),
    )
  })
  |> string.join("\n")
}

fn reference_module_unchecked(reference: String) -> String {
  case parse_function_reference(reference) {
    Ok(#(module, _)) -> module
    Error(_) ->
      case parse_constructor_reference(reference) {
        Ok(#(module, _)) -> module
        Error(_) -> ""
      }
  }
}

fn normalize_reference_unchecked(reference: String) -> String {
  case parse_function_reference(reference) {
    Ok(#(module, _)) -> reference_with_alias(module, reference)
    Error(_) ->
      case parse_constructor_reference(reference) {
        Ok(#(module, _)) -> reference_with_alias(module, reference)
        Error(_) -> reference
      }
  }
}

fn reference_with_alias(module: String, reference: String) -> String {
  let name = case string.split(reference, ".") {
    [_, function_name] -> function_name
    _ -> reference
  }
  let alias = case list.reverse(string.split(module, "/")) {
    [last, ..] -> last
    [] -> module
  }
  alias <> "." <> name
}

fn emit_string_list(items: List(String)) -> String {
  "["
  <> string.join(
    list.map(items, schema_materialize.escape_string_literal),
    ", ",
  )
  <> "]"
}

fn unique_sorted(items: List(String)) -> List(String) {
  items
  |> list.sort(string.compare)
  |> unique([])
}

fn unique(items: List(String), seen: List(String)) -> List(String) {
  case items {
    [] -> list.reverse(seen)
    [item, ..rest] ->
      case list.contains(seen, item) {
        True -> unique(rest, seen)
        False -> unique(rest, [item, ..seen])
      }
  }
}
