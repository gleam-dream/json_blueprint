#!/usr/bin/env python3
"""Convert record codecs from the 4.x form to `codec.record` and `codec.build`.

    python3 convert_records.py PROJECT...

Rewrites the .gleam files under src, test and dev of each PROJECT, a folder
with a gleam.toml. Run it on a clean checkout, then run `gleam format` and
`gleam check`. Convert packages that use each other's field helpers in one
call, so that both sides change.

It writes all files or none. When a record needs a person, it names the file,
the line and the reason, writes nothing and exits 1: convert that record by
hand and run it again, because a record already in the new form is left alone.
docs/MIGRATION.md says what is left to do by hand.

    use name <- codec.field("name", codec.string(), get: fn(u) { u.name })
    codec.success(User(name:))

becomes

    use <- codec.record
    use name <- codec.field("name", codec.string(), get: fn(u) { u.name })
    codec.build(fn(row) { User(name: name(row)) })
"""

import collections
import pathlib
import re
import sys

OPENING, CLOSING = "([{", ")]}"


class ByHand(Exception):
    """This block needs a person; the message says why."""


class AlreadyConverted(Exception):
    """This block opens with `record` or ends in `build`."""


# --- reading Gleam text ------------------------------------------------------


def after_literal(text, i):
    """The index after the string or comment that starts at i, or i."""
    if text[i] == '"':
        i += 1
        while text[i] != '"':
            i += 2 if text[i] == "\\" else 1
        return i + 1
    if text.startswith("//", i):
        end = text.find("\n", i)
        return len(text) if end < 0 else end
    return i


def after_bracket(text, i):
    """The index after the bracket that closes the one opened just before i."""
    depth = 1
    while i < len(text):
        skipped = after_literal(text, i)
        if skipped != i:
            i = skipped
            continue
        if text[i] in OPENING:
            depth += 1
        elif text[i] in CLOSING:
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    raise ValueError("a bracket is not closed")


def indentation(lines, default=0):
    widths = [len(line) - len(line.lstrip()) for line in lines if line.strip()]
    return min(widths, default=default)


def statement_starts(body, indent):
    """Where each statement at this block's own indentation starts."""
    starts, i, depth, line_start = [], 0, 0, True
    while i < len(body):
        if line_start:
            spaces = re.compile(" *").match(body, i)
            i = spaces.end()
            line_start = False
            first = body[i : i + 2] or " "
            if (
                depth == 0
                and len(spaces[0]) == indent
                and re.match(r'[A-Za-z_#\[{"0-9]|<<', first)
            ):
                starts.append(i)
            continue
        skipped = after_literal(body, i)
        if skipped != i:
            i = skipped
            continue
        if body[i] in OPENING:
            depth += 1
        elif body[i] in CLOSING:
            depth -= 1
        elif body[i] == "\n":
            line_start = True
        i += 1
    return starts


# --- values become readers ---------------------------------------------------


def with_readers(names, expression):
    """`expression` with each of `names` read from `row`, and whether any was."""
    converted, used = replace_names(names, expression)
    without_strings = re.sub(r'"(?:\\.|[^"\\])*"', '""', expression)
    if used and re.search(r"\b(case|let|use)\b|\bfn\(", without_strings):
        # An inner binding may shadow a field, so read the fields first and
        # leave the expression as it was written.
        reads = [
            f"let {name} = {name}(row)"
            for name in sorted(names)
            if replace_names({name}, expression)[1]
        ]
        return "\n" + "\n".join(reads) + "\n" + expression, True
    return converted, used


def replace_names(names, expression):
    out, i, used = "", 0, False
    while i < len(expression):
        skipped = after_literal(expression, i)
        if skipped != i:
            out += expression[i:skipped]
            i = skipped
            continue
        word = re.compile(r"[A-Za-z_]\w*").match(expression, i)
        if not word:
            out += expression[i]
            i += 1
            continue
        name, i = word[0], word.end()
        before = out.rstrip()[-1:]
        rest = expression[i:]
        is_access = out.endswith(".")
        is_module = re.match(r"\.[A-Z]", rest)
        if name not in names or is_access or is_module:
            out += name
            continue
        label = re.match(r"\s*:\s*([,)]?)", rest)
        if label and before in ("(", ","):
            if label[1] or rest.strip() == ":":
                # The shorthand `User(name:)`.
                out += f"{name}: {name}(row)"
                i += rest.index(":") + 1
                used = True
            else:
                out += name
        elif label:
            out += name
        else:
            out += name + "(row)"
            used = True
    return out, used


