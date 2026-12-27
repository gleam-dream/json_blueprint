# Give a position only where one is known

<a id="adr-0031"></a>

- **Decision.** `value.ParseError` is the list of reasons itself. `InvalidUtf8` holds the byte offset, line and column of the first invalid byte. `value.Location` and `value.ParseReason` are removed.
- **Problem.** The native parsers of the two targets share no position. Every failure but invalid UTF-8 therefore carried `Location(0, 0, 0)`, a value documented as "unknown", or the first byte. A caller could print line 0 or take it for a real place.
- **Alternatives.** An `Option(Location)` beside the reason still allows a position on a reason that never has one. A position for each reason needs a parser of our own, which native parsing replaced for speed.
- **Consequences.** A breaking change for code that matches a parse error, found by the compiler. `describe_parse_error` gives the same text, except that a text over the byte limit no longer claims line 1, column 1.
- **Evidence.** `test/value_parse_test.gleam`.
