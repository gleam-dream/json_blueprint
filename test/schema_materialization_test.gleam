import gleam/option.{None, Some}
import gleeunit/should
import json/blueprint/codec
import json/blueprint/codegen/internal/schema_materialize.{
  InvalidAccessorName, UnsupportedConstructor,
}
import json/blueprint/internal/schema_tree as tree
import materialize_fixtures

pub fn validate_module_path_valid_test() {
  schema_materialize.validate_module_path("generated/schema_catalog")
  |> should.equal(Ok("generated/schema_catalog"))

  schema_materialize.validate_module_path("catalog")
  |> should.equal(Ok("catalog"))

  schema_materialize.validate_module_path("my_pkg/sub_mod/schema")
  |> should.equal(Ok("my_pkg/sub_mod/schema"))
}

pub fn validate_module_path_invalid_test() {
  schema_materialize.validate_module_path("")
  |> should.be_error

  schema_materialize.validate_module_path("/leading_slash")
  |> should.be_error

  schema_materialize.validate_module_path("trailing_slash/")
  |> should.be_error

  schema_materialize.validate_module_path("double//slash")
  |> should.be_error

  schema_materialize.validate_module_path("Upper/catalog")
  |> should.be_error

  schema_materialize.validate_module_path("hyphen-name/catalog")
  |> should.be_error

  schema_materialize.validate_module_path("generated/type")
  |> should.be_error

  schema_materialize.validate_module_path("import/catalog")
  |> should.be_error

  schema_materialize.validate_module_path("generated/else")
  |> should.be_error

  schema_materialize.validate_module_path("else/catalog")
  |> should.be_error
}

pub fn validate_accessor_name_valid_test() {
  schema_materialize.validate_accessor_name("order_schema")
  |> should.equal(Ok("order_schema"))

  schema_materialize.validate_accessor_name("decision_schema")
  |> should.equal(Ok("decision_schema"))

  schema_materialize.validate_accessor_name("item_123")
  |> should.equal(Ok("item_123"))

  schema_materialize.validate_accessor_name("a")
  |> should.equal(Ok("a"))
}

pub fn validate_accessor_name_invalid_test() {
  schema_materialize.validate_accessor_name("")
  |> should.be_error

  schema_materialize.validate_accessor_name("OrderSchema")
  |> should.be_error

  schema_materialize.validate_accessor_name("123item")
  |> should.be_error

  schema_materialize.validate_accessor_name("order-schema")
  |> should.be_error

  schema_materialize.validate_accessor_name("order.schema")
  |> should.be_error

  // Explicit test for "else"
  schema_materialize.validate_accessor_name("else")
  |> should.equal(
    Error(InvalidAccessorName("else", "accessor name cannot be a keyword")),
  )

  // Every word Gleam reserves, used by the language or not
  let keywords = [
    "as", "assert", "auto", "case", "const", "delegate", "derive", "echo",
    "else", "external", "fn", "if", "implement", "import", "let", "macro",
    "opaque", "panic", "pub", "test", "todo", "try", "type", "use",
  ]
  let assert True =
    keywords
    |> list_all(fn(kw) {
      case schema_materialize.validate_accessor_name(kw) {
        Error(InvalidAccessorName(name, _)) -> name == kw
        _ -> False
      }
    })
}

fn list_all(items: List(a), predicate: fn(a) -> Bool) -> Bool {
  case items {
    [] -> True
    [first, ..rest] ->
      case predicate(first) {
        True -> list_all(rest, predicate)
        False -> False
      }
  }
}

pub fn described_schema_expression_preserves_escaped_text_test() {
  schema_materialize.emit_schema_expression(
    codec.from_tree(tree.DescribedSchema("owner's \"name\"", tree.StringSchema)),
    ["name"],
  )
  |> should.equal(Ok(
    "schema_tree.DescribedSchema(\"owner's \\\"name\\\"\", schema_tree.StringSchema)",
  ))
}

pub fn unsupported_number_range_schema_located_test() {
  let assert Ok(range) =
    codec.schema(materialize_fixtures.build_number_range_codec())
  let range = codec.to_tree(range)
  let refused_at = fn(schema, path) {
    schema_materialize.emit_schema_expression(codec.from_tree(schema), ["root"])
    |> should.equal(Error(UnsupportedConstructor(path, "NumberRangeSchema")))
  }
  refused_at(range, ["root"])
  refused_at(tree.ObjectSchema([tree.PropertySchema("amount", True, range)]), [
    "root", "amount",
  ])
  // Inside a union variant's payload, located by its tag.
  refused_at(
    tree.UnionSchema([
      tree.VariantSchema("empty", None),
      tree.VariantSchema("ranged", Some(tree.ListSchema(range))),
    ]),
    ["root", "ranged", "*"],
  )
}

pub fn union_schema_expression_keeps_unit_and_payload_variants_test() {
  schema_materialize.emit_schema_expression(
    codec.from_tree(
      tree.UnionSchema([
        tree.VariantSchema("defer", None),
        tree.VariantSchema(
          "approve \"let\"",
          Some(tree.IntegerRangeSchema(-1000, 1_000_000)),
        ),
      ]),
    ),
    ["decision"],
  )
  |> should.equal(Ok(
    "schema_tree.UnionSchema([schema_tree.VariantSchema(\"defer\", option.None), "
    <> "schema_tree.VariantSchema(\"approve \\\"let\\\"\", "
    <> "option.Some(schema_tree.IntegerRangeSchema(-1_000, 1_000_000)))])",
  ))
}

pub fn integer_literals_use_digit_separators_test() {
  schema_materialize.format_int_literal(0) |> should.equal("0")
  schema_materialize.format_int_literal(999) |> should.equal("999")
  schema_materialize.format_int_literal(1000) |> should.equal("1_000")
  schema_materialize.format_int_literal(-999_999) |> should.equal("-999_999")
  schema_materialize.format_int_literal(1_234_567)
  |> should.equal("1_234_567")
}

pub fn string_literal_escaping_test() {
  schema_materialize.escape_string_literal("hello")
  |> should.equal("\"hello\"")

  schema_materialize.escape_string_literal("with \"quotes\"")
  |> should.equal("\"with \\\"quotes\\\"\"")

  schema_materialize.escape_string_literal("with \\backslash")
  |> should.equal("\"with \\\\backslash\"")

  schema_materialize.escape_string_literal("line1\nline2")
  |> should.equal("\"line1\\nline2\"")

  schema_materialize.escape_string_literal("return\rcarriage")
  |> should.equal("\"return\\rcarriage\"")

  schema_materialize.escape_string_literal("form\ffeed")
  |> should.equal("\"form\\ffeed\"")

  schema_materialize.escape_string_literal("tab\tseparated")
  |> should.equal("\"tab\\tseparated\"")

  // Unicode graphemes are preserved directly
  schema_materialize.escape_string_literal("雪猫 🚀")
  |> should.equal("\"雪猫 🚀\"")
}

pub fn any_schema_materializes_test() {
  let assert Ok(any) = codec.schema(codec.list(codec.value()))
  schema_materialize.emit_schema_expression(any, ["items"])
  |> should.equal(Ok("schema_tree.ListSchema(schema_tree.AnySchema)"))
}
