"""The record converter: its output is the compiled module
test/converted_records.gleam, a second run changes nothing, and a project with
a record that needs a person stays as it was. `--write` renews the module."""

import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
BEFORE = (ROOT / "test/convert_records/before.gleam.txt").read_text()
EXPECTED = ROOT / "test/converted_records.gleam"

# Each record needs a person, and the reason that the script gives.
BY_HAND = {
    "the fields that follow depend on a decoded value": """
  use a <- codec.field("a", codec.int(), get: fn(n) { n })
  case a {
    _ -> codec.success(a)
  }
""",
    "the record ends in rest(a)": """
  use a <- codec.field("a", codec.int(), get: fn(n) { n })
  rest(a)
""",
    "a `let` pattern between fields": """
  use a <- codec.field("a", codec.int(), get: fn(n) { n })
  let #(b, _) = #(a, a)
  codec.success(b)
""",
}


def convert(project):
    return subprocess.run(
        [sys.executable, ROOT / "scripts/convert_records.py", project],
        capture_output=True,
        text=True,
    )


def project(folder, modules):
    (folder / "src").mkdir(parents=True)
    (folder / "gleam.toml").write_text('name = "trial"\n')
    for name, text in modules.items():
        (folder / "src" / f"{name}.gleam").write_text(text)
    return folder


def main():
    with tempfile.TemporaryDirectory() as work:
        work = pathlib.Path(work)

        good = project(work / "good", {"records": BEFORE})
        records = good / "src/records.gleam"
        run = convert(good)
        assert run.returncode == 0, run.stdout + run.stderr
        subprocess.run(["gleam", "format", records], check=True)
        converted = records.read_text()
        if "--write" in sys.argv:
            EXPECTED.write_text(converted)
        assert converted == EXPECTED.read_text(), (
            "test/converted_records.gleam is stale: run this check with --write "
            "and read the difference"
        )

        run = convert(good)
        assert run.returncode == 0, run.stdout + run.stderr
        assert records.read_text() == converted, "a second run changed the module"

        for number, (reason, body) in enumerate(BY_HAND.items()):
            text = f"import json/blueprint/codec\n\npub fn c() {{{body}}}\n"
            left = project(
                work / f"left{number}", {"good": BEFORE, "left": text}
            )
            run = convert(left)
            assert run.returncode == 1, f"converted: {reason}"
            assert f"left.gleam:3: convert by hand: {reason}" in run.stdout, run.stdout
            assert (left / "src/good.gleam").read_text() == BEFORE
            assert (left / "src/left.gleam").read_text() == text
    print("record converter: ok")


if __name__ == "__main__":
    main()