def row_function(names, expression):
    body, used = with_readers(names, expression.strip().rstrip(","))
    return f"fn({'row' if used else '_'}) {{ {body} }}"


# --- one file ----------------------------------------------------------------


class File:
    """One module that imports the codec module under the name `codec`."""

    def __init__(self, path, codec):
        self.path = path
        self.module = path.stem
        self.codec = codec
        self.text = path.read_text()
        self.kept = []


class Conversion:
    def __init__(self, files):
        self.files = files
        # Functions that end in a field step, as `module.name`: a `use` of one
        # is a field step too.
        self.helpers = set()
        self.counts = collections.Counter()
        self.by_hand = []

    def run(self):
        prepared = {}
        for file in self.files:
            text = self.set_aside_converted(file)
            prepared[file] = self.convert_helper_signatures(file, text)
        converted = {}
        for file in self.files:
            text = self.convert_helper_calls(prepared[file])
            text = self.convert_blocks(file, text)
            text = self.convert_empty_records(file, text)
            text = re.sub(
                r"//@@(\d+)@@\n", lambda mark: file.kept[int(mark[1])], text
            )
            if text != file.text:
                converted[file] = text
        return converted

    def set_aside_converted(self, file):
        """Replace each function already in the new form by a mark."""
        text, codec = file.text, file.codec
        starts = [m.start() for m in re.finditer(r"^(?:pub )?fn \w+\(", text, re.M)]
        if not starts:
            return text
        out = text[: starts[0]]
        for start, end in zip(starts, starts[1:] + [len(text)]):
            part = text[start:end]
            close = part.find("\n}\n") + 3
            function = part[:close] if close > 2 else ""
            signature = part[: part.find("{\n")]
            has_old_record = re.search(rf"\b{codec}\.success\(", function)
            if not has_old_record and re.search(
                rf"\b{codec}\.(record\b|Record\(|Row\()", function
            ):
                if f"{codec}.Row(" in signature:
                    name = re.match(r"(?:pub )?fn (\w+)", part)[1]
                    self.helpers.add(f"{file.module}.{name}")
                file.kept.append(function)
                part = f"//@@{len(file.kept) - 1}@@\n" + part[close:]
            out += part
        return out

    def convert_helper_signatures(self, file, text):
        """A function that takes the rest of a record, `next: fn(a) ->
        Codec(r)`, takes a function of a reader and returns a Record."""
        codec = file.codec

        def convert(match):
            record = match["record"]
            parameters = re.sub(
                rf"fn\(([^()]*(?:\([^()]*\))*[^()]*)\)\s*->\s*(?:\w+\.)?Codec\({record}\)",
                rf"fn(fn({codec}.Row({record})) -> \1) -> {codec}.Record({record})",
                match["parameters"],
            )
            if parameters == match["parameters"]:
                return match[0]
            self.helpers.add(f"{file.module}.{match['name']}")
            changed = match[0].replace(match["parameters"], parameters)
            return re.sub(
                r"->\s*(?:\w+\.)?Codec\(\w+\)\s*\{$",
                f"-> {codec}.Record({record}) {{",
                changed,
            )

        for local in re.finditer(r"\n\s+let (\w+) = fn\(", text):
            body = text.find("{", after_bracket(text, local.end()))
            if body < 0 or "\n" in text[after_bracket(text, local.end()) : body]:
                continue
            if re.match(
                rf"\s*(fn\([^)]*\) \{{\s*)?{codec}\.(optional_)?field\(",
                text[body + 1 :],
            ):
                self.helpers.add(f"{file.module}.{local[1]}")
        return re.sub(
            r"\n(?:pub )?fn (?P<name>\w+)\("
            r"(?P<parameters>(?:[^{}]|\{[^}]*\})*?)\)"
            r"\s*->\s*(?:\w+\.)?Codec\((?P<record>\w+)\)\s*\{",
            convert,
            text,
        )

    def convert_helper_calls(self, text):
        """`then: fn(x) { next(E) }`: x is a reader now."""
        position = 0
        while match := re.compile(r"then: fn\((\w+)\) \{").search(text, position):
            end = after_bracket(text, match.end())
            inner = text[match.end() : end - 1]
            position = match.end()
            call = re.match(r"\s*next\(", inner)
            if call:
                value = inner[call.end() : after_bracket(inner, call.end()) - 1]
                read, _ = with_readers({match[1]}, value.strip())
                changed = f"then: fn({match[1]}) {{ next(fn(row) {{ {read} }}) }}"
                text = text[: match.start()] + changed + text[end:]
        return text

    def convert_blocks(self, file, text):
        finished = set()
        while (changed := self.convert_one_block(file, text, finished)) is not None:
            text = changed
        return text

    def convert_one_block(self, file, text, finished):
        """The text with its first unfinished block converted, or None. Outer
        blocks come first, and the records inside them on later calls."""
        opened, i = [], 0
        while i < len(text):
            skipped = after_literal(text, i)
            if skipped != i:
                i = skipped
                continue
            if text[i] == "{":
                opened.append(i)
            i += 1
        for start in opened:
            end = after_bracket(text, start + 1)
            body = text[start + 1 : end - 1]
            if "use " not in body or body in finished:
                continue
            function = max(
                text.rfind("\nfn ", 0, start), text.rfind("\npub fn ", 0, start), 0
            )
            signature = text[function:start].split("{", 1)[0]
            in_helper = bool(re.search(r"Record\(\w+\)\s*$", signature))
            # Another block may have the same text, so a block is finished only
            # when nothing in it changes.
            try:
                changed = Block(self, file, in_helper).convert(body)
            except AlreadyConverted:
                finished.add(body)
                continue
            except ByHand as reason:
                finished.add(body)
                line = text.count("\n", 0, start) + 1
                self.by_hand.append((file.path, line, str(reason)))
                continue
            if changed is None or changed == body:
                finished.add(body)
                continue
            self.counts["helpers" if in_helper else "records"] += 1
            finished.add(changed)
            return text[: start + 1] + changed + text[end - 1 :]
        return None

    def convert_empty_records(self, file, text):
        """`success` with no field before it."""
        codec, position = file.codec, 0
        while match := re.compile(rf"\b{codec}\.success\(").search(text, position):
            position = match.end()
            line = text[text.rfind("\n", 0, match.start()) + 1 : match.start()]
            if "//" in line:
                continue
            end = after_bracket(text, match.end())
            value = text[match.end() : end - 1].strip().rstrip(",")
            changed = f"{codec}.record(fn() {{ {codec}.build(fn(_) {{ {value} }}) }})"
            text = text[: match.start()] + changed + text[end:]
            position = match.start() + len(changed)
            self.counts["records without fields"] += 1
        return text


