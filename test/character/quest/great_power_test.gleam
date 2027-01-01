//// The quest With Great Power (Quest2 8357, level 50, both sides): its two goals, the place
//// stored for the first and the button of the second. Expected values come from these places.
//// - `QuestObjective` 15041 (type 22, no marker): "Engage the Defiled World Destroyer on the
////   surface of the Phagelabs". Where it counts is a guess of this server: within 100 m of
////   WorldLocation2 33909, to the side and above and below.
//// - `QuestObjective` 15042 (type 36, count 75, flags 3, pane 5455 of Creature2 42070, marker
////   33909): each cast of Spell4 66920 at the destroyer counts one; flags 3 keep it closed
////   until 15041 is done.
//// - WorldLocation2 33909 (World 1061, -563.0, -906.1, -4362.3, radius 1), 33744 (the entry
////   marker of the Gamma Sector, 99 m from it) and 34961 (the circle the text of 15041 links,
////   some 530 m from it).
//// - The world database stands the destroyer at (-570.7, -966.7, -4366.9), 60 m below 33909.
//// - `opcode.0x361`, `opcode.0x176`, `opcode.0x9d`: the progress, the button and its press.

import genesis_prime/character/quest/objective.{SendProgress, SendState}
import genesis_prime/character/quest/objective_units
import genesis_prime/character/quest/place_goal_marker
import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/quest_log
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/message/cast_objective_ability.{CastObjectiveAbility}
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{OwnEvent}
import genesis_prime/platform/store/store.{Character}
import genesis_prime/root/content/place_goal_marker as content_place_goal_marker
import genesis_prime/shared/creature/creature_combat.{Hostile}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import shared/creature/spawn_support
import support/content_support
import support/database_support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/message_support
import support/place_support
import support/quest_support
import tools/owned_test

const quest = 8357

const engage_goal = 15_041

const blast_goal = 15_042

const blast_spell = 66_920

const destroyer = 42_070

/// The unit the destroyer is shown to the connection as.
const destroyer_unit = 40

/// The Defiled World Destroyer's world and zone, those of WorldLocation2 33909.
const grimvault = 1061

const destroyer_zone = 2313

/// The stored places as the load takes them from the migrated database.
fn stored_places() {
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    content_place_goal_marker.rows(content_support.connect(database:))
    as "the stored places read"
  let assert Ok(stored) =
    place_goal_marker.select(
      rows:,
      tables: fixture_tables.shared(),
      exit_goals: set.new(),
    )
    as "the load takes every stored place"
  stored
}

