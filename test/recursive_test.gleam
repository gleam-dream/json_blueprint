//// A type that contains itself. `codec.recursive` opens its codec only when a
//// value reaches it. Without it, a record that contains itself stops at once
//// with a message, and does not use up memory.

import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import json/blueprint/codec.{type Codec}
import json/blueprint/value

@external(erlang, "codec_test_ffi", "panic_message")
@external(javascript, "./codec_test_ffi.mjs", "panic_message")
fn panic_message(run: fn() -> a) -> Result(String, Nil)

pub type Tree {
  Tree(id: Int, kids: List(Tree))
}

fn tree() -> Codec(Tree) {
  use <- codec.record
  use kids <- codec.field(
    "kids",
    codec.list(codec.recursive(tree)),
    get: fn(t: Tree) { t.kids },
  )
  use id <- codec.field("id", codec.int(), get: fn(t: Tree) { t.id })
  codec.build(fn(row) { Tree(id: id(row), kids: kids(row)) })
}

pub type Chain {
  Chain(id: Int, next: Option(Chain))
}

fn chain() -> Codec(Chain) {
  use <- codec.record
  use id <- codec.field("id", codec.int(), get: fn(c: Chain) { c.id })
  use next <- codec.field(
    "next",
    codec.nullable(codec.recursive(chain)),
    get: fn(c: Chain) { c.next },
  )
  codec.build(fn(row) { Chain(id: id(row), next: next(row)) })
}

pub type Sum {
  Number(Int)
  Add(List(Sum))
}

/// A union builds its variants where it is written, so without `recursive`
/// this function would call itself without end.
fn sum() -> Codec(Sum) {
  codec.union({
    use number <- codec.variant("number", codec.int(), Number)
    use add <- codec.variant("add", codec.list(codec.recursive(sum)), Add)
    codec.match(fn(item) {
      case item {
        Number(n) -> number(n)
        Add(items) -> add(items)
      }
    })
  })
}

fn agrees(codec: Codec(a), item: a, text: String) -> Nil {
  assert codec.encode_json(codec, item) == Ok(text)
  assert codec.decode_json(codec, text) == Ok(item)
  let assert Ok(raw) = value.parse(text, value.default_limits())
  assert codec.decode(codec, raw) == Ok(item)
}

pub fn a_type_that_contains_itself_goes_both_ways_test() {
  agrees(
    tree(),
    Tree(1, [Tree(2, []), Tree(3, [Tree(4, [])])]),
    "{\"kids\":[{\"kids\":[],\"id\":2},{\"kids\":[{\"kids\":[],\"id\":4}],\"id\":3}],\"id\":1}",
  )
  agrees(
    chain(),
    Chain(1, Some(Chain(2, None))),
    "{\"id\":1,\"next\":{\"id\":2,\"next\":null}}",
  )
  let assert Ok(text) = codec.encode_json(sum(), Add([Number(1), Add([])]))
  assert codec.decode_json(sum(), text) == Ok(Add([Number(1), Add([])]))
}

pub fn an_error_inside_names_its_whole_path_test() {
  let assert Error(error) =
    codec.decode_json(
      tree(),
      "{\"kids\":[{\"kids\":[],\"id\":\"x\"}],\"id\":1}",
    )
  assert error.path == [codec.Field("kids"), codec.Index(0), codec.Field("id")]
}

/// Nesting in the document is bounded by the parser, not by the codec.
pub fn a_document_may_nest_deeper_than_definitions_may_test() {
  let deep =
    list.fold(list.repeat(Nil, 1000), Chain(0, None), fn(inner, _) {
      Chain(1, Some(inner))
    })
  let assert Ok(text) = codec.encode_json(chain(), deep)
  let assert Ok(raw) =
    value.parse(text, value.default_limits() |> value.with_max_depth(2000))
  assert codec.decode(chain(), raw) == Ok(deep)
  let assert Error(error) = codec.decode_json(chain(), text)
  assert codec.is_limit_exceeded(error)
}

/// The schema profile has no references, so no finite schema exists. The
/// codec says so and does not publish a part of it.
pub fn it_has_no_schema_test() {
  assert codec.schema(tree()) == Error(codec.UnknownSchema)
  assert codec.schema(sum()) == Error(codec.UnknownSchema)
}

fn endless() -> Codec(Tree) {
  use <- codec.record
  use id <- codec.field("id", codec.int(), get: fn(t: Tree) { t.id })
  use kids <- codec.field("kids", codec.list(endless()), get: fn(t: Tree) {
    t.kids
  })
  codec.build(fn(row) { Tree(id: id(row), kids: kids(row)) })
}

