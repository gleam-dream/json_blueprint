//// The schema oracle corpus: each family is a codec and instances it must
//// accept or reject. `schema_oracle_runner` emits the same corpus for
//// `schema_check.py`, which checks the emitted schemas with Python
//// `jsonschema` Draft 2020-12 against `schema_manifest.json`.

import gleam/list
import gleam/option.{type Option}
import gleam/result
import json/blueprint/codec
import json/blueprint/contract
import json/blueprint/number
import json/blueprint/value

pub type Priority {
  Low
  Normal
  Urgent
}

pub type DecorativeLabel {
  EmptyLabel
  QuotedUnicodeLabel
}

pub type PriorityRequest {
  PriorityRequest(priority: Priority, note: Option(Option(String)))
}

pub type UpdateRecord {
  UpdateRecord(name: String, note: Option(Option(String)))
}

pub type Decision {
  Approve(quantity: Int)
  Decline(reason: String)
}

pub type Signal {
  Dim(level: Int)
  Blink(pattern: List(Bool))
  On
  Off
}

fn int_num(n: Int) -> number.Number {
  let assert Ok(num) = number.from_int(n)
  num
}

fn int_value(n: Int) -> value.Value {
  value.Number(int_num(n))
}

// --- corpus codecs -----------------------------------------------------------

