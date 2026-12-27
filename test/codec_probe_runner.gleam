//// Writes `test/codec_probe_expected.gleam` from the probe's current output:
////
//// ```sh
//// gleam run -m codec_probe_runner > test/codec_probe_expected.gleam
//// gleam format test/codec_probe_expected.gleam
//// ```
////
//// Run it only where `codec_probe_expected` says its lines may be replaced.

import codec_probe
import gleam/io
import gleam/list
import gleam/string

pub fn main() -> Nil {
  io.println(
    "//// Expected output of `codec_probe.lines()`, written by\n"
    <> "//// `codec_probe_runner`. Every line was generated on json_blueprint 2.1.1\n"
    <> "//// (commit 323f133) with Gleam 1.19.2, Erlang/OTP 29 and Node 24, and is\n"
    <> "//// the same on both targets, except the `adr-0018` cases: they follow\n"
    <> "//// ADR 0018 (2.2.0), which changed them from 2.1.1. `nullable null\n"
    <> "//// inside` follows ADR 0024, which refuses a nullable around a codec that\n"
    <> "//// can write null where it is defined. The record cases follow ADR 0028:\n"
    <> "//// a record block runs once for each use and gets no value, and a check\n"
    <> "//// across fields runs over the whole record. `contract decode` and `decoder\n"
    <> "//// failure` follow ADR 0030: a codec holds no value of its own, and a\n"
    <> "//// validated value is decoded without building the schema again. A line\n"
    <> "//// changes only in a commit that names the design or ADR change it follows;\n"
    <> "//// new cases are appended.\n\n"
    <> "pub const lines = [\n"
    <> string.join(
      list.map(codec_probe.lines(), fn(line) { "  \"" <> escape(line) <> "\"," }),
      "\n",
    )
    <> "\n]",
  )
}

fn escape(text: String) -> String {
  text
  |> string.replace("\\", "\\\\")
  |> string.replace("\"", "\\\"")
  |> string.replace("\n", "\\n")
}
