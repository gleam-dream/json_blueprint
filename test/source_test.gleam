import gleam/int
import gleam/list
import gleam/string
import json/blueprint/source.{type Source}
import json/blueprint/value

fn parsed(text: String) -> Source {
  let assert Ok(found) = source.parse(text, value.default_limits())
  found
}

fn field_text(text: String, name: String) -> Result(String, Nil) {
  case source.field(parsed(text), name) {
    Ok(found) -> Ok(source.text(found))
    Error(Nil) -> Error(Nil)
  }
}

pub fn a_member_keeps_the_text_it_was_written_with_test() {
  use written <- list.each([
    "20.0", "1e2", "-0.0", "1E+2", "\"\\u00e9 é 😀\"", "null", "{ }", "[ ]",
    "{\"b\": 20.0,\"a\":1e2, \"c\":[-0.0, 1E+2,1.50]}",
  ])
  let text = " {\"x\" : 1, \"args\"\t:\r\n " <> written <> " ,\"y\":[2]} "
  assert field_text(text, "args") == Ok(written)
  assert source.items(parsed(" [1 , " <> written <> "\n, 2]"))
    |> list.map(source.text)
    == ["1", written, "2"]
  assert source.text(parsed("\n " <> written <> "\t")) == written
}

pub fn structure_inside_strings_is_not_structure_test() {
  let text =
    "{\"a]},:\\\"\":\"]},:\\\\\",\"b\":[\"\\\\\\\"[{\",{\"c\":\"}\"}],\"\":0}"
  assert field_text(text, "a]},:\"") == Ok("\"]},:\\\\\"")
  assert field_text(text, "b") == Ok("[\"\\\\\\\"[{\",{\"c\":\"}\"}]")
  assert field_text(text, "") == Ok("0")
}

pub fn a_field_is_found_by_its_real_name_test() {
  assert field_text("{\"\\u0061rgs\":1}", "args") == Ok("1")
  assert field_text("{\"\\u0061rgs\":1}", "\\u0061rgs") == Error(Nil)
  // Only this object's own members count, and values are not names
  assert field_text("{\"x\":{\"args\":1},\"y\":\"args\",\"z\":2}", "args")
    == Error(Nil)
}

pub fn a_value_without_fields_or_items_has_none_test() {
  use text <- list.each(["null", "true", "1", "\"[1]\"", "\"{\"", "{}", "[ ]"])
  assert source.items(parsed(text)) == []
  assert source.field(parsed(text), "a") == Error(Nil)
}

pub fn an_object_has_no_items_and_an_array_no_fields_test() {
  assert source.items(parsed("{\"a\":1}")) == []
  assert source.field(parsed("[\"a\",1]"), "a") == Error(Nil)
}

pub fn a_refused_document_is_refused_as_value_parse_refuses_it_test() {
  let limits =
    value.default_limits()
    |> value.with_max_bytes(40)
    |> value.with_max_depth(2)
  use text <- list.each([
    "",
    "{\"a\":1",
    "[1,]",
    "01",
    "{\"a\":1}x",
    "{\"a\":1,\"a\":2}",
    "{\"a\":1,\"\\u0061\":2}",
    "{\"n\":{\"a\":1,\"a\":2}}",
    "\"\\ud800\"",
    "[[[1]]]",
    "\"" <> string.repeat("a", 40) <> "\"",
  ])
  let assert Error(expected) = value.parse(text, limits)
  assert source.parse(text, limits) == Error(expected)
}

pub fn a_document_at_the_depth_limit_is_read_to_the_bottom_test() {
  let text = string.repeat("[", 128) <> "1.0" <> string.repeat("]", 128)
  let bottom =
    int.range(0, 128, parsed(text), fn(found, _) {
      let assert [inner] = source.items(found)
      inner
    })
  assert source.text(bottom) == "1.0"
}

pub fn a_long_document_does_not_exhaust_the_stack_test() {
  let string = "\"" <> string.repeat("\\\"[", 60_000) <> "\""
  let items = list.repeat("1.0", 60_000)
  let text =
    "{\"s\":" <> string <> ",\"i\":[" <> string.join(items, " ,") <> "]}"
  assert field_text(text, "s") == Ok(string)
  let assert Ok(found) = source.field(parsed(text), "i")
  assert list.map(source.items(found), source.text) == items
}

