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
/// CI run 49630557407 (the check of the branch that holds the split of the bot measure's
/// twelve-row test into two six-row halves; the summary's thirty slowest modules, all from
/// the one run so the seconds share a scale). The tail of the other modules has no
/// measure and goes by hash. The thirty split 825.8, 828.9 and 828.4 seconds over
/// three shards.
pub fn heavy_modules() -> List(#(String, Float)) {
  [
    #("root/game_connection_viewers_test", 214.3),
    #("root/content/content_load_test", 174.7),
    #("bots/quest_plan_test", 154.7),
    #("character/quest/objective_test", 143.2),
    #("shared/creature/spawn_summon_test", 137.4),
    #("shared/creature/spawn_test", 128.7),
    #("shared/unit/player_streams_test", 128.5),
    #("platform/store/account_store_test", 117.4),
    #("shared/spell/spell_area_test", 113.8),
    #("root/migration_start_test", 101.3),
    #("shared/spell/table_value_test", 100.2),
    #("tools/message_codec_test", 79.8),
    #("shared/item/item_property_test", 78.3),
    #("shared/spell/spell_plan_lasting_test", 72.9),
    #("character/quest/quest_turn_in_test", 66.6),
    #("shared/spell/spell_plan_periodic_proxy_test", 60.6),
    #("bots/sitting_bot_test", 59.5),
    #("map/objective_spawn_test", 56.3),
    #("scripts/data/apply_migrations_test", 53.9),
    #("root/sigterm_test", 52.3),
    #("tools/wire_replay_test", 50.9),
    #("root/unit_take_test", 49.6),
    #("shared/creature/creature_special_test", 47.5),
    #("root/game_wire_ability_test", 43.1),
    #("character/achievement_earn_test", 41.4),
    #("shared/spell/spell_plan_later_test", 39.8),
    #("platform/store/pool_outage_store_test", 36.0),
    #("character/ability/limited_action_set_test", 29.2),
    #("platform/socket/wire_session_test", 27.7),
    #("shared/spell/spell_plan_test", 23.5),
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
