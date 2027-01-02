//// The quest With Great Power (Quest2 8357, level 50, both sides): its two goals and the place
//// stored for the first. The button of the second is pressed on a running connection in
//// `game_connection_objective_cast_test`. Expected values come from these places.
//// - `QuestObjective` 15041 (type 22, no marker): "Engage the Defiled World Destroyer on the
////   surface of the Phagelabs". It counts in the circle its text links, and, a guess of this
////   server, within 100 m of WorldLocation2 33909, to the side and above and below.
//// - `QuestObjective` 15042 (type 36, count 75, flags 3, pane 5455 of Creature2 42070, marker
////   33909): each cast of Spell4 66920 at the destroyer counts one; flags 3 keep it closed
////   until 15041 is done.
//// - WorldLocation2 33909 (World 1061, -563.0, -906.1, -4362.3, radius 1), 33744 (the entry
////   marker of the Gamma Sector, 99 m from it) and 34961 (the circle the text of 15041 links,
////   some 530 m from it).
//// - The world database stands the destroyer at (-570.7, -966.7, -4366.9), 60 m below 33909.

import genesis_prime/character/quest/objective.{SendProgress, SendState}
import genesis_prime/character/quest/objective_units
import genesis_prime/character/quest/place_goal_marker
import genesis_prime/character/quest/place_objective
import genesis_prime/character/quest/quest_log
import genesis_prime/data/content/refusal.{RowId}
import genesis_prime/data/world/start_place.{type Place}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import pog
import shared/creature/spawn_support
import support/content_support
import support/database_support
import support/fixture_tables
import support/place_support
import support/quest_plan_support
import support/quest_support
import tools/owned_test

const quest = 8357

const engage_goal = 15_041

const blast_goal = 15_042

const blast_spell = 66_920

const destroyer = 42_070

/// The unit id the casts name the destroyer by.
const destroyer_unit = 40

/// The Defiled World Destroyer's world and zone, those of WorldLocation2 33909.
const grimvault = 1061

const destroyer_zone = 2313

/// The objectives whose one unit counts again, as the load works them out for a world
/// holding one destroyer (`objective_units.reused`).
fn reused_with_one_destroyer() -> set.Set(Int) {
  let reused =
    objective_units.reused(
      tables: fixture_tables.shared(),
      spawn_counts: dict.from_list([#(destroyer, 1)]),
      placed_counts: dict.new(),
      touches: [],
      presses: dict.new(),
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

pub fn the_engage_goal_counts_near_the_destroyer_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored =
    content_support.stored_goal_places(tables: fixture_tables.shared())
  // #(where the player is, the place, whether goal 15041 counts)
  [
    #(
      "the entry marker of the Gamma Sector",
      quest_plan_support.place_of(33_744),
      True,
    ),
    #(
      "at the destroyer itself, 60 m below the marker",
      at_the_destroyer(),
      True,
    ),
    #(
      "the circle the goal's text links",
      quest_plan_support.place_of(34_961),
      True,
    ),
    #(
      "the platform a player stands on, 52 m above the destroyer",
      in_grimvault(x: -570.7, y: -914.7, z: -4366.9),
      True,
    ),
    #(
      "101 m to the side of the marker",
      in_grimvault(x: -462.0, y: -906.1, z: -4362.3),
      False,
    ),
    #(
      "101 m above the marker",
      in_grimvault(x: -563.0, y: -805.1, z: -4362.3),
      False,
    ),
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
    place_goal_marker.select(
      rows:,
      tables:,
      exit_goals: set.new(),
      elsewhere: set.new(),
    )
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

  // The table refuses such a reach before the load does.
  let database = database_support.new_database(on: database_support.shared())
  list.each([0, -1], fn(reach) {
    let assert Error(pog.ConstraintViolated(constraint:, ..)) =
      pog.query(
        "update content.place_goal_marker set reach = "
        <> int.to_string(reach)
        <> " where objective_id = 15041",
      )
      |> pog.execute(on: content_support.connect(database:))
    assert constraint == "place_goal_marker_reach_is_positive"
  })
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
        stored_places: content_support.stored_goal_places(
          tables: fixture_tables.shared(),
        ),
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