pub fn a_record_that_contains_itself_stops_with_a_message_test() {
  list.each(
    [
      fn() { codec.decode_json(endless(), "{\"id\":1,\"kids\":[]}") |> is_ok },
      fn() { codec.encode_json(endless(), Tree(1, [])) |> is_ok },
      fn() { codec.schema(endless()) |> is_ok },
      fn() { codec.decode_json(codec.list(endless()), "[]") |> is_ok },
    ],
    fn(use_it) {
      let assert Ok(message) = panic_message(use_it)
      assert string.contains(message, "contains itself")
      assert string.contains(message, "codec.recursive")
    },
  )
}

fn is_ok(outcome: Result(a, e)) -> Bool {
  case outcome {
    Ok(_) -> True
    Error(_) -> False
  }
}

fn nested(depth: Int) -> Codec(Int) {
  case depth {
    0 -> codec.int()
    _ -> {
      use <- codec.record
      use inner <- codec.field("in", nested(depth - 1), get: fn(n) { n })
      codec.build(inner)
    }
  }
}

/// Far more records inside each other than anyone writes still work.
pub fn many_nested_records_work_test() {
  let codec = nested(100)
  let assert Ok(text) = codec.encode_json(codec, 7)
  assert codec.decode_json(codec, text) == Ok(7)
}

pub type Node {
  Node(child: Child)
}

pub type Child {
  Leaf(Int)
  Inner(Node)
}

/// A variant is opened only when it is selected, so this one works without
/// `recursive`. Only its schema has no end.
fn node() -> Codec(Node) {
  use <- codec.record
  use child <- codec.field(
    "child",
    codec.union({
      use leaf <- codec.variant("leaf", codec.int(), Leaf)
      use inner <- codec.variant("inner", node(), Inner)
      codec.match(fn(child) {
        case child {
          Leaf(n) -> leaf(n)
          Inner(n) -> inner(n)
        }
      })
    }),
    get: fn(n: Node) { n.child },
  )
  codec.build(fn(row) { Node(child(row)) })
}

pub fn a_record_inside_its_own_variant_works_to_any_depth_test() {
  let deep =
    list.fold(list.repeat(Nil, 200), Node(Leaf(1)), fn(inner, _) {
      Node(Inner(inner))
    })
  let assert Ok(encoded) = codec.encode(node(), deep)
  assert codec.decode(node(), encoded) == Ok(deep)
  let assert Ok(message) = panic_message(fn() { codec.schema(node()) })
  assert string.contains(message, "contains itself")
}

fn in_formats() -> Codec(Node) {
  use <- codec.record
  use child <- codec.field(
    "child",
    codec.formats({
      use leaf <- codec.format(codec.int(), Leaf)
      use inner <- codec.format(in_formats(), Inner)
      codec.format_of(fn(child) {
        case child {
          Leaf(n) -> leaf(n)
          Inner(n) -> inner(n)
        }
      })
    }),
    get: fn(n: Node) { n.child },
  )
  codec.build(fn(row) { Node(child(row)) })
}

pub fn a_record_inside_its_own_format_set_stops_test() {
  let assert Ok(message) =
    panic_message(fn() { codec.decode_json(in_formats(), "{\"child\":1}") })
  assert string.contains(message, "contains itself")
}

/// The count of open records goes back after a panic that a caller catches.
pub fn a_caught_stop_leaves_nothing_behind_test() {
  list.each(list.repeat(Nil, 200), fn(_) {
    let assert Ok(_) = panic_message(fn() { codec.schema(endless()) })
  })
  many_nested_records_work_test()
}

pub type Sign {
  Not(Sign)
  Yes
}

fn sign() -> Codec(Sign) {
  codec.union({
    use not <- codec.variant("not", codec.recursive(sign), Not)
    use yes <- codec.unit_variant("yes", Yes)
    codec.match(fn(item) {
      case item {
        Not(inner) -> not(inner)
        Yes -> yes
      }
    })
  })
}

/// A union's placeholder is its first variant, which here has no end.
pub fn a_placeholder_without_an_end_stops_with_a_message_test() {
  agrees(sign(), Not(Yes), "{\"tag\":\"not\",\"value\":{\"tag\":\"yes\"}}")
  let assert Ok(message) = panic_message(fn() { codec.placeholder(sign()) })
  assert string.contains(message, "first variant")
}

/// `decoder` needs a placeholder for a document that it refuses. `schema`
/// finds the missing end first, so no document is the first to show it.
pub fn the_schema_finds_a_placeholder_without_an_end_test() {
  let assert Ok(message) = panic_message(fn() { codec.schema(sign()) })
  assert string.contains(message, "first variant")
  let described = codec.describe(sign(), "x")
  let assert Ok(message) = panic_message(fn() { codec.schema(described) })
  assert string.contains(message, "first variant")
}

/// A list's placeholder is empty, so it has an end whatever its items are.
pub fn a_codec_that_reads_every_document_keeps_its_answer_test() {
  let signs = codec.list(sign())
  assert codec.schema(signs) == Error(codec.UnknownSchema)
  let assert Error(_) = json.parse("[{\"tag\":\"zzz\"}]", codec.decoder(signs))
}
