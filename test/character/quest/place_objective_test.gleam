//// The objectives the place pass reads (`genesis_prime/character/quest/place_objective`), over
//// the client's whole tables and the units of the world database. Expected values come
//// from these places.
//// - `QuestObjective.type.22`: the marker of a place objective is its
////   worldLocationsIdIndicator00 to 03 (`0x140485fa0` tests a place by its WorldLocation2
////   row); of the client's 511 type 22 objectives, 468 name a marker row and 43 name none
////   (counted over `QuestObjective` of the client's files), and the client has no other
////   way to tell where such an objective is done.
//// - `QuestObjective.21294.places`: a type 14 objective whose TargetGroup holds only
////   creatures the client never offers (Creature2 with no activate spell, no
////   prerequisite on an activate spell, no questAnimStateId and no
////   prerequisiteIdAnimState) and whose questDirectionId is not 0 is counted by the
////   player's presence at one of its places. The client's rows name seven: 9730 and 10099
////   (TargetGroup 12202, Creature2 67630, 7 places in World 1068), 16307 (7942, 52632, 5
////   places in World 1061), 16365 (8011, 52989, places 41678 of radius 110 and 25438 of
////   radius 3.1 in World 51), 18202 (10229, Creature2 51952 to 51957, 10 places in World
////   1061) and 21294 and 21307 (14425, 73500, 3 places in World 3460).
//// - The world database's spawns of these creatures, copied as they are
////   (`test/fixture/world_data_places/spawn.tsv`): 29338 to 29340 of 73500 stand each
////   within 0.5 of one of the three places of 21294 and 21307; 30643 to 30647 of 52632
////   stand each within 1.0 of one of 16307's five places; 9719 to 9722 of 52989 stand within
////   110 of 41678 and none within 3.1 of 25438; 29859 of 51957 stands within 1.0 of place
////   46057 of 18202's ten and the other nine places hold none of its four spawns; Creature2
////   67630 has no spawn, so none of the seven places of 9730 and 10099 holds a unit.

import genesis_prime/character/quest/place_objective
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/id.{QuestObjectiveId}
import genesis_prime/data/table/quest_objective
import genesis_prime/root/content/place_goal_marker as content_place_goal_marker
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import shared/creature/spawn_support
import support/client_tables
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table.{Integer}
import tools/import_world_data
import tools/owned_test
import unitest

/// The marker ids of every QuestObjective row, read as the client's columns name them
/// (`worldLocationsIdIndicator00` to `03`, 0 for none), are the ones `quest_row.marker_ids`
/// gives, the same as `place_objective.marker_ids` gave before the function moved.
pub fn place_objective_marker_ids_of_every_quest_objective_row_are_unchanged_by_the_move_to_quest_row_test() -> Nil {
  // deadline: 4 s measured: the client's tables are read once for the run
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let rows = quest_objective.all(client_tables.with_content_tables())
  assert rows != [] as "the client's QuestObjective table has rows"
  list.each(rows, fn(row) {
    let expected =
      list.filter(
        [
          row.world_locations_id_indicator00,
          row.world_locations_id_indicator01,
          row.world_locations_id_indicator02,
          row.world_locations_id_indicator03,
        ],
        fn(id) { id != 0 },
      )
    assert quest_row.marker_ids(objective: row) == expected
      as { "QuestObjective " <> int.to_string(row.id) }
  })
  assert list.any(rows, fn(row) { quest_row.marker_ids(objective: row) != [] })
    as "some rows have markers"
}

pub fn every_type_22_objective_has_a_marker_or_is_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.with_content_tables()
  let type_22 =
    list.filter(quest_objective.all(tables), fn(row) { row.type_ == 22 })
  assert list.length(type_22) == 511
    as "the client's table holds 511 type 22 objectives"
  assert list.count(type_22, fn(row) {
      place_objective.markers(tables:, objective: row) != []
    })
    == 468
    as "468 of them name a marker row"
  assert list.length(place_objective.unmarked(tables:, stored: dict.new()))
    == 43
    as "the other 43 are the ones the start reports"
  assert list.map(place_objective.repeated(tables:), fn(row) { row.id })
    == [14_205, 14_577]
    as "two type 22 objectives have a count above 1, which the start reports with the unmarked ones"
  assert list.all(
    place_objective.unmarked(tables:, stored: dict.new()),
    fn(row) { place_objective.markers(tables:, objective: row) == [] },
  )
    as "a reported objective names no marker row"

  // The place-counted checklists and, from the world database's rows of their units,
  // the places that hold none.
  let counted = place_count.place_counted(tables:)
  assert list.map(counted, fn(row) { row.id })
    == [9730, 10_099, 14_042, 14_573, 16_307, 16_365, 18_202, 21_294, 21_307]
    as "the seven type 14 rows and the two type 10 rows of never-offered creatures with places"
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(_) =
    import_world_data.import_spawns(
      db: content_support.connect(database:),
      folder: "test/fixture/world_data_places",
    )
    as "the planted world-database rows import"
  let assert Ok(rows) =
    content_spawn.rows(db: content_support.connect(database:))
    as "the spawn rows read back"
  let assert Ok(place_rows) =
    content_place_goal_marker.rows(db: content_support.connect(database:))
    as "the stored places read back"
  let stored =
    list.group(place_rows, fn(row) { row.objective_id })
    |> dict.map_values(fn(_, rows) {
      list.map(rows, fn(row) { row.world_location2_id })
    })
  assert list.length(place_objective.unmarked(tables:, stored:)) == 35
    as "the stored places of migration 0199 give 8 of the 43 a place, so the start reports 35; the yes at an exit counts one of them, 14634"
  let selection =
    spawn.select(
      kills: set.new(),
      rows:,
      tables:,
      formulas: rating.formulas(tables:),
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      factions: creature_faction.none(),
    )
  assert selection.refusals == [] as "every row passes the spawn checks"
  let empty =
    place_objective.places_without_unit(
      tables:,
      standings: list.flat_map(dict.values(selection.worlds), fn(spawns) {
        place_objective.standings(tables:, spawns:)
      }),
    )
    |> list.map(fn(found) { #(found.0, list.sort(found.1, int.compare)) })
  assert empty
    == [
      #(9730, [52_820, 52_821, 52_822, 52_823, 52_824, 52_825, 52_826]),
      #(10_099, [52_820, 52_821, 52_822, 52_823, 52_824, 52_825, 52_826]),
      // The planted rows hold no Flank Point.
      #(14_042, [30_706, 30_707, 30_708, 43_081, 43_082, 43_083]),
      #(14_573, [32_641, 32_642, 32_643, 43_084, 43_085, 43_086]),
      #(16_365, [25_438]),
      #(18_202, [
        40_798,
        41_219,
        41_223,
        41_227,
        46_058,
        46_059,
        46_060,
        46_061,
        46_062,
      ]),
    ]
    as "9730, 10099, 14042 and 14573 have no unit, 16365's place 25438 and nine of 18202's ten places hold none; 16307, 21294 and 21307 have a unit at every place"
}