/// The objectives whose one unit counts again, as the load works them out for a world
/// holding one destroyer (`objective_units.reused`).
fn reused_with_one_destroyer() -> set.Set(Int) {
  let reused =
    objective_units.reused(
      tables: fixture_tables.shared(),
      spawn_counts: dict.from_list([#(destroyer, 1)]),
      placed_counts: dict.new(),
      touches: [],
    )
  assert set.contains(reused, blast_goal)
    as "one destroyer is fewer than the 75 casts goal 15042 takes"
  reused
}

/// A place in the destroyer's zone.
fn in_grimvault(x x: Float, y y: Float, z z: Float) -> Place {
  place_support.at(
    world_id: grimvault,
    world_zone_id: destroyer_zone,
    x:,
    y:,
    z:,
  )
}

/// Where the destroyer stands.
fn at_the_destroyer() -> Place {
  in_grimvault(x: -570.7, y: -966.7, z: -4366.9)
}

/// The point of a WorldLocation2 row, `above` metres over it.
fn over(location location: Int, above above: Float) -> Place {
  let assert Ok(row) =
    world_location2.get(
      tables: fixture_tables.shared(),
      id: WorldLocation2Id(location),
    )
    as "the fixture holds the place"
  place_support.at(
    world_id: row.world_id,
    world_zone_id: row.world_zone_id,
    x: row.position0,
    y: row.position1 +. above,
    z: row.position2,
  )
}

pub fn the_engage_goal_counts_near_the_destroyer_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = stored_places()
  // #(where the player is, the place, whether goal 15041 counts)
  [
    #("the entry marker of the Gamma Sector", over(33_744, 0.0), True),
    #("beside the destroyer, 60 m below the marker", at_the_destroyer(), True),
    #("the circle the goal's text links", over(34_961, 0.0), False),
    #("101 m above the marker", over(33_909, 101.0), False),
  ]
  |> list.each(fn(row) {
    let #(what, place, counts) = row
    assert place_objective.at_marker(
        tables: fixture_tables.shared(),
        stored:,
        objective_id: engage_goal,
        place:,
      )
      == counts
      as what
  })
}

pub fn a_reach_of_0_or_less_is_refused_by_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let selected = fn(rows) {
    place_goal_marker.select(rows:, tables:, exit_goals: set.new())
  }
  let row = fn(reach) {
    place_goal_marker.Row(
      objective_id: engage_goal,
      world_location2_id: 33_909,
      reach:,
    )
  }
  list.each([0.0, -100.0], fn(reach) {
    let assert Error([refusal]) = selected([row(Some(reach))])
      as "a reach of 0 or less is refused"
    assert refusal.row == RowId(engage_goal)
    assert string.contains(refusal.rule, "reach")
  })
  let assert Ok(_) = selected([row(None)])
    as "no reach: the marker's own circle"
  let assert Ok(_) = selected([row(Some(100.0))]) as "a reach above 0"

  // A stored value below 0 reaches the check as it is.
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "update place_goal_marker set reach = -1 where objective_id = 15041",
  )
  let assert Ok(rows) =
    content_place_goal_marker.rows(content_support.connect(database:))
    as "the stored places read"
  let assert Error([refusal]) = selected(rows) as "the stored -1 is refused"
  assert refusal.row == RowId(engage_goal)
}

pub fn with_great_power_is_achieved_after_75_casts_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let reused = reused_with_one_destroyer()
  // Every cast is at the one destroyer.
  let cast = fn(log) {
    objective.advance(
      log:,
      tables:,
      event: quest_support.cast_at_unit(
        spell: blast_spell,
        creature: destroyer,
        unit_id: destroyer_unit,
      ),
      reused:,
      scripts: objective.no_rows(),
      now_ms: 0,
    )
  }
  let accepted = quest_support.logged(tables:, quest_id: quest, done: [])
  assert cast(accepted).effects == []
    as "flags 3: a cast counts nothing before goal 15041"
  let engaged =
    objective.settle(
      log: accepted,
      tables:,
      items: [],
      materials: [],
      tradeskills: [],
      zones: [],
      place: at_the_destroyer(),
      standing: fn() { [] },
      numbers: spawn_support.numbers,
      arrival_objectives: set.new(),
      scripts: objective.ScriptRows(
        ..objective.no_rows(),
        stored_places: stored_places(),
      ),
      held_objectives: set.new(),
      unix_ms: 1_745_526_400_000,
      now_ms: 0,
    )
  assert engaged.effects
    == [SendProgress(quest_id: quest, objective_index: 0, progress: 1)]
    as "goal 15041 counts beside the destroyer"
  let after_74 =
    int.range(from: 0, to: 74, with: engaged.log, run: fn(log, _) {
      cast(log).log
    })
  assert quest_support.progress_of(log: after_74, quest_id: quest) == [1, 74]
  let last = cast(after_74)
  assert last.effects
    == [
      SendProgress(quest_id: quest, objective_index: 1, progress: 75),
      SendState(quest_id: quest, state: 2),
    ]
    as "the 75th cast achieves the quest, which Drusera takes back"
  assert quest_log.open_objectives(
      log: last.log,
      quest: quest_support.quest_of(id: quest),
    )
    == []
}

/// A 0x361 of the client's reader for the quest's objective at `index`.
fn progress_frame(
  index index: Int,
  progress progress: Int,
) -> #(Int, BitArray) {
  #(
    0x0361,
    message_support.packed([#(15, quest), #(32, index), #(32, progress)]),
  )
}

