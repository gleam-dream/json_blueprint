//// A part of a document handed on exactly as it was written, such as the
//// arguments a model chose for a tool call, beside a part read by a codec.

import gleam/result
import json/blueprint/codec
import json/blueprint/source
import json/blueprint/value

pub type Call {
  Call(name: String, arguments: String)
}

/// The tool's name, and its arguments as the model wrote them.
pub fn read_call(event: String) -> Result(Call, Nil) {
  use event <- result.try(
    source.parse(event, value.default_limits())
    |> result.replace_error(Nil),
  )
  use call <- result.try(source.field(event, "functionCall"))
  use name <- result.try(source.field(call, "name"))
  use name <- result.try(
    codec.decode_json(codec.string(), source.text(name))
    |> result.replace_error(Nil),
  )
  use arguments <- result.map(source.field(call, "args"))
  Call(name, source.text(arguments))
}

/// Runs the example and returns what it shows.
pub fn demonstrate() -> String {
  let event =
    "{\"id\": 1, \"functionCall\": {\"name\": \"pay\", \"args\": {\"b\": 20.0, \"a\": 1e2}}}"
  assert read_call(event) == Ok(Call("pay", "{\"b\": 20.0, \"a\": 1e2}"))
  "tool arguments keep their number forms, spaces and key order"
}
