//// Codegen definitions keep descriptions, optional properties and literal
//// text.

import generated/option_codec
import generated/unicode_codec
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import gleeunit/should
import json/blueprint/codec
import json/blueprint/codegen
import json/blueprint/value
import option_fixtures
import unicode_codegen_fixtures

pub fn codegen_description_preserves_runtime_and_generated_schema_test() {
  let definition = codegen.describe(codegen.string(), "A quoted \"name\"")
  let assert Ok(schema) = codec.schema(codegen.runtime(definition))
  codec.description(schema) |> should.equal(Some("A quoted \"name\""))
  codec.view(schema) |> should.equal(codec.StringSchema)
  let assert Ok(compiled) =
    codegen.compile("generated/described_name", "described_name", definition)
  let codegen.GeneratedModule(_, content, _) = compiled
  string.contains(
    content,
    "schema_tree.DescribedSchema(\"A quoted \\\"name\\\"\", schema_tree.StringSchema)",
  )
  |> should.be_true

  // A later description at the same node replaces the earlier one.
  codegen.describe(definition, "Renamed")
  |> codegen.runtime
  |> codec.schema
  |> should.equal(codec.schema(codec.describe(codec.string(), "Renamed")))
}

pub fn generated_option_property_matches_runtime_test() {
  let runtime = codegen.runtime(option_fixtures.definition())
  let generated = option_codec.option_codec()
  let cases = [
    #(value.Object([]), None),
    #(value.Object([#("note", value.Null)]), Some(None)),
    #(value.Object([#("note", value.String("hi"))]), Some(Some("hi"))),
  ]
  list.all(cases, fn(pair) {
    codec.decode(runtime, pair.0) == Ok(pair.1)
    && codec.decode(generated, pair.0) == Ok(pair.1)
    && codec.encode(generated, pair.1) == Ok(pair.0)
    && codec.encode(runtime, pair.1) == Ok(pair.0)
  })
  |> should.be_true
  codec.schema(generated) |> should.equal(codec.schema(runtime))
}

// Exercise compiled output, including literal preservation in schema and both
// conversion paths.
pub fn generated_combining_marks_preserve_literal_data_test() {
  let runtime = codegen.runtime(unicode_codegen_fixtures.definition())
  let generated = unicode_codec.unicode_codec()
  let raw =
    value.Object([#(unicode_codegen_fixtures.wire_name, value.String("ok"))])
  codec.schema(generated) |> should.equal(codec.schema(runtime))
  codec.encode(generated, "ok") |> should.equal(Ok(raw))
  codec.decode(generated, raw) |> should.equal(Ok("ok"))
  let assert Ok(text) = codec.encode_json(runtime, "ok")
  codec.encode_json(generated, "ok") |> should.equal(Ok(text))
  codec.decode_json(generated, text) |> should.equal(Ok("ok"))
}
