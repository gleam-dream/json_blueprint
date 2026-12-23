#!/bin/sh
# Run from the repository Nix shell. Generation is an explicit build task.
set -eu
cd "$(dirname "$0")/.."
repository=$(pwd)
consumer="$repository/examples/codegen"
output=$(mktemp -d)
trap 'rm -rf "$output"' EXIT HUP INT TERM
(
  cd "$consumer/generate"
  rm -rf build/dev/erlang/schema_order_generate build/dev/javascript/schema_order_generate

  gleam build --warnings-as-errors
  SCHEMA_OUTPUT="$output" gleam run -m generate_order
)

mkdir -p "$output/consumer"
cp -R "$consumer/src" "$consumer/test" "$consumer/schema" "$consumer/check-generated.sh" "$consumer/gleam.toml" "$consumer/manifest.toml" "$output/consumer/"
cp -R "$output/commerce" "$output/projection" "$output/consumer/src/"
python3 - "$output/consumer/gleam.toml" "$repository" <<'PYCODE'
import json
from pathlib import Path
import sys
path = Path(sys.argv[1])
path.write_text(path.read_text().replace('path = "../.."', 'path = ' + json.dumps(sys.argv[2])))
PYCODE
consumer="$output/consumer"
(
  cd "$consumer"
  # The typed-definition export job codec: the committed module must be what its
  # definition generates.
  job=src/jobs/export_job_codec.gleam
  committed="$repository/examples/codegen/$job"
  sh check-generated.sh generate_export_job "$job"
  cmp "$job" "$committed"
  # The check must refuse an edited module, and a file that the generator does
  # not write, and leave both as they were.
  echo "// An edit by hand." >>"$job"
  cp "$job" "$output/edited.gleam"
  if sh check-generated.sh generate_export_job "$job" >"$output/check.log" 2>&1; then
    echo "check-generated.sh accepted an edited module" >&2
    exit 1
  fi
  grep -qF "$job is not what generate_export_job generates" "$output/check.log" || {
    cat "$output/check.log" >&2
    exit 1
  }
  cmp "$job" "$output/edited.gleam"
  cp "$committed" "$job"
  other=src/jobs/export_job.gleam
  if sh check-generated.sh generate_export_job "$other" >"$output/check.log" 2>&1; then
    echo "check-generated.sh accepted a file that is not generated" >&2
    exit 1
  fi
  grep -qF "$other is not what generate_export_job generates" "$output/check.log" || {
    cat "$output/check.log" >&2
    exit 1
  }
  cmp "$other" "$repository/examples/codegen/$other"
  cp "$committed" "$job"

  for target in erlang javascript; do
    gleam build --target="$target" --warnings-as-errors
    gleam test --target="$target"
  done
)
# Compile only production source, with development dependencies removed.
mkdir -p "$output/production"
cp -R "$consumer/src" "$output/production/src"
python3 - "$consumer" "$output/production" <<'PYCODE'
from pathlib import Path
import sys
consumer, production = map(Path, sys.argv[1:])
manifest = (consumer / "gleam.toml").read_text().split("[dev-dependencies]")[0]
(production / "gleam.toml").write_text(manifest)
PYCODE
(
  cd "$output/production"
  for target in erlang javascript; do
    gleam build --target="$target" --warnings-as-errors
  done
  # The positive production build above rules out unrelated dependency failures.
  cp "$repository/examples/codegen/number_is_not_float.gleam.txt" src/number_is_not_float.gleam
  for target in erlang javascript; do
    if gleam check --target="$target" >number-negative.log 2>&1; then
      echo "An exact Number was accepted as a native Float" >&2
      exit 1
    fi
    for expected in 'Type mismatch' 'number_is_not_float.gleam' 'Number' 'Float'; do
      if ! grep -qF "$expected" number-negative.log; then
        cat number-negative.log >&2
        exit 1
      fi
    done
  done
)