fn priority_codec() -> codec.Codec(Priority) {
  codec.string_enum([#("low", Low), #("normal", Normal), #("urgent", Urgent)])
}

fn decorative_codec() -> codec.Codec(DecorativeLabel) {
  codec.string_enum([#("", EmptyLabel), #("quoted \"雪猫", QuotedUnicodeLabel)])
}

fn priority_request_codec() -> codec.Codec(PriorityRequest) {
  use <- codec.record
  use priority <- codec.field("priority", priority_codec(), get: fn(r) {
    r.priority
  })
  use note <- codec.optional_field(
    "note",
    codec.nullable(codec.string()),
    get: fn(r) { r.note },
  )
  codec.build(fn(row) {
    PriorityRequest(priority: priority(row), note: note(row))
  })
}

fn update_record_codec() -> codec.Codec(UpdateRecord) {
  use <- codec.record
  use name <- codec.field("name", codec.string(), get: fn(r) { r.name })
  use note <- codec.optional_field(
    "note",
    codec.nullable(codec.string()),
    get: fn(r) { r.note },
  )
  codec.build(fn(row) { UpdateRecord(name: name(row), note: note(row)) })
}

fn decision_codec() -> codec.Codec(Decision) {
  let approve = {
    use <- codec.record
    use quantity <- codec.field(
      "quantity",
      codec.integer_between(1, 100),
      get: fn(q) { q },
    )
    codec.build(fn(row) { quantity(row) })
  }
  let decline = {
    use <- codec.record
    use reason <- codec.field("reason", codec.string(), get: fn(r) { r })
    codec.build(fn(row) { reason(row) })
  }
  codec.union({
    use approve <- codec.variant("approve", approve, Approve)
    use decline <- codec.variant("decline", decline, Decline)
    codec.match(fn(decision) {
      case decision {
        Approve(quantity) -> approve(quantity)
        Decline(reason) -> decline(reason)
      }
    })
  })
}

fn signal_codec() -> codec.Codec(Signal) {
  codec.union({
    use dim <- codec.variant("dim", codec.integer_between(0, 10), Dim)
    use blink <- codec.variant("blink", codec.list(codec.bool()), Blink)
    use on <- codec.unit_variant("on", On)
    use off <- codec.unit_variant("off", Off)
    codec.match(fn(signal) {
      case signal {
        Dim(level) -> dim(level)
        Blink(pattern) -> blink(pattern)
        On -> on
        Off -> off
      }
    })
  })
}

fn empty_object_codec() -> codec.Codec(Nil) {
  codec.record(fn() { codec.build(fn(_) { Nil }) })
}

/// A record with a pass-through field, whose schema is `{}`.
fn any_field_codec() -> codec.Codec(#(String, value.Value)) {
  use <- codec.record
  use kind <- codec.field("kind", codec.string(), get: fn(e) { e.0 })
  use payload <- codec.field("payload", codec.value(), get: fn(e) { e.1 })
  codec.build(fn(row) { #(kind(row), payload(row)) })
}

// --- corpus ------------------------------------------------------------------

/// A name, an instance, and whether the family's codec accepts it.
pub type Case =
  #(String, value.Value, Bool)

/// A codec and its cases, without the codec's type, so that families of
/// different types share one list.
pub type Family {
  Family(
    name: String,
    schema: codec.Schema,
    contract: contract.Contract,
    decodes: fn(value.Value) -> Bool,
    decodes_validated: fn(contract.ValidatedValue) -> Bool,
    cases: List(Case),
  )
}

fn family(name: String, codec: codec.Codec(a), cases: List(Case)) -> Family {
  let assert Ok(schema) = codec.schema(codec)
  let assert Ok(contract) = contract.from_codec(codec)
  Family(
    name:,
    schema:,
    contract:,
    decodes: fn(raw) { result.is_ok(codec.decode(codec, raw)) },
    decodes_validated: fn(validated) {
      result.is_ok(codec.decode(codec, contract.value(validated)))
    },
    cases:,
  )
}

/// Every family, in the order of `schema_manifest.json`.
pub fn corpus() -> List(Family) {
  [
    family("finite-priority", priority_codec(), [
      #("valid-low", value.String("low"), True),
      #("valid-normal", value.String("normal"), True),
      #("valid-urgent", value.String("urgent"), True),
      #("rejected-uppercase", value.String("LOW"), False),
      #("rejected-unknown-enum", value.String("critical"), False),
      #("rejected-empty-string", value.String(""), False),
      #("rejected-type-integer", int_value(1), False),
      #("rejected-type-null", value.Null, False),
    ]),
    family("finite-unusual-labels", decorative_codec(), [
      #("valid-empty-label", value.String(""), True),
      #("valid-quoted-unicode", value.String("quoted \"雪猫"), True),
      #("rejected-missing-prefix", value.String("雪猫"), False),
      #("rejected-type-bool", value.Bool(True), False),
    ]),
    family("finite-object", priority_request_codec(), [
      #(
        "valid-required-only",
        value.Object([#("priority", value.String("urgent"))]),
        True,
      ),
      #(
        "valid-with-null-note",
        value.Object([
          #("priority", value.String("normal")),
          #("note", value.Null),
        ]),
        True,
      ),
      #(
        "valid-with-string-note",
        value.Object([
          #("priority", value.String("low")),
          #("note", value.String("hello")),
        ]),
        True,
      ),
      #(
        "rejected-invalid-enum-field",
        value.Object([#("priority", value.String("critical"))]),
        False,
      ),
      #(
        "rejected-null-required-field",
        value.Object([#("priority", value.Null)]),
        False,
      ),
      #(
        "rejected-extra-property",
        value.Object([
          #("priority", value.String("low")),
          #("extra", value.Null),
        ]),
        False,
      ),
      #("rejected-missing-required-field", value.Object([]), False),
    ]),
    family(
      "finite-list-nullable",
      codec.list(codec.nullable(priority_codec())),
      [
        #("valid-empty-list", value.Array([]), True),
        #(
          "valid-mixed-elements",
          value.Array([value.String("low"), value.Null, value.String("urgent")]),
          True,
        ),
        #(
          "rejected-invalid-element",
          value.Array([value.String("normal"), value.String("critical")]),
          False,
        ),
        #("rejected-type-null", value.Null, False),
      ],
    ),
    family("text", codec.string(), [
      #("valid-string", value.String("hello"), True),
      #("rejected-type-number", int_value(1), False),
      #("rejected-type-null", value.Null, False),
    ]),
    family("integer", codec.int(), [
      #("valid-zero", int_value(0), True),
      #("rejected-type-string", value.String("1"), False),
      #("rejected-type-bool", value.Bool(True), False),
    ]),
    family("boolean", codec.bool(), [
      #("valid-false", value.Bool(False), True),
      #("rejected-type-number", int_value(0), False),
    ]),
    family("pair", codec.pair(codec.string(), codec.int()), [
      #(
        "valid-string-int-pair",
        value.Array([value.String("a"), int_value(1)]),
        True,
      ),
      #("rejected-empty-array", value.Array([]), False),
      #("rejected-single-element", value.Array([value.String("a")]), False),
      #(
        "rejected-three-elements",
        value.Array([value.String("a"), int_value(1), int_value(2)]),
        False,
      ),
      #(
        "rejected-reversed-element-types",
        value.Array([int_value(1), value.String("a")]),
        False,
      ),
    ]),
    family("list-nullable", codec.list(codec.nullable(codec.int())), [
      #("valid-empty-list", value.Array([]), True),
      #("valid-null-and-int", value.Array([value.Null, int_value(2)]), True),
      #("rejected-string-element", value.Array([value.String("bad")]), False),
      #("rejected-type-null", value.Null, False),
    ]),
    family("empty-object", empty_object_codec(), [
      #("valid-empty-object", value.Object([]), True),
      #("rejected-with-property", value.Object([#("x", int_value(1))]), False),
      #("rejected-type-null", value.Null, False),
    ]),
    family("optional-nullable-record", update_record_codec(), [
      #(
        "valid-required-only",
        value.Object([#("name", value.String("Ada"))]),
        True,
      ),
      #(
        "valid-null-optional",
        value.Object([#("name", value.String("Ada")), #("note", value.Null)]),
        True,
      ),
      #(
        "valid-present-optional",
        value.Object([
          #("name", value.String("Ada")),
          #("note", value.String("hello")),
        ]),
        True,
      ),
      #(
        "rejected-wrong-type-optional",
        value.Object([#("name", value.String("Ada")), #("note", int_value(1))]),
        False,
      ),
      #(
        "rejected-unknown-property",
        value.Object([#("name", value.String("Ada")), #("unknown", value.Null)]),
        False,
      ),
      #("rejected-missing-required-field", value.Object([]), False),
    ]),
    family("inclusive-bounds", codec.integer_between(-2, 2), [
      #("rejected-below-minimum", int_value(-3), False),
      #("valid-minimum-boundary", int_value(-2), True),
      #("valid-middle-value", int_value(0), True),
      #("valid-maximum-boundary", int_value(2), True),
      #("rejected-above-maximum", int_value(3), False),
      #("rejected-type-string", value.String("2"), False),
    ]),
    family("tagged-decision", decision_codec(), [
      #(
        "valid-approve-branch",
        value.Object([
          #("tag", value.String("approve")),
          #("value", value.Object([#("quantity", int_value(1))])),
        ]),
        True,
      ),
      #(
        "rejected-approve-out-of-range",
        value.Object([
          #("tag", value.String("approve")),
          #("value", value.Object([#("quantity", int_value(0))])),
        ]),
        False,
      ),
      #(
        "valid-decline-branch",
        value.Object([
          #("tag", value.String("decline")),
          #("value", value.Object([#("reason", value.String("stock"))])),
        ]),
        True,
      ),
      #(
        "rejected-unknown-tag",
        value.Object([#("tag", value.String("unknown")), #("value", value.Null)]),
        False,
      ),
      #(
        "rejected-missing-value-field",
        value.Object([#("tag", value.String("approve"))]),
        False,
      ),
      #(
        "rejected-extra-property-in-branch",
        value.Object([
          #("tag", value.String("decline")),
          #(
            "value",
            value.Object([
              #("reason", value.String("stock")),
              #("extra", value.Bool(True)),
            ]),
          ),
        ]),
        False,
      ),
    ]),
    family("union-unit-variants", signal_codec(), signal_instances()),
    family("any-value", codec.value(), any_value_instances()),
    family("any-field-record", any_field_codec(), any_field_instances()),
  ]
}

/// The `any-value` family.
fn any_value_instances() -> List(Case) {
  [
    #("valid-null", value.Null, True),
    #("valid-boolean", value.Bool(False), True),
    #("valid-number", int_value(7), True),
    #("valid-string", value.String("text"), True),
    #("valid-array", value.Array([value.Null, int_value(1)]), True),
    #("valid-object", value.Object([#("nested", value.Array([]))]), True),
  ]
}

/// The `any-field-record` family.
fn any_field_instances() -> List(Case) {
  [
    #(
      "valid-object-payload",
      value.Object([
        #("kind", value.String("result")),
        #("payload", value.Object([#("ok", value.Bool(True))])),
      ]),
      True,
    ),
    #(
      "valid-array-payload",
      value.Object([
        #("kind", value.String("list")),
        #("payload", value.Array([int_value(1), value.String("two")])),
      ]),
      True,
    ),
    #(
      "valid-null-payload",
      value.Object([#("kind", value.String("none")), #("payload", value.Null)]),
      True,
    ),
    #(
      "rejected-missing-payload",
      value.Object([#("kind", value.String("result"))]),
      False,
    ),
    #(
      "rejected-extra-member",
      value.Object([
        #("kind", value.String("result")),
        #("payload", int_value(1)),
        #("extra", value.Null),
      ]),
      False,
    ),
    #(
      "rejected-kind-not-string",
      value.Object([#("kind", int_value(1)), #("payload", int_value(1))]),
      False,
    ),
  ]
}

/// The `union-unit-variants` family.
fn signal_instances() -> List(Case) {
  [
    #("valid-unit-on", value.Object([#("tag", value.String("on"))]), True),
    #("valid-unit-off", value.Object([#("tag", value.String("off"))]), True),
    #(
      "valid-payload-dim",
      value.Object([#("tag", value.String("dim")), #("value", int_value(10))]),
      True,
    ),
    #(
      "valid-payload-blink",
      value.Object([
        #("tag", value.String("blink")),
        #("value", value.Array([value.Bool(True), value.Bool(False)])),
      ]),
      True,
    ),
    #(
      "rejected-unit-with-value",
      value.Object([#("tag", value.String("on")), #("value", value.Null)]),
      False,
    ),
    #(
      "rejected-payload-missing-value",
      value.Object([#("tag", value.String("dim"))]),
      False,
    ),
    #(
      "rejected-payload-out-of-range",
      value.Object([#("tag", value.String("dim")), #("value", int_value(11))]),
      False,
    ),
    #(
      "rejected-unknown-tag",
      value.Object([#("tag", value.String("strobe"))]),
      False,
    ),
    #("rejected-missing-tag", value.Object([]), False),
    #(
      "rejected-non-string-tag",
      value.Object([#("tag", value.Bool(True))]),
      False,
    ),
    #(
      "rejected-extra-member",
      value.Object([#("tag", value.String("off")), #("note", value.Null)]),
      False,
    ),
    #("rejected-type-string", value.String("on"), False),
  ]
}

// --- the check ---------------------------------------------------------------

/// Decoding and contract validation agree on every case, and the schema
/// document loads back to the codec's contract. A failure names its case.
pub fn corpus_test() {
  use family <- list.each(corpus())
  let schema_doc = codec.schema_document(family.schema)
  let assert Ok(loaded) = contract.load(schema_doc)
  assert #(family.name, contract.same_schema(family.contract, loaded))
    == #(family.name, True)
  let assert Ok(reparsed) =
    contract.parse(value.to_string(schema_doc), value.default_limits())
  assert #(family.name, contract.same_schema(family.contract, reparsed))
    == #(family.name, True)

  use #(name, instance, accepted) <- list.each(family.cases)
  let validated = case contract.validate(loaded, instance) {
    // A validated value decodes through the contract.
    Ok(validated) -> Ok(family.decodes_validated(validated))
    Error(_) -> Error(Nil)
  }
  let expected = case accepted {
    True -> Ok(True)
    False -> Error(Nil)
  }
  assert #(family.name, name, family.decodes(instance), validated)
    == #(family.name, name, accepted, expected)
}
