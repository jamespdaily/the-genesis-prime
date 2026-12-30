//// The exits of the start zones (genesis_prime/shared/player/zone_exit): where each one
//// lands the player, when it waits for its quest, and which rows the load refuses.
//// Expected values come from these places.
//// - The four exit objects (Creature2 27196, 32269, 39962, 46980) cast a yes-or-no activate
////   spell (ClientSideInteraction 266, 318, 544, 848, `ClientSideInteraction.interactionType`
////   4).
//// - The landings are the client's WorldLocation2 rows: 12354 is quest 3963's receiver
////   circle (World 51, WorldZone 23) and 23560 quest 6844's (World 51, WorldZone 1569);
////   20092 (World 22, WorldZone 484) and 24957 (World 22, WorldZone 1901) are the server's
////   guesses, the places of the client's "Teleport to ... from Skymap" spells.
//// - QuestObjective 12559 (quest 6844) is an arrival in zone 1558.
//// - Quest 5594 lists QuestObjective 8249, 8365 and 8366 in that order, flags 0, 3 and 3:
////   the last is closed until the two before it are done (`0x140553790`).
//// - The rows themselves are the ones the migrated database holds.

import genesis_prime/character/quest/quest_log
import genesis_prime/data/content/refusal
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/player/zone_exit.{NotAnExit, Row, StepsUndone}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/fixture_tables
import support/quest_support
import support/zone_exit_support
import tools/owned_test

const northern_wilds = 27_196

const everstar_grove = 32_269

const crimson_isle = 39_962

const levian_bay = 46_980

fn no_quests() -> QuestView {
  quest_support.view_of(rows: [])
}

fn landing(
  tables tables: table_store.Tables,
  quests quests: QuestView,
  creature creature: Int,
) -> Result(start_place.Place, zone_exit.Refusal) {
  zone_exit.landing(tables:, quests:, creature_id: Creature2Id(creature))
}

pub fn an_exit_lands_the_player_at_its_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  // #(the exit, the landing's World, its WorldZone)
  [
    #(northern_wilds, 51, 23),
    #(everstar_grove, 51, 1569),
    #(crimson_isle, 22, 484),
    #(levian_bay, 22, 1901),
  ]
  |> list.each(fn(row) {
    let #(creature, world_id, world_zone_id) = row
    let assert Ok(place) = landing(tables:, quests: no_quests(), creature:)
      as "a player with no quest of the exit's is taken"
    assert #(start_place.world_id(place), start_place.world_zone_id(place))
      == #(world_id, world_zone_id)
      as "the exit's landing row"
  })
  let assert Ok(celestion) =
    landing(tables:, quests: no_quests(), creature: everstar_grove)
    as "Everstar Grove's exit lands"
  assert list.contains(
    top_zone.chain(tables, start_place.world_zone_id(celestion)),
    1558,
  )
    as "the landing lies in the zone objective 12559 asks the player to reach"
  assert landing(tables:, quests: no_quests(), creature: 24_482)
    == Error(NotAnExit)
    as "a creature with no row is no exit"
}

pub fn an_exit_waits_for_the_steps_before_its_own_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = zone_exit_support.migrated(tables: fixture_tables.shared())
  let holding = fn(done) { quest_log_view(tables:, done:) }
  // #(why, the log, whether the exit takes the player)
  [
    #("8249 done and 8365 not used", holding([0]), False),
    #("8365 used before 8249 is done", holding([1]), False),
    #("8249 and 8365 done, so 8366 is open", holding([0, 1]), True),
    #("every objective done", holding([0, 1, 2]), True),
    #("the quest is not held", no_quests(), True),
  ]
  |> list.each(fn(row) {
    let #(why, quests, taken) = row
    case landing(tables:, quests:, creature: crimson_isle), taken {
      Ok(_), True -> Nil
      Error(StepsUndone(quest_id: 5594)), False -> Nil
      found, _ -> panic as { why <> ": " <> string.inspect(found) }
    }
  })
}

fn quest_log_view(
  tables tables: table_store.Tables,
  done done: List(Int),
) -> QuestView {
  quest_log.view(log: quest_support.logged(tables:, quest_id: 5594, done:))
}

pub fn a_wrong_exit_row_is_refused_by_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let good = Row(northern_wilds, 12_354, Some(5201))
  assert zone_exit.select(rows: [good], tables:) |> is_taken
    as "the row each case below changes is one the load takes"
  assert zone_exit.select(rows: [Row(everstar_grove, 23_560, None)], tables:)
    |> is_taken
    as "an exit whose yes counts no objective names none"
  // #(why, the row, what the refusal says)
  [
    #(
      "no Creature2 row",
      Row(..good, creature_id: 4_000_000, objective_id: None),
      "no yes-or-no activate spell",
    ),
    #(
      "Creature2 24482's activate spell asks no yes or no",
      Row(..good, creature_id: 24_482, objective_id: None),
      "no yes-or-no activate spell",
    ),
    #(
      "a landing the client has no row for",
      Row(..good, world_location2_id: 4_000_000),
      "no WorldLocation2 row",
    ),
    #(
      "an objective no quest lists",
      Row(..good, objective_id: Some(4_000_000)),
      "no Quest2 row lists",
    ),
    #(
      "objective 8366's pane lists 39962, not this creature",
      Row(..good, objective_id: Some(8366)),
      "reward pane does not list",
    ),
  ]
  |> list.each(fn(case_) {
    let #(why, row, saying) = case_
    let assert Error([refused]) = zone_exit.select(rows: [row, good], tables:)
      as { why <> ": one refusal" }
    assert refused.table == "zone_exit"
    assert refused.row == refusal.RowId(row.creature_id)
      as { why <> ": the refusal names the row" }
    assert string.contains(refused.rule, saying)
      as { why <> ": the rule says " <> saying <> "; it said " <> refused.rule }
  })
}

fn is_taken(selected: Result(zone_exit.Exits, List(refusal.Refusal))) -> Bool {
  case selected {
    Ok(_) -> True
    Error(_) -> False
  }
}
