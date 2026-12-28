# Generated codec consumer

A separate consumer package that generates the codec of a fixed queue payload, `jobs/export_job`, from a typed definition with `json/blueprint/codegen.compile`. This is the path the [codec practice guide](../../docs/CODEC-PRACTICE.md#choose-generated-codecs-or-combinators) recommends for a fixed shape whose codec is hot or held by other processes, such as every worker that decodes the job: the generated codec refers to module functions and literals and captures no child codec. The definition and its runner are development modules under `test/`, because the definition refers to the application's native types; the generated module imports `gleam/json`, so the consumer depends on `gleam_json` directly. `test/export_job_test.gleam` checks the generated codec against its runtime definition and compares their copy sizes on Erlang.

## Run

From this directory in `nix develop ../..`:

```sh
gleam run -m generate_export_job
gleam format src/jobs/export_job_codec.gleam
gleam test --target erlang
gleam test --target javascript
```

To check a committed module instead of writing it, run `sh check-generated.sh generate_export_job src/jobs/export_job_codec.gleam`. It formats what the generator writes, compares it with the committed file and puts that file back. Copy the script to check generated modules in your own package.

From the repository root in the same shell, `sh scripts/check-codegen-consumer.sh` does the same in a disposable copy, tests both targets, and builds production output without development dependencies.

## Reference

The [generation design](../../docs/design/design-layer.pdf) states the contract this consumer exercises, and [ADR 0008](../../docs/adr/0008-development-time-source-generation.md) records the decision. The usage examples for the codec API are in [`examples/`](../../examples/README.md).