pub fn places_of_a_place_counted_objective_are_its_direction_entries_test() -> Nil {
  // deadline: 5 s measured: the fixture tables
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let places_of = fn(objective_id) {
    let assert Ok(row) =
      quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
      as "the fixture holds the objective"
    place_count.places(tables:, objective: row)
    |> list.map(fn(location) { location.id })
  }
  // QuestObjective 21294 names QuestDirection 2488, whose entries name WorldLocation2
  // 51698, 51699 and 51700.
  assert places_of(21_294) == [51_698, 51_699, 51_700]
  // 21271 (type 22) names no direction.
  assert places_of(21_271) == []
}

/// A type 10 objective whose data names a TargetGroup is a checklist the server advances, and
/// the player's presence at one of its places counts nothing: the five rows of the client that
/// name a questDirectionId (9820, 15858, 16300, 16337 and 16476) are not place-counted, and
/// neither is a row that is a place-counted type 14 objective but for its type.
pub fn a_type_10_group_objective_is_not_counted_by_standing_at_a_direction_test() -> Nil {
  // deadline: 10 s measured: the client's tables are read once for the run, and the fixture's
  use <- owned_test.run(60_000)
  let fixture = fixture_tables.shared()
  let place_counted = fn(tables, id) {
    let assert Ok(row) = quest_objective.get(tables:, id: QuestObjectiveId(id))
      as "the tables hold the objective"
    place_count.is_place_counted(tables:, objective: row)
  }
  // Control: QuestObjective 21294 (type 14, TargetGroup 14425) is counted by presence, so the
  // refusal of the same row as a type 10 is the type's and not the group's.
  assert place_counted(fixture, 21_294)
    as "the type 14 row over a group of creatures never offered is place-counted"
  fixture_tables.changed(
    table: "QuestObjective",
    id: 21_294,
    with: [#("type", Integer(10))],
    body: fn(tables) {
      let assert Ok(row) =
        quest_objective.get(tables:, id: QuestObjectiveId(21_294))
        as "the edited tables hold the objective"
      assert objective_kind.of_row(row)
        == objective_kind.ServerGroupChecklist(
          target_group_id: id.TargetGroupId(row.data),
        )
        as "the edited row reads as a type 10 checklist of its group"
      assert !place_count.is_place_counted(tables:, objective: row)
        as "the same row as a type 10 is not counted by standing at its places"
    },
  )
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.with_content_tables()
  let named = [
    4489,
    7038,
    9820,
    15_858,
    16_257,
    16_300,
    16_337,
    16_438,
    16_476,
    19_132,
  ]
  list.each(named, fn(objective_id) {
    let assert Ok(row) =
      quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
      as "the client's tables hold the objective"
    assert row.type_ == 10 && row.data != 0
    assert objective_kind.of_row(row)
      == objective_kind.ServerGroupChecklist(target_group_id: id.TargetGroupId(
        row.data,
      ))
      as "a type 10 row that names a group reads as a group checklist"
    assert !place_count.is_place_counted(tables:, objective: row)
      as "and is not place-counted"
  })
  let with_a_direction =
    list.filter(named, fn(objective_id) {
      let assert Ok(row) =
        quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
        as "the client's tables hold the objective"
      row.quest_direction_id != 0
    })
  assert with_a_direction == [9820, 15_858, 16_300, 16_337, 16_476]
    as "five of the ten name a questDirectionId"
  assert list.all(
    quest_objective.all(tables)
      |> list.filter(fn(row) { row.type_ == 10 && row.data != 0 }),
    fn(row) { !place_count.is_place_counted(tables:, objective: row) },
  )
    as "none of the 15 type 10 rows with data is place-counted, the five whose data names no group included"
}
