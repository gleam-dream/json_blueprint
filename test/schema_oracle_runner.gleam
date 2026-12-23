//// Emits the schema oracle corpus as JSON lines for `test/schema_check.py`:
//// `gleam run -m schema_oracle_runner`.

import gleam/io
import gleam/list
import gleam/result
import json/blueprint/codec
import json/blueprint/contract
import json/blueprint/value
import schema_oracle_test.{type Family}

pub fn main() -> Nil {
  list.each(schema_oracle_test.corpus(), emit_cases)
}

fn emit_cases(family: Family) -> Nil {
  let schema_doc = codec.schema_document(family.schema)
  let assert Ok(loaded) = contract.load(schema_doc)
  let assert True = contract.same_schema(family.contract, loaded)
  let normalized_doc = codec.schema_document(contract.schema(loaded))

  use #(case_name, instance, _) <- list.each(family.cases)
  value.Object([
    #("case_id", value.String(family.name <> "/" <> case_name)),
    #("label", value.String(family.name)),
    #("schema", schema_doc),
    #("normalized_schema", normalized_doc),
    #("instance", instance),
    #("accepted", value.Bool(family.decodes(instance))),
    #(
      "runtime_accepted",
      value.Bool(result.is_ok(contract.validate(loaded, instance))),
    ),
  ])
  |> value.to_string
  |> io.println
}
