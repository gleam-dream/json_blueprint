//// The `json/blueprint/source` module doc example, verbatim.

import gleam/result
import json/blueprint/source
import json/blueprint/value

pub fn arguments(event: String) -> Result(String, Nil) {
  use event <- result.try(
    source.parse(event, value.default_limits())
    |> result.replace_error(Nil),
  )
  use call <- result.try(source.field(event, "functionCall"))
  use arguments <- result.map(source.field(call, "args"))
  source.text(arguments)
}

pub fn source_module_example_test() {
  assert arguments("{\"functionCall\": {\"args\": {\"b\": 20.0, \"a\":1e2}}}")
    == Ok("{\"b\": 20.0, \"a\":1e2}")
}
