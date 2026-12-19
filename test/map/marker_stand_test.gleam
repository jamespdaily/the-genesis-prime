//// The creatures that talk, use and choice objectives (QuestObjective types 3, 12 and 23)
//// stand at the circles of their markers in every world (`genesis_prime/map/objective_spawn`).
//// Expected values come from the fixture's rows, read with `gleam run -m tools/table_rows --
//// <Table> <id>`:
//// - QuestObjective 7721 is type 3 of Creature2 21646 (CreationTypeEnum 0) at WorldLocation2
////   16042: world 51, radius 2.437. 8788 is type 12 of Creature2 26134 (CreationTypeEnum 10)
////   at 19961: world 1387, radius 2.0; 8789 is type 12 of 26173 at 19611, also in world 1387.
////   17932 and 17989 are type 12 of Creature2 58487 (CreationTypeEnum 20) at 44947: world 1333.
////   6637 is type 3 of Creature2 22274, which the client has no row of, at 12971 in world 51.
//// - QuestObjective 16479 is type 23 of TargetGroup 8374 (type 1: Creature2 52900 to 52905,
////   all with rows) at 42126, world 1061, radius 1; WorldLocation2 32779 is also in world 1061.
//// - QuestObjective 4467 and 4470 are type 12 of Creature2 11070 at 12155 to 12158 in world
////   426, radii 72.18, 82.23, 78.62 and 60.16, whose centres lie 91.6 to 189 apart.
//// - The training world's terminals: QuestObjective 21349 and 21350, type 23, are tied to
////   Creature2 74773 and 74772 by `departures.choice_terminal`.
//// - The rule is the server's marked guess: the client's reader of a talk, use or choice
////   objective takes the circle as a marker only, and holds no rule for where its unit stands.
////   A lone unit stands at the circle's centre, units that share a circle on the ring of half
////   its radius (radius 0: the centre); a type 23 group's creatures are spread one to a circle.

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, WorldLocation2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/map/objective_spawn.{type Placed}
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import shared/creature/spawn_support
import support/character_tables
import support/client_tables
import support/collect_placement_support as collect
import support/fixture_tables
import support/planted_table.{type Cell, Float, Integer}
import support/whole_data
import tools/owned_test
import unitest

const training_world = 3460

const first_placed_id = 1_000_000_000

/// The talk creature at 16042 in world 51, the Simple use creature at 19961 in world 1387, the
/// Simple use creature that shares a circle with it in the ring test, the collidable use creature
/// at 44947 in world 1333, the terminals of the training world.
const talker = 21_646

const simple = 26_134

const neighbour = 26_173

const collidable = 58_487

const levian_bay_terminal = 74_773

const crimson_isle_terminal = 74_772

fn number_of(row row: Row) -> Int {
  let SpawnId(number) = row.id
  number
}

fn close(left: Float, right: Float) -> Bool {
  float.absolute_value(left -. right) <. 0.001
}

/// The placement with one stored row of a creature no objective names in each of the worlds.
fn placed_in(tables tables: store.Tables, worlds worlds: List(Int)) -> Placed {
  collect.placed_in(tables:, worlds:)
}

