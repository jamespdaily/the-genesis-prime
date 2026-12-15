//// The shard rule: a pure function from a test module's name and the shard count to
//// the one shard that runs it.

import gleam/float
import gleam/list
import gleam/option
import gleam/string
import simplifile
import tools/owned_test
import tools/test_shard

/// Every test module under `test/`, named as its path below `test/` without `.gleam`.
fn test_modules() -> List(String) {
  let assert Ok(files) = simplifile.get_files("test")
  files
  |> list.filter(string.ends_with(_, "_test.gleam"))
  |> list.map(fn(path) {
    path
    |> string.drop_start(string.length("test/"))
    |> string.drop_end(string.length(".gleam"))
  })
}

/// 1 to `count`.
fn numbers(count: Int) -> List(Int) {
  list.index_map(list.repeat(Nil, count), fn(_, index) { index + 1 })
}

pub fn a_shard_runs_only_the_modules_of_its_list_and_the_shards_hold_every_module_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let modules = test_modules()
  assert modules != [] as "the test folder holds test modules"
  list.each(numbers(4), fn(count) {
    let shards = numbers(count)
    list.each(modules, fn(module) {
      let owners =
        list.filter(shards, fn(shard) {
          test_shard.owns(module:, shard:, count:)
        })
      assert owners == [test_shard.owner(module:, count:)]
        as {
          module
          <> " belongs to exactly one of the "
          <> string.inspect(count)
          <> " shards"
        }
    })
    list.each(shards, fn(shard) {
      assert list.any(modules, test_shard.owns(_, shard:, count:))
        as { "shard " <> string.inspect(shard) <> " runs at least one module" }
    })
  })
}

pub fn the_heaviest_modules_are_placed_first_on_the_shard_with_the_least_load_test() -> Nil {
  use <- owned_test.run(10_000)
  // The measured seconds of the ten heaviest modules, greedily placed (heaviest
  // first, equal seconds by name, each on the shard of least load so far, a tie on
  // the lower number), hold 203.4, 181.6 and 224.0 s over three shards.
  let loads = test_shard.heavy_loads(count: 3)
  assert list.map(loads, float.to_precision(_, 1)) == [203.4, 181.6, 224.0]
  assert list.length(test_shard.heavy_modules()) == 10
}

pub fn a_module_keeps_its_shard_when_others_are_added_test() -> Nil {
  use <- owned_test.run(10_000)
  // The shard is a function of the module's name and the count alone, so a test
  // file added or removed moves no other module.
  let modules = test_modules()
  let before = list.map(modules, test_shard.owner(_, count: 3))
  let with_others = ["zz/added_one_test", "aa/added_two_test", ..modules]
  let after = list.drop(list.map(with_others, test_shard.owner(_, count: 3)), 2)
  assert before == after
  assert list.all(before, fn(shard) { shard >= 1 && shard <= 3 })
  assert test_shard.parse("2/3") == option.Some(#(2, 3))
  assert test_shard.parse("0/3") == option.None
  assert test_shard.parse("4/3") == option.None
  assert test_shard.parse("two") == option.None
}

pub fn every_heavy_module_is_a_gleam_file_of_the_test_folder_test() -> Nil {
  use <- owned_test.run(10_000)
  // A heavy module renamed or removed would be placed by the hash like any other
  // and leave its shard lighter than the placement counts, so each is a real file.
  let modules = test_modules()
  assert test_shard.heavy_modules() != [] as "the heavy list names modules"
  list.each(test_shard.heavy_modules(), fn(heavy) {
    assert list.contains(modules, heavy.0)
      as { heavy.0 <> " is a test module under test/" }
  })
}
