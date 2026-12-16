//// Which shard of a split run owns a test module. `./check part gleam-test K/N` runs the
//// tests of shard K of N: it sets `GENESIS_TEST_SHARD=K/N`, and every `owned_test.run`
//// reports a test of another shard skipped before its body starts.
////
//// The modules of `heavy_modules` are placed first, biggest first (equal seconds by
//// name), each on the shard with the least seconds so far (a tie to the lower number).
//// Every other module goes to shard `h mod N + 1`, with `h = (31 * h + byte) mod 1000003`
//// over its path below `test/` without `.gleam`, so a module keeps its shard when others
//// are added or removed.

import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/string
import support/database_support
import support/number_support

/// The module's shard of `count`, from 1.
pub fn owner(module module: String, count count: Int) -> Int {
  case list.key_find(heavy_placement(count), module) {
    Ok(shard) -> shard
    Error(Nil) -> hash(module) % count + 1
  }
}

/// Whether the module belongs to shard `shard` of `count`.
pub fn owns(module module: String, shard shard: Int, count count: Int) -> Bool {
  owner(module:, count:) == shard
}

/// The shard `K/N` names, with 1 <= K <= N.
pub fn parse(text text: String) -> Option(#(Int, Int)) {
  case string.split(text, "/") {
    [shard, count] ->
      case int.parse(shard), int.parse(count) {
        Ok(shard), Ok(count) if shard >= 1 && shard <= count ->
          Some(#(shard, count))
        _, _ -> None
      }
    _ -> None
  }
}

/// The modules the greedy placement puts first, each with the seconds of its tests in
/// CI run 45126989760, the check of a branch that holds the split of game_wire_test
/// (the summary's ten slowest modules, all from the one run so the seconds share a
/// scale). The tail of the other modules has no measure and goes by hash. The ten
/// split 203.4, 181.6 and 224.0 seconds over three shards.
pub fn heavy_modules() -> List(#(String, Float)) {
  [
    #("shared/spell/table_value_test", 102.5),
    #("platform/store/account_store_test", 78.9),
    #("scripts/data/apply_migrations_test", 66.7),
    #("root/game_wire_quest_test", 58.1),
    #("character/quest/objective_test", 56.9),
    #("root/migration_start_test", 56.7),
    #("root/sigterm_test", 56.7),
    #("shared/spell/spell_area_test", 45.8),
    #("shared/spell/spell_plan_lasting_test", 44.2),
    #("character/ability/limited_action_set_test", 42.5),
  ]
}

/// The seconds of heavy modules each shard of `count` holds, from shard 1.
pub fn heavy_loads(count count: Int) -> List(Float) {
  let placed = placement(count)
  list.map(number_support.counting(from: 1, count: count), fn(shard) {
    list.fold(placed, 0.0, fn(sum, row) {
      case row.1 == shard {
        True -> sum +. row.2
        False -> sum
      }
    })
  })
}

/// Each heavy module with its shard of `count`, placed once per run: `owner` asks for
/// it at every test.
fn heavy_placement(count: Int) -> List(#(String, Int)) {
  database_support.once(
    "test_shard_heavy_placement_" <> int.to_string(count),
    fn() { list.map(placement(count), fn(row) { #(row.0, row.1) }) },
  )
}

/// Each heavy module with its shard and its seconds, in the order placed.
fn placement(count: Int) -> List(#(String, Int, Float)) {
  heavy_modules()
  |> list.sort(fn(a, b) {
    case float.compare(b.1, a.1) {
      order.Eq -> string.compare(a.0, b.0)
      other -> other
    }
  })
  |> list.fold(
    #(
      [],
      list.map(number_support.counting(from: 1, count: count), fn(_) { 0.0 }),
    ),
    fn(state, heavy) {
      let #(placed, loads) = state
      let shard = least_loaded(loads)
      let loads =
        list.index_map(loads, fn(load, index) {
          case index + 1 == shard {
            True -> load +. heavy.1
            False -> load
          }
        })
      #([#(heavy.0, shard, heavy.1), ..placed], loads)
    },
  )
  |> fn(state) { list.reverse(state.0) }
}

/// The number of the shard with the least load, the lower number on a tie.
fn least_loaded(loads: List(Float)) -> Int {
  let #(_, shard) =
    list.index_fold(loads, #(1.0e300, 1), fn(best, load, index) {
      case load <. best.0 {
        True -> #(load, index + 1)
        False -> best
      }
    })
  shard
}

fn hash(module: String) -> Int {
  string.to_utf_codepoints(module)
  |> list.fold(0, fn(h, codepoint) {
    { 31 * h + string.utf_codepoint_to_int(codepoint) } % 1_000_003
  })
}
