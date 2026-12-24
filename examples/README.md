# Examples

Each codec example compiles and runs against this checkout on Erlang and
JavaScript. The [README](../README.md) illustrates the record and union examples;
documentation consistency is reviewed manually.

```sh
nix develop --command sh -c 'cd examples && gleam run'              # print each result
nix develop --command sh -c 'cd examples && gleam test --target erlang'
nix develop --command sh -c 'cd examples && gleam test --target javascript'
```

`sh scripts/gate.sh` builds the package with warnings as errors and runs both test
targets.

| Module in `src/examples/` | Shows                                                            |
| ------------------------- | ---------------------------------------------------------------- |
| `record`                  | encode, strict decode and schema from one record codec           |
| `optional_fields`         | absent, `null` and a value for optional and nullable fields      |
| `unions`                  | tagged union with a unit variant                                 |
| `custom_types`            | `try_map` conversions and a check of one field against another   |
| `errors`                  | paths, limit errors and a definition checked as data             |
| `gleam_json_bridge`       | the same codec through `gleam/json`                              |
| `larger_inputs`           | raising parser limits                                            |
| `runtime_schema`          | loading and validating against a schema that arrives at runtime  |
| `schema_inspection`       | reading a schema with `codec.view` and mapping its enum labels   |
| `runtime_enum`            | an enum whose labels arrive at run time, or why they are refused |
| `child_codecs`            | child codecs built in their fields, and the `let` form to avoid  |
| `format_change`           | a record that gains a field, read in both formats, readers first |

[`test/copy_cost_test.gleam`](test/copy_cost_test.gleam) bounds the size of a
process copy of the `runtime_enum` and `child_codecs` codecs on Erlang. The
[codec practice guide](../docs/CODEC-PRACTICE.md) explains when to generate a
codec and when to write it with combinators.

The move from the removed 1.x API is a compiled test:
[`migration_test.gleam`](test/migration_test.gleam) moves one record from a 1.x
`Decoder` to a `Codec`, shows the wire differences that need review, and reads
a type that contains itself with `codec.recursive`.
[`migration_from_4_test.gleam`](test/migration_from_4_test.gleam) holds the new
form of each kind of 4.x field.

Build-time code generation, from a schema and from a typed definition, is the
separate [`examples/codegen`](codegen/README.md).

Follow the [migration guide](../docs/MIGRATION.md) for the package upgrade
steps and the separate review of codec wire formats.