/// The placement over the tables the cells of some rows change.
fn placed_with(
  edits edits: List(#(String, Int, List(#(String, Cell)))),
  worlds worlds: List(Int),
) -> Placed {
  use changed <- fixture_tables.changes(edits:)
  placed_in(tables: character_tables.content_over(tables: changed), worlds:)
}

/// The rows placed as stands of the creature.
fn stood(placed placed: Placed, creature creature: Int) -> List(Row) {
  list.filter(placed.stand_rows, fn(row: Row) { row.creature_id == creature })
}

fn circle_of(
  tables tables: store.Tables,
  circle_id circle_id: Int,
) -> world_location2.WorldLocation2 {
  let assert Ok(circle) =
    world_location2.get(tables:, id: WorldLocation2Id(circle_id))
    as "the fixture holds the circle"
  circle
}

/// Whether the row is in the circle's world and within the circle's radius of its centre, in
/// (x, z).
fn inside(row row: Row, circle circle: world_location2.WorldLocation2) -> Bool {
  let dx = row.x -. circle.position0
  let dz = row.z -. circle.position2
  row.world_id == circle.world_id
  && dx *. dx +. dz *. dz <=. circle.radius *. circle.radius +. 0.000001
}

/// How far the row is from the circle's centre, in (x, z).
fn from_centre(
  row row: Row,
  circle circle: world_location2.WorldLocation2,
) -> Float {
  let dx = row.x -. circle.position0
  let dz = row.z -. circle.position2
  let assert Ok(distance) = float.square_root(dx *. dx +. dz *. dz)
  distance
}

/// The rows of the creature that stand inside the circle.
fn stood_in(
  placed placed: Placed,
  creature creature: Int,
  circle circle: world_location2.WorldLocation2,
) -> List(Row) {
  list.filter(stood(placed:, creature:), fn(row) { inside(row:, circle:) })
}

fn skipped_with(
  placed placed: Placed,
  objective_id objective_id: Int,
  why why: objective_spawn.Why,
) -> Bool {
  list.contains(
    placed.stand_skipped,
    objective_spawn.Skipped(objective_id, why),
  )
}

pub fn a_talk_objective_creature_stands_at_its_circle_in_the_circles_world_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let circle = circle_of(tables:, circle_id: 16_042)
  let placed = placed_in(tables:, worlds: [training_world])
  let assert [row] = stood_in(placed:, creature: talker, circle:)
    as "the type 3 objective 7721's creature stands once in its circle in world 51"
  assert row.world_id == 51 as "in the circle's world"
  assert row.entity_type == 0 as "CreationTypeEnum 0 stands as a NonPlayer"
  assert close(row.x, circle.position0) && close(row.z, circle.position2)
    as "a lone unit at the circle's centre"
  assert row.area_id == circle.world_zone_id as "in the circle's zone"
  assert list.length(stood(placed:, creature: talker)) == 1
    as "and nowhere else"
}

pub fn a_use_objective_stands_a_simple_creature_at_its_circle_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let circle = circle_of(tables:, circle_id: 19_961)
  let placed = placed_in(tables:, worlds: [training_world])
  let assert [row] = stood_in(placed:, creature: simple, circle:)
    as "the type 12 objective 8788's creature stands once in its circle in world 1387"
  assert row.world_id == 1387
  assert row.entity_type == 10
    as "CreationTypeEnum 10 (Simple) stands as unit type 10"
}

pub fn a_use_objective_keeps_the_stand_type_of_a_collidable_or_bind_point_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let placed = placed_in(tables:, worlds: [training_world])
  let circle = circle_of(tables:, circle_id: 44_947)
  let assert [row] = stood_in(placed:, creature: collidable, circle:)
    as "objectives 17932 and 17989 name one creature at one circle: it stands once"
  assert row.world_id == 1333
  assert row.entity_type == 32 as "CreationTypeEnum 20 stands as unit type 32"
  let bind =
    placed_with(
      edits: [#("Creature2", simple, [#("CreationTypeEnum", Integer(18))])],
      worlds: [training_world],
    )
  let circle = circle_of(tables:, circle_id: 19_961)
  let assert [row] = stood_in(placed: bind, creature: simple, circle:)
    as "a BindPoint creature stands too"
  assert row.entity_type == 19
    as "CreationTypeEnum 18 stands as unit type 19, a Transmat Terminal"
}

pub fn a_choice_group_outside_the_training_world_spreads_one_creature_per_circle_test() -> Nil {
  use <- owned_test.run(60_000)
  // 16479 is given a second circle (32779, world 1061), and the group 8374 three creatures
  // (52900 to 52902): 3 creatures over 2 circles. The creatures are spread by circle in the
  // group's order, circle j taking creature j: 52900 at 42126, 52901 at 32779, and 52902,
  // for which no circle is left, stands nowhere.
  let placed =
    placed_with(
      edits: [
        #("QuestObjective", 16_479, [
          #("worldLocationsIdIndicator01", Integer(32_779)),
        ]),
        #("TargetGroup", 8374, [
          #("data3", Integer(0)),
          #("data4", Integer(0)),
          #("data5", Integer(0)),
        ]),
      ],
      worlds: [training_world],
    )
  let tables = character_tables.content_tables()
  let first = circle_of(tables:, circle_id: 42_126)
  let second = circle_of(tables:, circle_id: 32_779)
  let group = [52_900, 52_901, 52_902]
  let at = fn(creature, circle) { stood_in(placed:, creature:, circle:) }
  assert list.length(at(52_900, first)) == 1
    as "the first creature at the first circle"
  assert list.length(at(52_901, second)) == 1
    as "the second creature at the second circle"
  assert list.all(group, fn(creature) {
    list.length(stood(placed:, creature:)) <= 1
  })
    as "no creature of the group is doubled"
  assert list.length(
      list.flat_map(group, fn(creature) { stood(placed:, creature:) }),
    )
    == 2
    as "two circles stand two creatures, one each"
  assert placed.stand_rows
    |> list.filter(fn(row: Row) {
      inside(row:, circle: first) && list.contains(group, row.creature_id)
    })
    |> list.length
    == 1
    as "one creature of the group at the first circle"
}