class Block:
    """The steps of one record, or of one helper that adds fields to one."""

    def __init__(self, conversion, file, in_helper):
        self.helpers = conversion.helpers
        self.module = file.module
        self.codec = file.codec
        self.in_helper = in_helper

    def is_field_step(self, statement):
        step = re.match(
            r"use (\w+)(?:: [^<]+)? <- ((?:\w+\.)?\w+)", statement
        )
        if not step:
            return False
        function = step[2]
        if function in (f"{self.codec}.field", f"{self.codec}.optional_field"):
            return True
        qualified = function if "." in function else f"{self.module}.{function}"
        return qualified in self.helpers

    def convert(self, body, names=(), opens_record=True):
        """The converted body, or None when it has no field step."""
        lines = [
            line
            for line in body.split("\n")[1:]
            if not line.strip().startswith("//")
        ]
        indent = indentation(lines)
        starts = statement_starts(body, indent)
        if any(
            re.match(rf"use <- {self.codec}\.record\b", body[start:])
            for start in starts
        ):
            raise AlreadyConverted
        steps = [
            i for i, start in enumerate(starts) if self.is_field_step(body[start:])
        ]
        if steps and "\n" not in body.strip():
            raise ByHand("a record on one line")
        if not steps:
            if not opens_record and starts:
                last = starts[-1]
                return body[:last] + self.convert_end(body[last:], names)
            return None
        names = set(names)
        ends = starts[1:] + [len(body)]
        out = ""
        for i in range(steps[0], len(starts)):
            statement = body[starts[i] : ends[i]]
            if i == len(starts) - 1:
                out += self.convert_end(statement, names)
            else:
                out += self.convert_statement(statement, names)
        if opens_record and not self.in_helper:
            out = f"use <- {self.codec}.record\n" + " " * indent + out
        return body[: starts[steps[0]]] + out

    def convert_statement(self, statement, names):
        """A statement before the end. Adds the name that it binds."""
        statement = re.sub(r"^use Nil <-", "use _ <-", statement)
        if statement.startswith("use "):
            bound = re.match(r"use (\w+)", statement)
            if bound:
                names.add(bound[1])
            elif replace_names(names, statement)[1]:
                raise ByHand("a `use` without a name over a decoded value")
            return statement
        if statement.startswith("let "):
            bound = re.match(r"let (\w+) = ", statement)
            if not bound:
                raise ByHand("a `let` pattern between fields")
            value, used = with_readers(names, statement[bound.end() :])
            if not used:
                return statement
            # Leave a comment that stands before the next step outside.
            comment = re.search(r"\n\s*//", value)
            cut = comment.start() if comment else len(value.rstrip())
            names.add(bound[1])
            return f"let {bound[1]} = fn(row) {{ {value[:cut]} }}{value[cut:]}"
        raise ByHand("between fields: " + statement[:30].split("\n")[0])

    def convert_end(self, expression, names):
        """The end of a record: `success`, a helper's `next`, a block, or a
        `case` whose branches end in one of these."""
        text = expression.strip()
        before = expression[: len(expression) - len(expression.lstrip())]
        after = expression[len(expression.rstrip()) :]
        codec = self.codec
        if re.match(rf"{codec}\.build\(", text):
            raise AlreadyConverted
        if end := re.match(rf"{codec}\.success\(", text):
            close = after_bracket(text, end.end())
            if text[close:].strip():
                raise ByHand("the record continues after `success`")
            value = text[end.end() : close - 1]
            return f"{before}{codec}.build({row_function(names, value)}){after}"
        if self.in_helper and (end := re.match(r"next\(", text)):
            close = after_bracket(text, end.end())
            value = text[end.end() : close - 1]
            return f"{before}next({row_function(names, value)}){text[close:]}{after}"
        if text.startswith("case "):
            return before + self.convert_case(text, names) + after
        if text.startswith("{") and after_bracket(text, 1) == len(text):
            inner = self.convert(text[1:-1], names, opens_record=False)
            return f"{before}{{{inner}}}{after}"
        if self.in_helper and re.match(rf"({codec}\.)?\w*field\w*\(", text):
            return expression
        raise ByHand("the record ends in " + text[:40].split("\n")[0])

    def convert_case(self, text, names):
        brace = len("case ")
        while text[brace] != "{":
            brace = after_bracket(text, brace + 1) if text[brace] == "(" else brace + 1
        if replace_names(names, text[len("case ") : brace])[1]:
            raise ByHand("the fields that follow depend on a decoded value")
        close = after_bracket(text, brace + 1)
        body = text[brace + 1 : close - 1]
        starts = statement_starts(body, indentation(body.split("\n")))
        out = body[: starts[0]]
        for start, end in zip(starts, starts[1:] + [len(body)]):
            branch = body[start:end]
            arrow = branch.index("->") + 2
            out += branch[:arrow] + self.convert_end(branch[arrow:], names)
        return text[: brace + 1] + out + text[close - 1 :]


