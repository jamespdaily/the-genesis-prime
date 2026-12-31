//// The yes at the exit of a start zone or at a capital ship, as the unit takes it
//// (genesis_prime/unit/player/objective `used`): the use is told to the character and the
//// move's timer started. The exits and their landings are the migrated database's rows;
//// 12354 is the landing of Northern Wilds' exit (Creature2 27196), 20092 of Crimson Isle's
//// (Creature2 39962, quest 5594), 21660 of the ship of Illium to Wilderrun (Creature2 47505,
//// quest 8852) and 36729 of the ship of Malgrave to Illium (Creature2 51204), the place of
//// the client's "Transportation - To Illium" (Spell4 44079).

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/platform/step/step
import genesis_prime/shared/player/departures
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/player/copies
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/dungeon_scene_support as scene
import support/quest_plan_support
import support/quest_support
import support/zone_exit_support
import tools/owned_test

const northern_wilds = 27_196

const crimson_isle = 39_962

const illium_to_wilderrun = 47_505

const malgrave_to_illium = 51_204

fn settings() -> UnitSettings {
  let settings = world_entry_support.unit_settings()
  UnitSettings(
    ..settings,
    tables: zone_exit_support.migrated(tables: settings.tables),
  )
}

/// A living player in the Northern Wilds whose copy of the quests is this.
fn holding(quests quests: QuestView) -> unit_state.State {
  let unit =
    scene.unit_at(
      place: quest_plan_support.place_of(location_id: 12_354),
      dead: False,
    )
  unit_state.State(
    ..unit,
    copies: copies.Copies(
      ..unit.copies,
      quests: copy.Quests(view: quests, held_buttons: set.new()),
    ),
  )
}

fn move_started(outs: List(unit_out.Out)) -> Bool {
  list.contains(outs, unit_out.StartTimer(timer: departures.timer, after_ms: 0))
}

fn uses_told(outs: List(unit_out.Out)) -> Int {
  list.count(outs, fn(out) {
    case out {
      unit_out.ToCharacter(character_message.Event(
        event: character_message.Counted(objective_event.Used(..)),
        ..,
      )) -> True
      _ -> False
    }
  })
}

pub fn yes_at_an_exit_starts_the_move_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let tables = settings.tables
  let landing = quest_plan_support.place_of(location_id: 12_354)
  let accepted =
    quest_log.view(log: quest_support.logged(tables:, quest_id: 3963, done: []))

  let #(leaving, outs) =
    scene.used_object_over(
      unit: holding(quests: accepted),
      unit_settings: settings,
      creature_id: northern_wilds,
    )
  assert leaving.departing == Some(landing)
    as "the player leaves for the exit's landing"
  assert move_started(outs) as "the move's timer is started"
  assert uses_told(outs) == 1 as "the use is told, to be counted"

  let elsewhere = quest_plan_support.place_of(location_id: 24_957)
  let already =
    unit_state.State(..holding(quests: accepted), departing: Some(elsewhere))
  let #(kept, again) =
    scene.used_object_over(
      unit: already,
      unit_settings: settings,
      creature_id: northern_wilds,
    )
  assert kept.departing == Some(elsewhere)
    as "a player already leaving keeps the landing it has"
  assert !move_started(again) as "and gets no second move"
  assert uses_told(again) == 1

  // Quest 5594 with 8249 done and 8365 not: the exit's objective is closed.
  let early =
    quest_log.view(
      log: quest_support.logged(tables:, quest_id: 5594, done: [0]),
    )
  let #(stayed, waiting) =
    scene.used_object_over(
      unit: holding(quests: early),
      unit_settings: settings,
      creature_id: crimson_isle,
    )
  assert stayed.departing == None as "the exit waits for the earlier step"
  assert !move_started(waiting)
  assert uses_told(waiting) == 1
  assert list.count(waiting, fn(out) {
      case out {
        unit_out.Log(level: step.LogInfo, ..) -> True
        _ -> False
      }
    })
    == 1
    as "one line says why nobody moved"
}

pub fn yes_at_a_ship_starts_the_move_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let tables = settings.tables
  let landing = quest_plan_support.place_of(location_id: 21_660)
  let accepted =
    quest_log.view(log: quest_support.logged(tables:, quest_id: 8852, done: []))

  [quest_support.view_of(rows: []), accepted]
  |> list.each(fn(quests) {
    let #(leaving, outs) =
      scene.used_object_over(
        unit: holding(quests:),
        unit_settings: settings,
        creature_id: illium_to_wilderrun,
      )
    assert leaving.departing == Some(landing)
      as "the player leaves for the ship's landing, with or without the quest"
    assert move_started(outs) as "the move's timer is started"
    assert uses_told(outs) == 1 as "the use is told, to be counted"
  })

  let elsewhere = quest_plan_support.place_of(location_id: 24_957)
  let already =
    unit_state.State(..holding(quests: accepted), departing: Some(elsewhere))
  let #(kept, again) =
    scene.used_object_over(
      unit: already,
      unit_settings: settings,
      creature_id: illium_to_wilderrun,
    )
  assert kept.departing == Some(elsewhere)
    as "a player already leaving keeps the landing it has"
  assert !move_started(again) as "and gets no second move"
}

pub fn a_ship_with_no_quest_moves_the_player_too_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let #(leaving, outs) =
    scene.used_object_over(
      unit: holding(quests: quest_support.view_of(rows: [])),
      unit_settings: settings,
      creature_id: malgrave_to_illium,
    )
  assert leaving.departing
    == Some(quest_plan_support.place_of(location_id: 36_729))
    as "the way back from Malgrave lands in Illium"
  assert move_started(outs) as "the move's timer is started"
}
