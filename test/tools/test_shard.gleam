//// Which shard of a split run owns a test module. `./check part gleam-test K/N` and
//// `./check part world-data K/N` run the tests of shard K of N: they set
//// `GENESIS_TEST_SHARD=K/N`, and every `owned_test.run` reports a test of another shard
//// skipped before its body starts.
////
//// The modules of `heavy_modules` are placed first, biggest first (equal seconds by
//// name), each on the shard with the least seconds so far, counting the seconds
//// `hashed_loads` gives it (a tie to the lower number).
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

/// The modules the greedy placement puts first, each with the mean of the seconds of
/// its tests in CI runs 49677581161 and 49681759187 (the checks of the branch that
/// holds the split of the bot measure; the ten slowest modules of each of the three
/// shards in each run; a module in one run's list only takes the least seconds of
/// that shard's list for the other run). The tail of the other modules has no
/// measure and goes by hash.
pub fn heavy_modules() -> List(#(String, Float)) {
  [
    #("root/content/content_load_test", 96.2),
    #("shared/unit/player_streams_test", 79.0),
    #("shared/spell/spell_area_test", 68.1),
    #("character/ability/limited_action_set_test", 61.6),
    #("character/quest/objective_test", 59.6),
    #("bots/quest_plan_test", 55.5),
    #("shared/creature/spawn_test", 55.4),
    #("root/game_connection_viewers_test", 49.7),
    #("tools/wire_replay_test", 47.7),
    #("shared/spell/table_value_test", 46.8),
    #("scripts/data/apply_migrations_test", 42.2),
    #("map/objective_spawn_test", 41.9),
    #("shared/spell/spell_plan_lasting_test", 41.3),
    #("platform/store/account_store_test", 39.5),
    #("root/sigterm_test", 38.8),
    #("tools/message_codec_test", 37.4),
    #("platform/store/pool_outage_store_test", 35.1),
    #("root/unit_take_test", 34.6),
    #("root/migration_start_test", 34.0),
    #("character/quest/quest_turn_in_test", 31.6),
    #("character/achievement_earn_test", 30.3),
    #("character/item/random_stat_test", 27.3),
    #("shared/item/item_property_test", 26.9),
    #("priv/migrations/named_schemas_test", 25.6),
    #("shared/spell/spell_plan_later_test", 22.9),
    #("map/map_test", 21.5),
    #("platform/socket/wire_session_test", 21.1),
    #("bots/sitting_bot_test", 20.4),
    #("shared/creature/creature_special_test", 20.0),
    #("tools/coverage_type_test", 18.9),
  ]
}

/// The seconds of the hashed modules each shard of `count` held in run 49681759187 (a
/// shard's total test time less the seconds of the thirty heavy modules it held): the heavy
/// modules are placed on top of them, so the shards' totals come out level. Only the
/// split in three is measured; another count starts at 0.
fn hashed_loads(count: Int) -> List(Float) {
  case count {
    3 -> [642.2, 540.9, 634.6]
    _ -> list.map(number_support.counting(from: 1, count: count), fn(_) { 0.0 })
  }
}

/// The seconds of every module each shard of `count` holds, from shard 1: the heavy
/// modules and the hashed ones.
pub fn total_loads(count count: Int) -> List(Float) {
  list.map2(heavy_loads(count:), hashed_loads(count), float.add)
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
  |> list.fold(#([], hashed_loads(count)), fn(state, heavy) {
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
  })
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