pub fn a_circle_with_a_radius_and_several_needed_units_gives_the_ring_at_half_the_radius_test() -> Nil {
  use <- owned_test.run(60_000)
  // 8789 is given 8788's circle 19961 (radius 2.0, world 1387): two units, 26134 and 26173.
  let share = #("QuestObjective", 8789, [
    #("worldLocationsIdIndicator00", Integer(19_961)),
  ])
  let tables = character_tables.content_tables()
  let circle = circle_of(tables:, circle_id: 19_961)
  let ring = placed_with(edits: [share], worlds: [training_world])
  let units =
    list.append(
      stood_in(placed: ring, creature: simple, circle:),
      stood_in(placed: ring, creature: neighbour, circle:),
    )
  assert list.length(units) == 2 as "both creatures stand in the circle"
  assert list.all(units, fn(row) {
    close(from_centre(row:, circle:), circle.radius /. 2.0)
  })
    as "on the ring of half the radius"
  let assert [one, other] = units
  assert !close(one.x, other.x) || !close(one.z, other.z) as "at two places"
  // The same circle with radius 0 holds both at its centre.
  let flat =
    placed_with(
      edits: [
        share,
        #("WorldLocation2", 19_961, [#("radius", Float(0.0))]),
      ],
      worlds: [training_world],
    )
  let units =
    list.append(
      stood(placed: flat, creature: simple),
      stood(placed: flat, creature: neighbour),
    )
    |> list.filter(fn(row) { row.world_id == 1387 })
  assert list.length(units) == 2 as "both creatures still stand"
  assert list.all(units, fn(row) { from_centre(row:, circle:) <. 0.001 })
    as "at the centre of a circle of radius 0"
}

pub fn two_circles_of_one_objective_in_two_worlds_stand_in_two_worlds_test() -> Nil {
  use <- owned_test.run(60_000)
  // 7721 is given a second circle, 38571 in world 1387.
  let placed =
    placed_with(
      edits: [
        #("QuestObjective", 7721, [
          #("worldLocationsIdIndicator01", Integer(38_571)),
        ]),
      ],
      worlds: [training_world],
    )
  let tables = character_tables.content_tables()
  let in_51 = circle_of(tables:, circle_id: 16_042)
  let in_1387 = circle_of(tables:, circle_id: 38_571)
  assert list.length(stood_in(placed:, creature: talker, circle: in_51)) == 1
    as "one in world 51"
  assert list.length(stood_in(placed:, creature: talker, circle: in_1387)) == 1
    as "one in world 1387"
  assert list.length(stood(placed:, creature: talker)) == 2 as "and no other"
}

/// The tables with the beyond-training circles of every talk, use and choice objective taken
/// away: the circles that remain are the training world's, which stood before.
fn beyond_circle_edits(
  tables tables: store.Tables,
) -> List(#(String, Int, List(#(String, Cell)))) {
  let beyond = fn(marker_id) {
    case world_location2.get(tables:, id: WorldLocation2Id(marker_id)) {
      Ok(circle) -> circle.world_id != training_world
      Error(Nil) -> False
    }
  }
  quest_objective.all(tables)
  |> list.filter(fn(objective) {
    list.contains([3, 12, 23], objective.type_)
    && list.any(quest_row.marker_ids(objective:), beyond)
  })
  |> list.map(fn(objective) {
    let keep = fn(marker_id) {
      case beyond(marker_id) {
        True -> Integer(0)
        False -> Integer(marker_id)
      }
    }
    #("QuestObjective", objective.id, [
      #(
        "worldLocationsIdIndicator00",
        keep(objective.world_locations_id_indicator00),
      ),
      #(
        "worldLocationsIdIndicator01",
        keep(objective.world_locations_id_indicator01),
      ),
      #(
        "worldLocationsIdIndicator02",
        keep(objective.world_locations_id_indicator02),
      ),
      #(
        "worldLocationsIdIndicator03",
        keep(objective.world_locations_id_indicator03),
      ),
    ])
  })
}