// --- generated documents -----------------------------------------------------

type Document {
  Leaf(String)
  Items(List(Document))
  Fields(List(#(String, String, Document)))
}

/// Every part of a document has the text it was written with, and that text
/// parses to the same value as the part does inside the document.
pub fn every_part_of_a_generated_document_test() {
  use seed <- list.each(int.range(1, 300, [], list.prepend))
  let #(document, _) = generate(seed * 7919, 4)
  let text = write(document)
  let assert Ok(expected) = value.parse(text, value.default_limits())
  check(parsed(" " <> text <> "\n"), document, expected)
}

fn check(found: Source, document: Document, expected: value.Value) -> Nil {
  let text = source.text(found)
  assert text == write(document)
  assert value.parse(text, value.default_limits()) == Ok(expected)
  case document, expected {
    Leaf(_), _ -> Nil
    Items(items), value.Array(values) -> {
      let assert Ok(pairs) = list.strict_zip(source.items(found), items)
      let assert Ok(parts) = list.strict_zip(pairs, values)
      use #(#(item, document), expected) <- list.each(parts)
      check(item, document, expected)
    }
    Fields(fields), value.Object(members) -> {
      use #(name, _, document) <- list.each(fields)
      let assert Ok(item) = source.field(found, name)
      let assert Ok(expected) = list.key_find(members, name)
      check(item, document, expected)
    }
    _, _ -> panic as "the document and its value differ in shape"
  }
}

fn write(document: Document) -> String {
  case document {
    Leaf(text) -> text
    Items([]) -> "[ ]"
    Items(items) -> "[" <> string.join(list.map(items, write), " ,\t") <> "\n]"
    Fields(fields) -> {
      let members =
        list.map(fields, fn(field) { field.1 <> "\r\n: " <> write(field.2) })
      "{ " <> string.join(members, ",") <> "}"
    }
  }
}

fn generate(seed: Int, depth: Int) -> #(Document, Int) {
  let seed = next(seed)
  case seed / 64 % 4 {
    0 if depth > 0 -> {
      let #(seed, items) = generate_items(next(seed), depth)
      #(Items(items), seed)
    }
    1 | 2 if depth > 0 -> {
      let #(seed, items) = generate_items(next(seed), depth)
      let fields =
        list.zip(names, items)
        |> list.map(fn(pair) { #(pair.0.0, pair.0.1, pair.1) })
      #(Fields(fields), seed)
    }
    _ -> {
      let assert [leaf, ..] = list.drop(leaves, seed / 64 % list.length(leaves))
      #(Leaf(leaf), seed)
    }
  }
}

fn generate_items(seed: Int, depth: Int) -> #(Int, List(Document)) {
  list.repeat(Nil, seed / 64 % 5)
  |> list.map_fold(from: seed, with: fn(seed, _) {
    let #(item, seed) = generate(seed, depth - 1)
    #(seed, item)
  })
}

fn next(seed: Int) -> Int {
  { seed * 1_103_515 + 12_345 } % 2_147_483_648
}

const names = [
  #("a", "\"a\""),
  #("b", "\"\\u0062\""),
  #("\"}", "\"\\\"}\""),
  #("é😀", "\"é😀\""),
  #("", "\"\""),
]

const leaves = [
  "20.0", "1e2", "-0.0", "1E+2", "0", "12345678901234567890.10", "true", "false",
  "null", "\"\"", "\"a\"", "\"],}:\"", "\"\\\"\"", "\"\\\\\"", "\"\\u00e9é😀\"",
  "\" , \"",
]

@target(erlang)
@external(erlang, "binary", "referenced_byte_size")
fn referenced_byte_size(text: String) -> Int

@target(erlang)
pub fn a_kept_text_does_not_keep_the_document_test() {
  let padding = string.repeat("x", 100_000)
  let kept = string.repeat("y", 200)
  let assert Ok(text) =
    field_text("{\"p\":\"" <> padding <> "\",\"k\":\"" <> kept <> "\"}", "k")
  assert referenced_byte_size(text) == 202
}