def modules(project):
    """Each module of the project that imports the codec module."""
    for folder in ("src", "test", "dev"):
        for path in sorted((project / folder).rglob("*.gleam")):
            found = re.search(
                r"^import json/blueprint/codec(?:\.\{([^}]*)\})?(?: as (\w+))?",
                path.read_text(),
                re.M,
            )
            if found:
                yield File(path, found[2] or "codec"), found[1] or ""


def main(projects):
    if not projects:
        sys.exit(__doc__)
    files, unqualified = [], []
    for project in map(pathlib.Path, projects):
        if not (project / "gleam.toml").is_file():
            sys.exit(f"{project} has no gleam.toml")
        for file, imported in modules(project):
            files.append(file)
            if re.search(r"\b(field|optional_field|success)\b", imported):
                unqualified.append(
                    (file.path, 1, "field functions are imported without `codec.`")
                )
    conversion = Conversion(files)
    converted = conversion.run()
    by_hand = unqualified + conversion.by_hand
    for path, line, reason in by_hand:
        print(f"{path}:{line}: convert by hand: {reason}")
    if by_hand:
        sys.exit(f"nothing written: {len(by_hand)} to convert by hand first")
    for file, text in converted.items():
        file.path.write_text(text)
    for what, count in conversion.counts.items():
        print(f"{count} {what}")
    print(f"{len(converted)} files written")
    for file in files:
        text = converted.get(file, file.text)
        for number, line in enumerate(text.split("\n"), 1):
            if re.search(rf"//.*\b{file.codec}\.success\(", line):
                print(f"{file.path}:{number}: a comment still shows the old form")


if __name__ == "__main__":
    main(sys.argv[1:])