/// The placement over the tables without any beyond-training circle of a talk, use or choice
/// objective, and the one with them, each with the filler stored in the training world.
fn without_and_with_beyond_circles() -> #(Placed, Placed) {
  let tables = character_tables.content_tables()
  let edits = beyond_circle_edits(tables:)
  assert edits != []
    as "the fixture has objectives with a circle beyond the training world"
  let before = placed_with(edits:, worlds: [training_world])
  #(before, placed_in(tables:, worlds: [training_world]))
}

pub fn the_training_world_terminals_stand_where_they_stood_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(before, after) = without_and_with_beyond_circles()
  assert list.length(after.stand_rows) > list.length(before.stand_rows)
    as "the circles beyond the training world add stands"
  // The terminals' own rows: Levian Bay (marker 52748) and Crimson Isle (52747).
  let at = fn(row: Row, x, y, z) {
    close(row.x, x) && close(row.y, y) && close(row.z, z)
  }
  let assert [levian] = stood(placed: after, creature: levian_bay_terminal)
    as "the Levian Bay terminal stands once"
  assert at(levian, -3570.5374, -436.93027, -4316.3125)
  let assert [crimson] = stood(placed: after, creature: crimson_isle_terminal)
    as "the Crimson Isle terminal stands once"
  assert at(crimson, -3567.1978, -436.93021, -4312.8251)
  assert levian.entity_type == 32 && crimson.entity_type == 32
  let training = fn(placed: Placed) {
    list.filter(placed.stand_rows, fn(row: Row) {
      row.world_id == training_world
    })
    |> list.map(fn(row: Row) {
      #(number_of(row:), row.creature_id, row.x, row.z)
    })
  }
  assert training(after) == training(before)
    as "every stand of the training world is where it was, with the beyond circles added"
}

pub fn a_creature_with_a_stored_row_in_the_circles_world_is_not_placed_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let circle = circle_of(tables:, circle_id: 19_961)
  let kept =
    collect.placed_over(tables:, stored: [
      collect.stored(
        tables:,
        id: 1,
        creature_id: collect.filler,
        world_id: training_world,
      ),
      collect.stored(tables:, id: 2, creature_id: simple, world_id: 1387),
    ])
  assert stood(placed: kept, creature: simple) == []
    as "a stored row of the creature in world 1387 serves the circle there"
  let elsewhere =
    collect.placed_over(tables:, stored: [
      collect.stored(
        tables:,
        id: 1,
        creature_id: collect.filler,
        world_id: training_world,
      ),
      collect.stored(tables:, id: 2, creature_id: simple, world_id: 51),
    ])
  assert list.length(stood_in(placed: elsewhere, creature: simple, circle:))
    == 1
    as "a stored row in another world serves nothing here"
}

pub fn a_circle_in_a_world_with_no_stored_spawn_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  let circle = circle_of(tables:, circle_id: 19_961)
  let placed = placed_in(tables:, worlds: [training_world])
  assert list.length(stood_in(placed:, creature: simple, circle:)) == 1
    as "world 1387 holds no stored spawn and the creature stands there"
  assert !list.any(placed.stand_skipped, fn(skip) {
    skip.objective_id == 8788
    && case skip.why {
      objective_spawn.NoSpawnsInWorld(..) -> True
      _ -> False
    }
  })
    as "and the objective is not reported as a world with no stored spawn"
}

