//// A record gains a field, readers first.
////
//// Record codecs are closed, so a reader that does not know `note` refuses
//// `{"id":"a","note":"n"}`. Release 1 reads and writes `{"id"}`. Release 2
//// reads both formats with `codec.formats` and still builds new values in
//// the old one, so release 1 reads everything release 2 writes. Release 3
//// builds new values in the new format, which every release-2 reader
//// already reads, and writes back. A value keeps the format it was read
//// in, so a release-2 service that reads a release-3 document and writes it
//// back keeps the note.

import json/blueprint/codec.{type Codec}
import json/blueprint/contract
import json/blueprint/value

// snips-start: formats
/// The first format, which release 1 reads and writes.
pub type V1 {
  V1(id: String)
}

/// The format with the note.
pub type V2 {
  V2(id: String, note: String)
}

/// What release 2 holds: a value in one of the formats it reads.
pub type Record {
  RecordV1(V1)
  RecordV2(V2)
}

pub fn record_codec() -> Codec(Record) {
  codec.formats({
    use v1 <- codec.format(v1_codec(), RecordV1)
    use v2 <- codec.format(v2_codec(), RecordV2)
    codec.format_of(fn(record) {
      case record {
        RecordV1(record) -> v1(record)
        RecordV2(record) -> v2(record)
      }
    })
  })
}

fn v1_codec() -> Codec(V1) {
  use <- codec.record
  use id <- codec.field("id", codec.string(), get: fn(r: V1) { r.id })
  codec.build(fn(row) { V1(id: id(row)) })
}

fn v2_codec() -> Codec(V2) {
  use <- codec.record
  use id <- codec.field("id", codec.string(), get: fn(r: V2) { r.id })
  use note <- codec.field("note", codec.string(), get: fn(r: V2) { r.note })
  codec.build(fn(row) { V2(id: id(row), note: note(row)) })
}

// snips-end: formats

// snips-start: new-value
/// Release 2 builds a new record in the format release 1 reads.
pub fn new_record(id: String) -> Record {
  RecordV1(V1(id:))
}

// snips-end: new-value

/// Runs the example and returns what it shows.
pub fn demonstrate() -> String {
  let release_3_document = "{\"id\":\"a\",\"note\":\"n\"}"
  // Release 2 reads a release-3 document and writes it back unchanged.
  let assert Ok(read) = codec.decode_json(record_codec(), release_3_document)
  assert read == RecordV2(V2("a", "n"))
  let assert Ok(written_back) = codec.encode_json(record_codec(), read)
  assert written_back == release_3_document
  // A new value is written in the format release 1 reads.
  let assert Ok(written_new) =
    codec.encode_json(record_codec(), new_record("b"))
  let assert Ok(V1("b")) = codec.decode_json(v1_codec(), written_new)
  // The published schema accepts both formats.
  let assert Ok(schema) = codec.schema_json(record_codec())
  let assert Ok(published) = contract.parse(schema, value.default_limits())
  let assert Ok(parsed) = value.parse(written_new, value.default_limits())
  let assert Ok(_) = contract.validate(published, parsed)
  let assert Ok(parsed) = value.parse(written_back, value.default_limits())
  let assert Ok(_) = contract.validate(published, parsed)
  "written back: "
  <> written_back
  <> "\nwritten new: "
  <> written_new
  <> "\nschema: "
  <> schema
}
