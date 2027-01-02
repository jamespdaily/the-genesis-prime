//// The Flank Points of "Gates of Fire", quest 7664 (Dominion) and 8054 (Exile), which a
//// player secures on foot (`genesis_prime/character/quest/objective.settle_on`). Expected
//// values come from these places.
//// - QuestObjective 14042 and 14573 (client rows, `test/fixture/client_topics/flank_points`):
////   type 10, count 3, data 0, flags 3, so each waits for the goal before it (the use of the
////   tank, 14041 and 14572) and the kill after it (14043, 14574) waits for it. Their
////   QuestDirection 352 and 406 name six places each.
//// - The places: WorldLocation2 30706 (2856.445, -946.857, 171.062), radius 1.0, 30707
////   (2726.162, -962.240, 194.386), radius 16.37, 30708 (2698.025, -968.324, 29.691), radius
////   1.0, and 32641 (613.495, -919.650, -194.458), radius 1.0, all in World 1061.
//// - The Flank Point units (Creature2 38456 and 40419) have display 24404, whose hit radius
////   is 1.0, and visibility Prerequisite 14858 and 15998: type 94 (the unit's own bit is not
////   set in the goal) and type 43 (the goal is open).
//// - The reach past the hit radius, 4 m, is bezgelor's value, taken as this server's guess.

import bots/game_client
import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/objective.{
  type Advanced, Advanced, SendProgress,
}
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, PrerequisiteId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/quest/prerequisite.{Subject}
import genesis_prime/shared/quest/quest_view
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/out
import genesis_prime/unit/player/copies
import genesis_prime/unit/readiness
import genesis_prime/unit/sight/shown.{ShownObject}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{UnitSettings}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import root/unit_take_support
import shared/creature/spawn_support
import shared/quest/prerequisite_support
import support/facts_support
import support/fixture_tables
import support/place_support
import support/quest_support
import tools/owned_test

/// World 1061 and its zone 2119.
const grimvault = #(1061, 2119)

const dominion_point = 38_456

const exile_point = 40_419

const at_30706 = #(2856.445, -946.857, 171.062)

const at_30707 = #(2726.162, -962.24, 194.386)

const at_30708 = #(2698.025, -968.324, 29.691)

const at_32641 = #(613.495, -919.65, -194.458)

/// The place at the position in a world and zone.
fn spot(
  world world: #(Int, Int),
  at position: #(Float, Float, Float),
) -> Place {
  place_support.at(
    world_id: world.0,
    world_zone_id: world.1,
    x: position.0,
    y: position.1,
    z: position.2,
  )
}

/// A unit of the creature standing at the place, with the checklist index and a hit radius
/// of 1.0.
fn unit(
  creature creature: Int,
  index checklist_index: Int,
  at place: Place,
) -> shown.Shown {
  ShownObject(
    spawn_id: SpawnId(checklist_index + 1),
    creature_id: Creature2Id(creature),
    faction_id: 219,
    checklist_index:,
    place:,
    hit_radius: 1.0,
    hostile_to: Hostile(exile: False, dominion: False),
  )
}

/// A Flank Point standing at the position in Grimvault.
fn point(
  creature creature: Int,
  index checklist_index: Int,
  at position: #(Float, Float, Float),
) -> shown.Shown {
  unit(creature:, index: checklist_index, at: spot(grimvault, position))
}

/// Three Dominion points at 30706, 30707 and 30708, with the indexes 0, 1 and 2.
fn three_points() -> List(shown.Shown) {
  [
    point(creature: dominion_point, index: 0, at: at_30706),
    point(creature: dominion_point, index: 1, at: at_30707),
    point(creature: dominion_point, index: 2, at: at_30708),
  ]
}