pub fn every_existing_kind_of_placed_id_stays_where_it_was_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(before, after) = without_and_with_beyond_circles()
  let keyed = fn(rows: List(Row)) {
    list.map(rows, fn(row: Row) {
      #(number_of(row:), row.creature_id, row.world_id)
    })
  }
  assert keyed(after.rows) == keyed(before.rows) as "kill rows"
  assert keyed(after.click_rows) == keyed(before.click_rows) as "click rows"
  let after_stands = set.from_list(keyed(after.stand_rows))
  let before_stands = keyed(before.stand_rows)
  assert list.all(before_stands, fn(key) { set.contains(after_stands, key) })
    as "every training and receiver stand keeps its id"
  let new =
    list.filter(keyed(after.stand_rows), fn(key) {
      !list.contains(before_stands, key)
    })
  assert new != [] as "the circles beyond the training world add stands"
  let highest =
    list.flatten([
      keyed(before.rows),
      keyed(before.click_rows),
      before_stands,
    ])
    |> list.fold(first_placed_id, fn(highest, key) { int.max(highest, key.0) })
  assert list.all(new, fn(key) { key.0 > highest })
    as "each new stand's id is above every id of an earlier kind"
  assert list.length(
      list.unique(list.map(keyed(after.stand_rows), fn(key) { key.0 })),
    )
    == list.length(after.stand_rows)
    as "each id once"
}

pub fn no_two_placed_rows_of_one_creature_lie_within_one_radius_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.content_tables()
  // 4467 and 4470 are type 12 of Creature2 11070 at 12155 to 12158 in world 426.
  let creature = 11_070
  let held = placed_in(tables:, worlds: [training_world])
  assert list.length(stood(placed: held, creature:)) == 4
    as "four circles whose radii reach no other's centre stand four times"
  // 12156's radius is widened to 100, which reaches 12157's centre (89.4 away).
  let widened =
    placed_with(
      edits: [#("WorldLocation2", 12_156, [#("radius", Float(100.0))])],
      worlds: [training_world],
    )
  let rows = stood(placed: widened, creature:)
  assert list.length(rows) == 3
    as "the circle that holds another's centre is left out"
  let near = circle_of(tables:, circle_id: 12_156)
  assert !list.any(rows, fn(row) { from_centre(row:, circle: near) <. 1.0 })
    as "no row at the left-out circle's centre"
  let radius_of = fn(row: Row) {
    list.fold([12_155, 12_157, 12_158], 0.0, fn(found, circle_id) {
      let circle = circle_of(tables:, circle_id:)
      case inside(row:, circle:) {
        True -> circle.radius
        False -> found
      }
    })
  }
  list.each(rows, fn(row) {
    list.each(rows, fn(other) {
      case number_of(row:) == number_of(row: other) {
        True -> Nil
        False -> {
          let dx = row.x -. other.x
          let dz = row.z -. other.z
          assert dx *. dx +. dz *. dz
            >. float.min(radius_of(row), radius_of(other))
            *. float.min(radius_of(row), radius_of(other))
            as "two rows of one creature are farther apart than the smaller circle's radius"
        }
      }
    })
  })
}

pub fn a_creature_of_a_player_or_pet_unit_type_gives_not_started_test() -> Nil {
  use <- owned_test.run(60_000)
  let placed =
    placed_with(
      edits: [
        #("Creature2", simple, [#("CreationTypeEnum", Integer(3))]),
        #("Creature2", neighbour, [#("CreationTypeEnum", Integer(9))]),
      ],
      worlds: [training_world],
    )
  assert stood(placed:, creature: simple) == []
    && stood(placed:, creature: neighbour) == []
    as "no row for a unit type the server does not start"
  assert skipped_with(
    placed:,
    objective_id: 8788,
    why: objective_spawn.NotStarted(creature_id: simple, unit_type: 3),
  )
    as "unit type 3 is named"
  assert skipped_with(
    placed:,
    objective_id: 8789,
    why: objective_spawn.NotStarted(creature_id: neighbour, unit_type: 9),
  )
    as "unit type 9 is named"
}

pub fn an_objective_naming_a_creature_with_no_row_gives_no_creature_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let placed =
    placed_in(tables: character_tables.content_tables(), worlds: [
      training_world,
    ])
  // QuestObjective 6637 is type 3 of Creature2 22274, which the client has no row of.
  assert skipped_with(
    placed:,
    objective_id: 6637,
    why: objective_spawn.NoCreatureRow(creature_id: 22_274),
  )
  assert stood(placed:, creature: 22_274) == []
}

