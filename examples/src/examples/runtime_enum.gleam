//// A choice whose labels are known only at run time.
////
//// Some enums come from data: the source ids offered to one model call, the
//// stages configured for one tenant. The typed-definition generator cannot
//// produce them, so build them with combinators.
////
//// Labels from data can repeat, and `codec.string_enum` stops the program on
//// a repeated label. `codec.try_string_enum` returns the mistake instead, so
//// use it where the data arrives. The enum is made once, outside the record,
//// so using the record does not check the labels again.

import gleam/list
import gleam/option.{type Option}
import gleam/result
import json/blueprint/codec.{type Codec}

pub type Citation {
  Citation(claim: String, source_ids: List(String), note: Option(String))
}

// snips-start: citation-codec
/// The citation codec for one run, which may cite only `offered` sources, or
/// why those ids cannot label an enum.
pub fn citation_codec(
  offered: List(String),
) -> Result(Codec(Citation), codec.DefinitionError) {
  use source_id <- result.map(
    codec.try_string_enum(list.map(offered, fn(id) { #(id, id) })),
  )
  use <- codec.record
  use claim <- codec.field("claim", codec.string(), get: fn(c) { c.claim })
  use source_ids <- codec.field("source_ids", codec.list(source_id), get: fn(c) {
    c.source_ids
  })
  use note <- codec.optional_field("note", codec.string(), get: fn(c) { c.note })
  codec.build(fn(row) {
    Citation(claim: claim(row), source_ids: source_ids(row), note: note(row))
  })
}

// snips-end: citation-codec

/// Runs the example and returns what it shows.
pub fn demonstrate() -> String {
  let assert Ok(citation) = citation_codec(["doc-1", "doc-2"])
  let text = "{\"claim\":\"Paid in May\",\"source_ids\":[\"doc-2\"]}"
  let assert Ok(decoded) = codec.decode_json(citation, text)
  assert decoded == Citation("Paid in May", ["doc-2"], option.None)
  let assert Error(error) =
    codec.decode_json(
      citation,
      "{\"claim\":\"Paid in May\",\"source_ids\":[\"doc-9\"]}",
    )
  let refused = codec.describe_decode_error(error)
  assert refused == "$[\"source_ids\"][0]: unknown enum label"
  let assert Error(_) = citation_codec(["doc-1", "doc-1"])
  let assert Ok(schema) = codec.schema_json(citation)
  "decoded: "
  <> decoded.claim
  <> "\nrefused: "
  <> refused
  <> "\nschema: "
  <> schema
}