/// The 0x9d press of the blast at the destroyer's unit.
fn press(client_cast_id client_cast_id: Int) -> BitArray {
  let assert Ok(body) =
    cast_objective_ability.encode(CastObjectiveAbility(
      client_cast_id:,
      spell4_id: blast_spell,
      target_unit_id: destroyer_unit,
      position_x: 0,
      position_y: 0,
      position_z: 0,
    ))
    as "the message fits"
  connection_support.world_message(
    message_id: cast_objective_ability.message_id,
    body:,
  )
}

pub fn the_button_of_goal_15042_casts_at_the_destroyer_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings =
    connection_state.Settings(
      ..connection_support.settings(),
      script_rows: objective.ScriptRows(
        ..objective.no_rows(),
        stored_places: stored_places(),
      ),
      reused_unit_objectives: reused_with_one_destroyer(),
    )
  // In the circle the goal's text links, where nothing counts it.
  let #(state, _) =
    connection_support.entered_as_with_quests_in(
      settings:,
      character: Character(
        ..connection_support.world_character(),
        level: 50,
        place: Some(over(34_961, 0.0)),
      ),
      quests: [quest_support.accepted(quest_id: quest, progress: [0, 0])],
    )
  let #(state, moved) =
    connection_support.read(
      state,
      connection_support.moves_message([
        movement_command.Position(UnitPositionCommand(
          x: float32.to_bits(value: -560.7),
          y: float32.to_bits(value: -966.7),
          z: float32.to_bits(value: -4366.9),
          blends: 0,
        )),
      ]),
    )
  let written =
    connection_support.written(taken: moved)
    |> list.map(fn(frame) { #(frame.message_id, frame.body) })
    |> list.filter(fn(pair) { list.contains([0x0361, 0x0176], pair.0) })
  assert written
    == [
      progress_frame(index: 0, progress: 1),
      #(
        0x0176,
        message_support.packed([
          #(18, blast_spell),
          #(3, 2),
          #(32, blast_goal),
          #(1, 1),
        ]),
      ),
    ]
    as "beside the destroyer goal 15041 counts, and the button of goal 15042 comes"
  let #(state, _) =
    connection_support.feed(
      state:,
      event: connection_support.creature_appears(
        unit_id: destroyer_unit,
        creature_id: destroyer,
        // Creature2DisplayGroupEntry 28087, the display of group 29368.
        display_info_id: 27_186,
        outfit_info_id: 0,
        hit_radius: 1.0,
        place: at_the_destroyer(),
        hostile_to: Hostile(exile: True, dominion: True),
      ),
    )
  // Two presses at the one destroyer, each run to its end.
  let #(state, first) =
    pressed(state:, ms: 0, client_cast_id: 7, until_ms: 20_000)
  assert first == [progress_frame(index: 1, progress: 1)]
    as "the press is not refused and counts one of the 75"
  let #(_, second) =
    pressed(state:, ms: 30_000, client_cast_id: 8, until_ms: 50_000)
  assert second == [progress_frame(index: 1, progress: 2)]
    as "the same destroyer counts again"
}

/// The press at `ms` and its cast's timers up to `until_ms`: the state after, and the
/// progress and refusal frames written.
fn pressed(
  state state: game_connection.State,
  ms ms: Int,
  client_cast_id client_cast_id: Int,
  until_ms until_ms: Int,
) -> #(game_connection.State, List(#(Int, BitArray))) {
  let #(state, started) =
    connection_support.at(
      state:,
      ms:,
      event: OwnEvent(step.Read(press(client_cast_id:))),
    )
  let #(state, steps) =
    connection_support.casts_run(
      state:,
      pending: connection_support.cast_timers(steps: [started], ms:),
      until_ms:,
      steps: [started],
    )
  let frames =
    list.flat_map(steps, fn(taken) { connection_support.written(taken:) })
    |> list.map(fn(frame) { #(frame.message_id, frame.body) })
    |> list.filter(fn(pair) { list.contains([0x07FC, 0x0361], pair.0) })
  #(state, frames)
}
