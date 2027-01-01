//// The unit's side of a Soldier event: the press at a starter and the win. Expected values
//// come from these places.
//// - `QuestObjective.type.25`: the goal's `data` is its PathSoldierEvent id.
//// - Quest 4978's goals: 13392 (type 22), then 7084 (type 25, event 99), which flags 3 close
////   until the first is done. Its starter is Creature2 20727.
//// - Quest 4853's goals, at slots 0 to 4: 6848 (optional), 6750 (type 12, use Creature2
////   18341), 6751 (type 25, event 97), 6851 (type 12, 18342) and 6852 (type 25, event 98),
////   each with flags 7, so each waits for those before it.

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/objective as character_objective
import genesis_prime/character/quest/quest_log
import genesis_prime/data/message/soldier_event_mode.{InitialDelay}
import genesis_prime/data/message/soldier_event_result.{Success}
import genesis_prime/data/message/soldier_event_status
import genesis_prime/data/message/soldier_event_unit.{SoldierEventUnit}
import genesis_prime/data/table/id.{PathSoldierEventId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/message as map_message
import genesis_prime/shared/quest/objective_advance.{Advance}
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/out
import genesis_prime/unit/player/copies
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/set
import support/dungeon_scene_support as scene
import support/place_support
import support/quest_support
import support/soldier_event_support as support
import tools/owned_test

fn settings() -> UnitSettings {
  let settings = world_entry_support.unit_settings()
  let tables = settings.tables
  let events =
    list.map([#(97, 18_341), #(98, 18_342), #(99, 20_727)], fn(one) {
      support.event(tables:, id: one.0, starter: one.1, waves: [])
    })
  UnitSettings(..settings, tables: support.tables(base: tables, events:))
}

/// The quests of a log with the quest accepted and these goals done.
fn logged(
  tables: table_store.Tables,
  quest_id: Int,
  done: List(Int),
) -> QuestView {
  quest_log.view(log: quest_support.logged(tables:, quest_id:, done:))
}

/// A living player whose copy of the quests is this.
fn holding(quests: QuestView) -> unit_state.State {
  let unit =
    scene.unit_at(
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 5967,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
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

/// The events the unit's use of the creature starts at its map, among what it does.
fn started(
  settings: UnitSettings,
  quests: QuestView,
  creature_id: Int,
) -> List(out.Out) {
  let unit = holding(quests)
  let #(_, outs) =
    scene.used_object_over(unit:, unit_settings: settings, creature_id:)
  let tell = fn(event_id) {
    unit_tell.to_the_map(told: map_message.SoldierPressed(
      from: unit.address,
      event_id: PathSoldierEventId(event_id),
      starter: SpawnId(5),
    ))
  }
  list.filter(outs, fn(sent) {
    list.contains([tell(97), tell(98), tell(99)], sent)
  })
}

/// The tell of a press of the event by `holding`'s player.
fn pressed(event_id: Int, quests: QuestView) -> out.Out {
  unit_tell.to_the_map(told: map_message.SoldierPressed(
    from: holding(quests).address,
    event_id: PathSoldierEventId(event_id),
    starter: SpawnId(5),
  ))
}

pub fn a_press_starts_the_event_only_with_its_goal_open_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let tables = settings.tables
  let open = logged(tables, 4978, [0])
  assert started(settings, open, 20_727) == [pressed(99, open)]
  assert started(settings, logged(tables, 4978, [0, 1]), 20_727) == []
    as "the goal is done"
  assert started(settings, logged(tables, 4978, []), 20_727) == []
    as "the goal before it is not done"
  assert started(settings, quest_log.view(log: quest_log.empty()), 20_727) == []
    as "no quest"
}

pub fn a_press_that_does_the_goal_before_it_starts_the_event_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let accepted = logged(settings.tables, 4853, [])
  assert started(settings, accepted, 18_341) == [pressed(97, accepted)]
    as "the press does the goal 6750, which 6751 waits for"
  assert started(settings, accepted, 18_342) == []
    as "event 98 waits for event 97's goal"
}

pub fn a_press_never_counts_the_event_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let tables = settings.tables
  let open = logged(tables, 4978, [0])
  let #(_, outs) =
    scene.used_object_over(
      unit: holding(open),
      unit_settings: settings,
      creature_id: 20_727,
    )
  assert list.contains(outs, pressed(99, open))
  assert list.filter(outs, fn(sent) {
      case sent {
        out.ToCharacter(character_message.Event(
          event: character_message.Advanced(..),
          ..,
        )) -> True
        _ -> False
      }
    })
    == []
  // The character counts the use it is told of: not for the event goal.
  let assert Ok(quest) = quest_row.quest_of(tables:, id: 4978)
  let assert [_, goal] = quest.objectives
  assert !character_objective.counts(
    tables:,
    event: quest_support.a_use_event(creature: 20_727, spawn: 5, by_item: False),
    quest_id: 4978,
    index: 1,
    objective: goal,
    scripts: character_objective.no_rows(),
  )
}

pub fn a_win_tells_the_character_the_quest_and_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let #(_, outs) =
    viewers.map_sent(
      entered: holding(logged(settings.tables, 4978, [0])),
      unit_settings: settings,
      now: world_entry_support.now(),
      notice: map_message.SoldierEvent(map_message.SoldierEnded(
        event_id: PathSoldierEventId(99),
        result: Success,
      )),
    )
  assert list.filter_map(outs, fn(sent) {
      case sent {
        out.ToCharacter(character_message.Event(event:, ..)) -> Ok(event)
        _ -> Error(Nil)
      }
    })
    == [
      character_message.Advanced(
        advances: [Advance(quest_id: 4978, objective_index: 1, amount: 1)],
        with: None,
      ),
    ]
}

pub fn the_status_lists_each_defended_unit_with_value_0_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = settings()
  let #(_, outs) =
    viewers.map_sent(
      entered: holding(logged(settings.tables, 4978, [0])),
      unit_settings: settings,
      now: world_entry_support.now(),
      notice: map_message.SoldierEvent(
        map_message.SoldierStatus(
          event_id: PathSoldierEventId(293),
          event_unit_id: 5,
          mode: InitialDelay,
          wave_index: 0,
          boss: False,
          stage_ms: 0,
          since_start_ms: 0,
          units: [61, 62],
        ),
      ),
    )
  let assert [status] =
    list.filter_map(outs, fn(sent) {
      case sent {
        out.Write(frame)
          if frame.message_id == soldier_event_status.message_id
        ->
          soldier_event_status.decode(frame.body)
          |> result.replace_error(Nil)
        _ -> Error(Nil)
      }
    })
    as "the player is sent one status"
  assert status.units
    == [
      SoldierEventUnit(unit_id: 61, value: 0),
      SoldierEventUnit(unit_id: 62, value: 0),
    ]
  assert status.defend_health_max == 0 && status.auxiliary_health_max == 0
}
