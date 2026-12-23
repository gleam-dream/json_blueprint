#!/bin/sh
# Programs that must not compile, one per file in test/refused. Each is
# compiled alone in a copy of the package and must fail with the compiler
# message its first line names, in the refused file itself.
set -eu
cd "$(dirname "$0")/.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM
cp -R src gleam.toml manifest.toml "$work/"
# Reuse the downloaded dependencies when the package was built before.
if [ -d build/packages ]; then
  mkdir "$work/build"
  cp -R build/packages "$work/build/packages"
fi

failed=0
for program in test/refused/*.gleam.txt; do
  name=$(basename "$program" .gleam.txt)
  expected=$(sed -n '1s|^//// expect: ||p' "$program")
  [ -n "$expected" ] || {
    echo "$program names no expected message" >&2; exit 1
  }
  cp "$program" "$work/src/refused_program.gleam"
  if (cd "$work" && gleam check) >"$work/log" 2>&1; then
    echo "$name compiles, and must not" >&2
    failed=1
  elif ! grep -q "src/refused_program.gleam" "$work/log" ||
    ! grep -qF "$expected" "$work/log" ||
    grep -q "Syntax error\|Unknown module\|Unknown variable" "$work/log"; then
    echo "$name is refused for another reason:" >&2
    cat "$work/log" >&2
    failed=1
  else
    echo "refused: $name"
  fi
done
exit "$failed"
