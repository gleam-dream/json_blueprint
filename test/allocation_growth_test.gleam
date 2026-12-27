//// Ten times the data allocates about ten times the memory, on writing and on
//// reading. A conversion that copied what it had already built, or built a
//// codec again for each item it holds, would grow faster.

import copy_cost_fixtures as fixtures
import gleam/list
import gleam/string
import json/blueprint/codec.{type Codec}

/// Allocation is a BEAM measure; JavaScript reports -1 and skips the check.
@external(erlang, "copy_cost_ffi", "allocated_words")
@external(javascript, "./copy_cost_ffi.mjs", "allocated_words")
fn allocated_words(run: fn() -> a) -> Int

pub type Tree {
  Tree(id: Int, kids: List(Tree))
}

fn tree_codec() -> Codec(Tree) {
  use <- codec.record
  use id <- codec.field("id", codec.int(), get: fn(tree: Tree) { tree.id })
  use kids <- codec.field(
    "kids",
    codec.list(codec.recursive(tree_codec)),
    get: fn(tree: Tree) { tree.kids },
  )
  codec.build(fn(row) { Tree(id: id(row), kids: kids(row)) })
}

fn chain(depth: Int) -> Tree {
  case depth {
    0 -> Tree(0, [])
    _ -> Tree(depth, [chain(depth - 1)])
  }
}

fn checked(inner: Codec(String), layers: Int) -> Codec(String) {
  case layers {
    0 -> inner
    _ ->
      codec.try_map(
        inner,
        decode: fn(text) { Ok(string.append(text, "")) },
        encode: Ok,
      )
      |> checked(layers - 1)
  }
}

/// `larger` holds ten times the data of `smaller`.
fn grows_with_the_data(codec: Codec(a), smaller: a, larger: a) -> Nil {
  let assert Ok(small_text) = codec.encode_json(codec, smaller)
  let assert Ok(large_text) = codec.encode_json(codec, larger)
  assert at_most_twelve_times(fn() { codec.encode_json(codec, smaller) }, fn() {
    codec.encode_json(codec, larger)
  })
  assert at_most_twelve_times(
    fn() { codec.decode_json(codec, small_text) },
    fn() { codec.decode_json(codec, large_text) },
  )
}

fn at_most_twelve_times(small: fn() -> a, large: fn() -> a) -> Bool {
  case allocated_words(small) {
    -1 -> True
    words -> allocated_words(large) <= words * 12
  }
}

/// The measure itself finds a copy made again for each item.
pub fn growth_with_the_square_is_found_test() -> Nil {
  let build = fn(size) {
    fn() {
      list.fold(list.repeat(1, size), [], fn(built, item) {
        list.append(built, [item])
      })
    }
  }
  assert allocated_words(fn() { Nil }) == -1
    || !at_most_twelve_times(build(100), build(1000))
}

pub fn a_list_of_records_allocates_with_its_length_test() -> Nil {
  let person = fixtures.nobody()
  grows_with_the_data(
    codec.list(fixtures.profile_codec()),
    list.repeat(person, 100),
    list.repeat(person, 1000),
  )
}

pub fn a_list_of_checked_values_allocates_with_its_length_test() -> Nil {
  grows_with_the_data(
    codec.list(checked(codec.string(), 4)),
    list.repeat("2026-12-26", 100),
    list.repeat("2026-12-26", 1000),
  )
}

pub fn nested_records_allocate_with_their_depth_test() -> Nil {
  grows_with_the_data(tree_codec(), chain(6), chain(60))
}