pub fn a_marker_id_with_no_circle_row_gives_no_marker_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // 7721's marker is made a WorldLocation2 id the client has no row of. (The client's real
  // tables hold six such type 12 objectives; the real-table test below reads them.)
  let placed =
    placed_with(
      edits: [
        #("QuestObjective", 7721, [
          #("worldLocationsIdIndicator00", Integer(60_000)),
        ]),
      ],
      worlds: [training_world],
    )
  assert stood(placed:, creature: talker) == []
  assert skipped_with(
    placed:,
    objective_id: 7721,
    why: objective_spawn.NoMarkerRow(marker_id: 60_000),
  )
}

pub fn a_group_that_lists_no_creature_gives_names_no_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let placed =
    placed_with(
      edits: [
        #("TargetGroup", 8374, [
          #("data0", Integer(0)),
          #("data1", Integer(0)),
          #("data2", Integer(0)),
          #("data3", Integer(0)),
          #("data4", Integer(0)),
          #("data5", Integer(0)),
        ]),
      ],
      worlds: [training_world],
    )
  let tables = character_tables.content_tables()
  let circle = circle_of(tables:, circle_id: 42_126)
  assert skipped_with(
    placed:,
    objective_id: 16_479,
    why: objective_spawn.NamesNoCreature(group_id: 8374),
  )
  assert list.all(
    [52_900, 52_901, 52_902, 52_903, 52_904, 52_905],
    fn(creature) { stood_in(placed:, creature:, circle:) == [] },
  )
    as "no creature of the emptied group stands at its circle"
}

pub fn checklist_objectives_of_types_14_18_and_10_place_nothing_and_are_named_in_the_gaps_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  let tables = character_tables.content_tables()
  let placed = placed_in(tables:, worlds: [training_world])
  let circle_ids_of = fn(types) {
    quest_objective.all(tables)
    |> list.filter(fn(objective) { list.contains(types, objective.type_) })
    |> list.flat_map(fn(objective) { quest_row.marker_ids(objective:) })
    |> set.from_list
  }
  let named = circle_ids_of([3, 12, 23])
  let checklist =
    set.difference(circle_ids_of([14, 18, 10]), named)
    |> set.to_list
    |> list.filter_map(fn(circle_id) {
      case world_location2.get(tables:, id: WorldLocation2Id(circle_id)) {
        Ok(circle) if circle.world_id != training_world -> Ok(circle)
        _ -> Error(Nil)
      }
    })
  assert checklist != []
    as "the fixture holds circles of types 14, 18 and 10 beyond the training world"
  list.each(checklist, fn(circle) {
    assert !list.any(placed.stand_rows, fn(row) { inside(row:, circle:) })
      as {
        "nothing stands at the checklist circle " <> int.to_string(circle.id)
      }
  })
  assert list.any(objective_spawn.gaps(), fn(entry) {
    string.contains(entry.missing, "types 14, 18 and 10")
  })
    as "the gaps name the checklist types that place nothing"
}

