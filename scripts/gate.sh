#!/bin/sh
# Compile and test the runtime and source generators in one package on both
# targets, then the separate usage and schema-generation consumers.
# Each package's own build output is removed first, so a stale module cannot
# hide a missing one. Python oracles compare the finite schema and number cases.
set -eu
cd "$(dirname "$0")/.."

native_output=$(mktemp -d)
trap 'rm -rf "$native_output"' EXIT HUP INT TERM
erlang_sources="src test examples/src examples/test examples/codegen/src examples/codegen/test examples/codegen/generate/src"
# A consumer builds its path dependency's test modules too, so two Erlang
# modules with one name would shadow each other depending on code-path order.
duplicate_modules=$(find $erlang_sources -name '*.erl' -type f -exec basename {} \; | sort | uniq -d)
if [ -n "$duplicate_modules" ]; then
  echo "Erlang module names must be unique across packages: $duplicate_modules" >&2
  exit 1
fi
find $erlang_sources -name '*.erl' -type f -exec erlc -Werror -o "$native_output" {} +

echo "== json_blueprint"
rm -rf build/dev/erlang/json_blueprint build/dev/javascript/json_blueprint
gleam build --target=erlang --warnings-as-errors
gleam build --target=javascript --warnings-as-errors
gleam test --target=erlang
gleam test --target=javascript
sh scripts/check-refused-programs.sh
python3 test/convert_records_check.py
node test/unsupported_runtime_check.mjs
node test/lost_source_text_check.mjs
node test/source_text_oracle_check.mjs

# Regenerate the typed and schema fixtures in a copy, compile them, and require
# the committed fixtures used by the parity tests above to match them.
generation_work="$native_output/generation"
mkdir "$generation_work"
cp -R src test gleam.toml manifest.toml "$generation_work/"
(
  cd "$generation_work"
  gleam run -m compiled_codec_runner
  gleam run -m schema_codegen_runner
  gleam format test/generated
  gleam build --target=erlang --warnings-as-errors
  gleam build --target=javascript --warnings-as-errors
)
if ! diff -ru test/generated "$generation_work/test/generated"; then
  echo "test/generated is stale: run the two generators, then gleam format test/generated" >&2
  exit 1
fi

echo "== examples"
(
  cd examples
  rm -rf build/dev/erlang/json_blueprint_examples build/dev/javascript/json_blueprint_examples

  gleam build --target=erlang --warnings-as-errors
  gleam build --target=javascript --warnings-as-errors
  gleam test --target=erlang
  gleam test --target=javascript
  gleam run --target=erlang >/dev/null
)

sh scripts/check-schema-consumer.sh

python3 test/schema_check.py
python3 test/schema_profile_check.py
python3 test/upstream_schema_check.py

python3 test/number_check.py

python3 test/parser_check.py

gleam export package-interface --out "$native_output/interface.json"
python3 test/copy_cost_coverage_check.py "$native_output/interface.json"
