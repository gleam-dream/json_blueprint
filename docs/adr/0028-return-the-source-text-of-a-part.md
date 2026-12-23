# Return the source text of a part

<a id="adr-0028"></a>

- **Decision.** `json/blueprint/source` checks a document as `value.parse` does, under the same limits and with the same errors, and then returns parts of it as they were written. `parse` gives a `Source`, `field` and `items` give the parts of an object or array, and `text` gives the text of a part.
- **Problem.** `Value` keeps the meaning of a document, not its text: `20.0` is written back as `2e1`, and key order follows the target. An application that must hand on a part unchanged, such as the tool arguments a model wrote, had to search the text itself, without the promise that a piece is valid JSON.
- **Rules.**
  - *A `Source` is always one valid JSON value.* The whole document is checked first, so cutting needs to follow only strings and nesting.
  - *Names are compared as they are read.* A key written `"\u0061rgs"` is found as `args`. A repeated name is refused by the parser, so a name never has two answers.
  - *Text is the only bridge.* Codecs and `value.parse` read what `text` returns. No existing type or function changes.
  - *A kept text is a copy.* On Erlang a part of a binary keeps the whole binary alive, so `text` copies.
- **Alternatives.** A codec that returns source text would read best as a record field, but codecs also decode from a `Value`, which has no text left, and the native parsers report no positions on Erlang. Text kept inside `Value` costs every caller memory and makes equal values compare as different. One function that takes a path checks the document again for each part.
- **Consequences.** New public API, breaking nothing. Reading a part with a codec parses it a second time. Each `field` and `items` call reads its part once from start to end. JavaScript uses the same loop over bytes, which is slower there than on Erlang; a scanner over string positions can replace it without a change of behavior.
- **Evidence.** `test/source_test.gleam` checks 300 generated documents on both targets: each part has the text it was written with, and that text parses to the value the part has in the document. It also covers number forms, structure inside strings, escaped and repeated names, limits, the depth bound, a long document and the copy.
