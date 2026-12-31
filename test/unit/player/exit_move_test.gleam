//// The yes at the exit of a start zone, as the unit takes it
//// (genesis_prime/unit/player/objective `used`): the use is told to the character and the
//// move's timer started. The exits and their landings are the migrated database's rows;
//// 12354 is the landing of Northern Wilds' exit (Creature2 27196) and 20092 of Crimson Isle's
//// (Creature2 39962, quest 5594).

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
