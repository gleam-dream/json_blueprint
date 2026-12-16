//// `codec.string_enum` for tests whose enums are not the subject: the label
//// function is read from the listed pairs. Application code writes the
//// label function as a `case`, so Gleam checks it for exhaustiveness.

import gleam/list
import json/blueprint/codec.{type Codec}

pub fn string_enum(variants: List(#(String, a))) -> Codec(a) {
  codec.string_enum(variants, fn(item) { label_of(variants, item) })
}

pub fn label_of(variants: List(#(String, a)), item: a) -> String {
  case list.find(variants, fn(variant) { variant.1 == item }) {
    Ok(#(label, _)) -> label
    Error(Nil) -> panic as "enum_support: a value missing from the enum"
  }
}
