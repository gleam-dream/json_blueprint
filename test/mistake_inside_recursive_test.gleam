//// `schema` finds a mistake inside `codec.recursive`, also one that no other
//// part of the codec leads to, and ends for a type that contains itself.

import gleam/list
import gleam/option.{type Option}
import json/blueprint/codec.{type Codec}
import json/blueprint/contract
import stopping

type Tree {
  Tree(children: List(Tree), more: List(Tree))
}

/// Its two fields hold the same function, so a walk that opened each again
/// would double at every level.
fn tree_codec() -> Codec(Tree) {
  use <- codec.record
  use children <- codec.field(
    "children",
    codec.list(codec.recursive(tree_codec)),
    get: fn(t: Tree) { t.children },
  )
  use more <- codec.field(
    "more",
    codec.list(codec.recursive(tree_codec)),
    get: fn(t: Tree) { t.more },
  )
  codec.build(fn(row) { Tree(children: children(row), more: more(row)) })
}

/// The same with a function made anew at each opening, which JavaScript
/// cannot tell from the one before.
fn tree_from(depth: Int) -> Codec(Tree) {
  use <- codec.record
  use children <- codec.field(
    "children",
    codec.list(codec.recursive(fn() { tree_from(depth + 1) })),
    get: fn(t: Tree) { t.children },
  )
  use more <- codec.field(
    "more",
    codec.list(codec.recursive(fn() { tree_from(depth + 1) })),
    get: fn(t: Tree) { t.more },
  )
  codec.build(fn(row) { Tree(children: children(row), more: more(row)) })
}

fn twice_named() -> Codec(Int) {
  use <- codec.record
  use _ <- codec.field("a", codec.int(), get: fn(n) { n })
  use a <- codec.field("a", codec.int(), get: fn(n) { n })
  codec.build(fn(row) { a(row) })
}

/// The mistake is behind `count` more `recursive`.
fn behind(count: Int) -> Codec(Int) {
  case count {
    0 -> twice_named()
    _ -> codec.recursive(fn() { behind(count - 1) })
  }
}

type Pair {
  Pair(tree: Option(Tree), broken: List(Int))
}

/// The mistake is beside a type that contains itself.
fn beside_a_tree(tree: Codec(Tree), broken: Codec(Int)) -> Codec(Pair) {
  use <- codec.record
  use tree <- codec.optional_field("tree", tree, get: fn(p: Pair) { p.tree })
  use broken <- codec.field("broken", codec.list(broken), get: fn(p: Pair) {
    p.broken
  })
  codec.build(fn(row) { Pair(tree: tree(row), broken: broken(row)) })
}

pub fn schema_finds_a_mistake_inside_recursive_test() {
  let mistake = codec.DuplicateFieldName("a")
  let broken = codec.recursive(twice_named)
  stopping.with(fn() { codec.schema(broken) }, mistake)
  stopping.with(fn() { codec.schema(behind(3)) }, mistake)
  stopping.with(fn() { contract.from_codec(broken) }, mistake)

  // Through each kind of codec that holds others.
  stopping.with(fn() { codec.schema(codec.list(broken)) }, mistake)
  stopping.with(fn() { codec.schema(codec.nullable(broken)) }, mistake)
  stopping.with(fn() { codec.schema(codec.describe(broken, "x")) }, mistake)
  stopping.with(fn() { codec.schema(codec.pair(codec.int(), broken)) }, mistake)
  stopping.with(
    fn() { codec.schema(codec.map(broken, fn(n) { n }, fn(n) { n })) },
    mistake,
  )
  stopping.with(
    fn() {
      codec.schema(
        codec.union({
          use one <- codec.variant("one", codec.int(), fn(n) { n })
          use two <- codec.variant("two", broken, fn(n) { n })
          codec.match(fn(n) {
            case n {
              1 -> one(n)
              _ -> two(n)
            }
          })
        }),
      )
    },
    mistake,
  )
  stopping.with(
    fn() {
      codec.schema(
        codec.formats({
          use one <- codec.format(codec.int(), fn(n) { n })
          use two <- codec.format(broken, fn(n) { n })
          codec.format_of(fn(n) {
            case n {
              1 -> one(n)
              _ -> two(n)
            }
          })
        }),
      )
    },
    mistake,
  )
  stopping.with(
    fn() { codec.schema(beside_a_tree(tree_codec(), behind(20))) },
    mistake,
  )
}

pub fn a_mistake_beside_an_endless_type_is_found_test() {
  stopping.with(
    fn() { codec.schema(beside_a_tree(tree_from(0), behind(3))) },
    codec.DuplicateFieldName("a"),
  )
}

pub fn a_sound_type_that_contains_itself_still_has_no_schema_test() {
  list.each([tree_codec(), tree_from(0)], fn(tree) {
    assert codec.schema(tree) == Error(codec.UnknownSchema)
    assert codec.decode_json(
        tree,
        "{\"children\":[{\"children\":[],\"more\":[]}],\"more\":[]}",
      )
      == Ok(Tree([Tree([], [])], []))
  })
}