/// Whether the creature stands in the world as a row of any kind (a click or collect row of
/// the same creature at the same marker serves a step), or a stored row of it is there.
fn served_in(
  placed placed: Placed,
  held held: set.Set(#(Int, Int)),
  creature_id creature_id: Int,
  world_id world_id: Int,
) -> Bool {
  set.contains(held, #(world_id, creature_id))
  || list.any(objective_spawn.rows_of(placed), fn(row) {
    row.creature_id == creature_id && row.world_id == world_id
  })
}

/// The beyond-training circles of the talk and use objectives, with their creatures, and the
/// ids of those objectives' groups' creatures for type 23, as the tables name them.
fn beyond_steps(
  tables tables: store.Tables,
) -> List(#(Int, Int, world_location2.WorldLocation2)) {
  quest_objective.all(tables)
  |> list.filter(fn(objective) { objective.type_ == 3 || objective.type_ == 12 })
  |> list.flat_map(fn(objective) {
    quest_row.marker_ids(objective:)
    |> list.filter_map(fn(marker_id) {
      case world_location2.get(tables:, id: WorldLocation2Id(marker_id)) {
        Ok(circle) if circle.world_id != training_world ->
          Ok(#(objective.id, objective.data, circle))
        _ -> Error(Nil)
      }
    })
  })
}

pub fn the_fixtures_talk_and_use_steps_beyond_the_training_world_each_stand_or_name_a_skip_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  // The coverage measure's count of steps whose creature has no stand drops by the objectives
  // this closes: every talk and use objective with a circle beyond the training world has a
  // stand of its creature (in the circle, or in a circle within one radius of it), or a skip
  // that names the objective.
  let tables = character_tables.content_tables()
  let placed = placed_in(tables:, worlds: [training_world])
  let steps = beyond_steps(tables:)
  assert steps != []
    as "the fixture holds talk and use steps beyond the training world"
  list.each(steps, fn(step) {
    let #(objective_id, creature_id, circle) = step
    let stands =
      list.any(objective_spawn.rows_of(placed), fn(row) {
        row.creature_id == creature_id && row.world_id == circle.world_id
      })
    let named =
      list.any(placed.stand_skipped, fn(skip) {
        skip.objective_id == objective_id
      })
    assert stands || named
      as {
        "objective "
        <> int.to_string(objective_id)
        <> " has neither a stand of creature "
        <> int.to_string(creature_id)
        <> " in world "
        <> int.to_string(circle.world_id)
        <> " nor a skip"
      }
  })
  assert !list.any(objective_spawn.gaps(), fn(entry) {
    string.contains(
      entry.missing,
      "they stand only where a stored row puts them",
    )
  })
    as "the gaps no longer say that talk, use and choice creatures beyond the training world stand only where a stored row puts them"
}

pub fn the_real_tables_give_every_talk_use_and_choice_step_a_stand_or_a_named_skip_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.tag("real_tables")
  use <- whole_data.sweep(needs: [
    whole_data.client_tables(),
    whole_data.world_database(),
  ])
  let stored = collect.stored_by_the_world_database()
  let tables = client_tables.with_content_tables()
  let placed =
    objective_spawn.place(
      tables:,
      stored:,
      factions: spawn_support.the_boss_is_given_233(tables:),
      kinds: spawn_support.turret_kinds(),
      kills: set.new(),
      clicks: set.new(),
      grounds: dict.new(),
    )
  let held =
    list.map(stored, fn(row: Row) { #(row.world_id, row.creature_id) })
    |> set.from_list
  let steps = beyond_steps(tables:)
  assert steps != []
    as "the client's tables hold talk and use steps beyond the training world"
  list.each(steps, fn(step) {
    let #(objective_id, creature_id, circle) = step
    let served =
      served_in(placed:, held:, creature_id:, world_id: circle.world_id)
    let named =
      list.any(placed.stand_skipped, fn(skip) {
        skip.objective_id == objective_id
      })
    assert served || named
      as {
        "objective "
        <> int.to_string(objective_id)
        <> " has no stand, no stored row of creature "
        <> int.to_string(creature_id)
        <> " in world "
        <> int.to_string(circle.world_id)
        <> " and no skip"
      }
  })
  // A choice objective (type 23) beyond the training world stands one creature of its group
  // at each circle, or is named by a skip.
  let choices =
    quest_objective.all(tables)
    |> list.filter(fn(objective) { objective.type_ == 23 })
  list.each(choices, fn(objective) {
    let assert Ok(group) =
      objective_kind.used_group(objective_kind.of_row(objective))
      as "a type 23 objective names a group"
    let listed = target_group.listed_creatures(tables:, group: group.value)
    let named =
      list.any(placed.stand_skipped, fn(skip) {
        skip.objective_id == objective.id
      })
    let closed = fn(marker_id) {
      case world_location2.get(tables:, id: WorldLocation2Id(marker_id)) {
        Error(Nil) -> named
        Ok(circle) if circle.world_id == training_world -> True
        Ok(circle) ->
          named
          || list.any(listed, fn(creature_id) {
            served_in(placed:, held:, creature_id:, world_id: circle.world_id)
          })
      }
    }
    assert list.all(quest_row.marker_ids(objective:), closed)
      as {
        "choice objective "
        <> int.to_string(objective.id)
        <> " has a circle with no stand and no skip"
      }
  })
  let creatures = fn(row: Row) {
    creature2.get(tables, Creature2Id(row.creature_id))
  }
  assert list.all(placed.stand_rows, fn(row) { result.is_ok(creatures(row)) })
    as "every stand is of a creature the client has a row of"
  assert !list.any(placed.stand_rows, fn(row: Row) {
    set.contains(held, #(row.world_id, row.creature_id))
  })
    as "no stand repeats a creature a stored row holds in its world"
}
