//// `contract.value_codec` as a `Codec(Value)`, the 3.x shape, for tests of
//// validation through a codec. Encoding validates the raw value against an
//// unconstrained contract first, so `value_codec` validates it again against
//// its own contract and reports a refusal as an `EncodeError`, as 3.x did.

import json/blueprint/codec.{type Codec}
import json/blueprint/contract.{type Contract, type ValidatedValue}
import json/blueprint/value.{type Value}

pub fn raw(contract: Contract) -> Codec(Value) {
  contract.value_codec(contract)
  |> codec.map(decode: contract.value, encode: unchecked)
}

/// `raw` validated against a contract that accepts every value.
pub fn unchecked(raw: Value) -> ValidatedValue {
  let assert Ok(any) = contract.from_codec(codec.value())
  let assert Ok(validated) = contract.validate(any, raw)
  validated
}