/// The log settled for a player standing at the place, among the units.
fn settled(
  log log: QuestLog,
  tables tables: table_store.Tables,
  at place: Place,
  units units: List(shown.Shown),
) -> Advanced {
  let picture =
    dict.from_list(list.index_map(units, fn(unit, number) { #(number, unit) }))
  settled_on_facts(
    log:,
    tables:,
    facts: unit_facts.Facts(..facts_support.at(picture:, now_ms: 0), place:),
  )
}

/// The log settled for the facts of the player's unit.
fn settled_on_facts(
  log log: QuestLog,
  tables tables: table_store.Tables,
  facts facts: unit_facts.Facts,
) -> Advanced {
  objective.settle_on(
    log:,
    tables:,
    items: [],
    materials: [],
    tradeskills: [],
    zones: [],
    facts:,
    numbers: spawn_support.numbers,
    arrival_objectives: set.new(),
    scripts: objective.no_rows(),
    held_objectives: set.new(),
    unix_ms: 0,
    now_ms: 0,
  )
}

/// The quest accepted, with the done mask and the progress of its three objectives.
fn log(
  tables tables: table_store.Tables,
  quest quest_id: Int,
  done done_mask: Int,
  progress progress: List(Int),
) -> QuestLog {
  quest_support.log_of_on(
    rows: [
      quest_support.active(
        quest_id:,
        state: 1,
        placeholder: 0,
        tracked: False,
        done_mask:,
        progress:,
      ),
    ],
    tables:,
  )
}

/// The quest with its first goal, the use of the tank, done.
fn tank_used(tables tables: table_store.Tables, quest quest: Int) -> QuestLog {
  log(tables:, quest:, done: 0b001, progress: [1, 0, 0])
}

pub fn a_flank_point_reached_on_foot_sets_its_own_bit_test() -> Nil {
  // deadline: the fixture tables
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let cases = [
    #(7664, dominion_point, 3, at_30706),
    #(8054, exile_point, 2, at_32641),
  ]
  list.each(cases, fn(row) {
    let #(quest, creature, index, place) = row
    let reached =
      settled(
        log: tank_used(tables:, quest:),
        tables:,
        at: spot(grimvault, place),
        units: [
          point(creature:, index:, at: place),
        ],
      )
    assert reached.effects
      == [
        SendProgress(
          quest_id: quest,
          objective_index: 1,
          progress: int.bitwise_shift_left(1, index),
        ),
      ]
      as { "quest " <> int.to_string(quest) <> ": the point's own bit is set" }
  })
}

/// The facts the unit of a player holding the log tells the character when the player walks
/// from 3 m beside the point to it (the unit's `Moved` event).
fn walked_to(
  point point: shown.Shown,
  at position: #(Float, Float, Float),
  log log: QuestLog,
  tables tables: table_store.Tables,
) -> unit_facts.Facts {
  let #(x, y, z) = position
  let entered = unit_take_support.entered()
  let unit =
    unit_state.State(
      ..entered,
      readiness: readiness.ClientReady,
      movement: movement.entered(place: spot(grimvault, #(x +. 3.0, y, z))),
      shown: dict.from_list([#(9, point)]),
      copies: copies.Copies(
        ..entered.copies,
        quests: copy.Quests(view: quest_log.view(log:), held_buttons: set.new()),
      ),
    )
  let #(_, outs, _) =
    movement_step.take(
      entered: unit,
      unit_settings: UnitSettings(
        ..unit_take_support.the_unit_settings(),
        tables:,
      ),
      now: world_entry_support.now(),
      movement: intent_unit.PlayerMoved(
        moves: PlayerMovement(client_clock: 2000, commands: [
          game_client.position_command(x:, y:, z:),
        ]),
      ),
    )
  let assert [facts] =
    list.filter_map(outs, fn(effect) {
      case effect {
        out.ToCharacter(character_message.Event(
          facts:,
          event: character_message.Moved,
          ..,
        )) -> Ok(facts)
        _ -> Error(Nil)
      }
    })
    as "the move is told to the character once"
  facts
}

pub fn a_walk_to_a_flank_point_carries_its_unit_and_counts_test() -> Nil {
  // deadline: the fixture tables
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let cases = [
    #(7664, dominion_point, 3, at_30706),
    #(8054, exile_point, 2, at_32641),
  ]
  list.each(cases, fn(row) {
    let #(quest, creature, index, position) = row
    let log = tank_used(tables:, quest:)
    let facts =
      walked_to(
        point: point(creature:, index:, at: position),
        at: position,
        log:,
        tables:,
      )
    assert settled_on_facts(log:, tables:, facts:).effects
      == [
        SendProgress(
          quest_id: quest,
          objective_index: 1,
          progress: int.bitwise_shift_left(1, index),
        ),
      ]
      as {
        "quest "
        <> int.to_string(quest)
        <> ": the move's facts hold the point, and it counts"
      }
  })
}

pub fn three_flank_points_finish_the_goal_and_open_the_kill_test() -> Nil {
  // deadline: the fixture tables
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let visit = fn(log, place) {
    settled(log:, tables:, at: spot(grimvault, place), units: three_points())
  }
  let open = fn(log) {
    quest_log.open_objectives(
      log:,
      quest: quest_view.quest_of(tables:, quest_id: 7664),
    )
    |> list.map(fn(found) { found.0 })
  }
  let first = visit(tank_used(tables:, quest: 7664), at_30706)
  let second = visit(first.log, at_30707)
  assert open(second.log) == [1] as "two points leave the goal open"
  let third = visit(second.log, at_30708)
  assert third.effects
    == [SendProgress(quest_id: 7664, objective_index: 1, progress: 0b111)]
    as "the third point completes the mask"
  assert open(third.log) == [2]
    as "the goal is done and the kill of the Monolith Mauler is open"
}

pub fn a_flank_point_reached_twice_counts_once_test() -> Nil {
  // deadline: the fixture tables
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let first =
    settled(
      log: tank_used(tables:, quest: 7664),
      tables:,
      at: spot(grimvault, at_30706),
      units: three_points(),
    )
  assert first.effects
    == [SendProgress(quest_id: 7664, objective_index: 1, progress: 0b1)]
    as "the first visit counts 1"
  assert settled(
      log: first.log,
      tables:,
      at: spot(grimvault, at_30706),
      units: three_points(),
    )
    == Advanced(log: first.log, effects: [])
    as "the second visit adds nothing"
}

pub fn a_flank_point_counts_nothing_before_the_tank_is_used_test() -> Nil {
  // deadline: the fixture tables
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let untouched = log(tables:, quest: 7664, done: 0, progress: [0, 0, 0])
  assert settled(
      log: untouched,
      tables:,
      at: spot(grimvault, at_30706),
      units: three_points(),
    )
    == Advanced(log: untouched, effects: [])
    as "flags 3: goal 2 opens only once the tank is used"
}

pub fn a_flank_point_counts_up_to_4_metres_past_its_hit_radius_test() -> Nil {
  // deadline: the fixture tables
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let cases = [
    // 30706, radius 1.0: 4 m past the hit radius of 1.0 is 5 m.
    #(at_30706, 0, 4.9, True),
    #(at_30706, 0, 5.1, False),
    // 30707, radius 16.37: the place's own radius is the larger one.
    #(at_30707, 1, 16.3, True),
    #(at_30707, 1, 16.5, False),
  ]
  list.each(cases, fn(row) {
    let #(#(x, y, z), index, away, counts) = row
    let log = tank_used(tables:, quest: 7664)
    let found =
      settled(
        log:,
        tables:,
        at: spot(grimvault, #(x +. away, y, z)),
        units: three_points(),
      )
    let expected = case counts {
      True -> [
        SendProgress(
          quest_id: 7664,
          objective_index: 1,
          progress: int.bitwise_shift_left(1, index),
        ),
      ]
      False -> []
    }
    assert found.effects == expected
      as {
        "point "
        <> int.to_string(index)
        <> ", counts "
        <> case counts {
          True -> "inside"
          False -> "nothing outside"
        }
        <> " its reach"
      }
  })
  // A type 14 goal keeps the client's circle: 21294's place 51699 has a radius of 1.0.
  let manifestations =
    quest_support.log_of_on(
      rows: [
        quest_support.accepted(quest_id: 10_520, progress: [0, 0, 0, 0, 0]),
      ],
      tables:,
    )
  let core = #(3460, 5968)
  let #(x, y, z) = #(482.6148, -416.2688, 296.1966)
  let found =
    settled(
      log: manifestations,
      tables:,
      at: spot(core, #(x +. 1.1, y, z)),
      units: [
        unit(creature: 73_500, index: 1, at: spot(core, #(x, y, z))),
      ],
    )
  assert found.effects == [] as "a type 14 goal counts only inside its circle"
}

pub fn a_server_checklist_without_a_pane_is_not_counted_by_place_test() -> Nil {
  // deadline: the fixture tables
  use <- owned_test.run(60_000)
  // 14042 as a type 13, and as the type 10 it is with no reward pane: both are
  // checklists only the server sets.
  let edits = [#(14_042, "type", 13), #(14_042, "targetGroupIdRewardPane", 0)]
  list.each(edits, fn(edit) {
    use tables <- quest_support.with_objectives(edits: [edit])
    let log = tank_used(tables:, quest: 7664)
    assert settled(
        log:,
        tables:,
        at: spot(grimvault, at_30706),
        units: three_points(),
      )
      == Advanced(log:, effects: [])
      as { edit.1 <> " " <> int.to_string(edit.2) <> ": no place counts it" }
  })
}

pub fn the_flank_points_show_only_while_their_goal_is_open_test() -> Nil {
  // deadline: the fixture tables
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let sides = [
    #(7664, dominion_point, 14_858),
    #(8054, exile_point, 15_998),
  ]
  list.each(sides, fn(side) {
    let #(quest, creature, prerequisite_id) = side
    let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature))
      as "the fixture holds the Flank Point"
    assert row.prerequisite_id_visibility == prerequisite_id
      as "the six units of a side share one visibility prerequisite"
    let assert Ok(loaded) =
      prerequisite.load(
        id: PrerequisiteId(prerequisite_id),
        lookups: prerequisite.lookups_of(tables:),
      )
      as "the fixture holds the prerequisite and its quest"
    let six_places = [0, 1, 2, 3, 4, 5]
    let at = fn(places) {
      list.map(places, visibility.ListPlace(PrerequisiteId(prerequisite_id), _))
    }
    let gate = visibility.Gate(prerequisite: loaded, keys: at(six_places))
    let hidden = fn(done_mask, progress) {
      let view =
        quest_log.view(log: log(tables:, quest:, done: done_mask, progress:))
      visibility.hidden(
        [gate],
        Subject(
          ..prerequisite_support.holding(held: [], second_unit: None),
          quests: Some(view),
        ),
      )
    }
    let all_hidden = set.from_list(at(six_places))
    assert hidden(0, [0, 0, 0]) == all_hidden
      as "hidden before the tank is used"
    assert hidden(0b001, [1, 0b100, 0]) == set.from_list(at([2]))
      as "the point at the counted place is hidden, the other five are shown"
    assert hidden(0b011, [1, 0b111, 0]) == all_hidden
      as "all hidden after three"
  })
}
