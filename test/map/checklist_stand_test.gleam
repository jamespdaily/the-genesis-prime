//// The units the content load places for the checklist objectives (QuestObjective types 14 and
//// 18, and 10 with a TargetGroup) whose group has no stored spawn
//// (`genesis_prime/map/objective_spawn`). Expected values come from these places.
//// - `0x140550c50` and `0x140611680`: a unit counts for a checklist objective while it is in the
////   objective's TargetGroup and its checklist index's bit is clear, and the client counts an
////   index of 32 or more as never counted, so a count of N needs N units with N indexes.
//// - `QuestObjective.worldLocationsIdIndicator`: the client reads an objective's circle for
////   display only, so the places in it are the server's marked guess.
//// - The fixture's rows: 21294 (quest 10520) and 21307 (quest 10523) are type 14 of
////   TargetGroup 14425 (type 1: Creature2 73500), count 3; neither names a circle, so these
////   tests give them one, and take away their QuestDirection, by which the server counts them
////   at its places and would stand their units there. WorldLocation2 51744 (World 3460,
////   radius 27), 51740 (3460, radius 38), 52902 (3460, radius 1), 19369 (1387) and 29526 (426).
//// - TargetGroup 1 holds Creature2 1 ("Generic Creature - Test Unit"), 1972 and 1974 ("[PH]"
////   placeholders) and 1955, which has no row (`table_rows -- TargetGroup 1`).
////
//// The whole-data tests read the client's real tables and the world database's stored rows.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/place_objective
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, QuestObjectiveId, TargetGroupId}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/table/target_group as target_group_row
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/target_group
import genesis_prime/map/objective_spawn.{type Placed}
import genesis_prime/map/objective_spawn_report
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/unit_standing
import genesis_prime/shared/spell/activate
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import support/character_tables
import support/client_tables
import support/collect_placement_support as collect
import support/creature_set_support
import support/fixture_tables
import support/place_support
import support/planted_table.{type Cell, Float, Integer}
import support/quest_support
import support/whole_data
import tools/coverage/step_class
import tools/owned_test
import unitest

const circle = 51_744

const other_circle = 51_740

/// A circle of radius 1 in World 3460.
const narrow_circle = 52_902

const creature = 73_500

const group = 14_425

/// The mask's bits.
const indexes = 32

fn marked(
  objective objective: Int,
  circles circles: List(Int),
  count count: Int,
) -> #(String, Int, List(#(String, Cell))) {
  let columns = [
    "worldLocationsIdIndicator00", "worldLocationsIdIndicator01",
    "worldLocationsIdIndicator02",
  ]
  #("QuestObjective", objective, [
    #("count", Integer(count)),
    #("questDirectionId", Integer(0)),
    ..list.map(list.zip(columns, circles), fn(pair) {
      #(pair.0, Integer(pair.1))
    })
  ])
}

/// The placement over the fixture with these rows changed, a filler stored in World 3460.
fn with_placement(
  edits edits: List(#(String, Int, List(#(String, Cell)))),
  body body: fn(store.Tables, Placed) -> Nil,
) -> Nil {
  use changed <- fixture_tables.changes(edits:)
  let tables = character_tables.content_over(tables: changed)
  body(tables, collect.placed_in(tables:, worlds: [3460]))
}

pub fn a_one_creature_group_gets_count_units_in_the_circle_world_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables, placed <- with_placement(edits: [
    marked(objective: 21_294, circles: [circle], count: 5),
  ])
  let units = collect.checklist_units(placed:, creature:)
  assert list.length(units) == 5 as "count 5 places five units"
  let home = collect.circle_of(tables:, circle_id: circle)
  assert list.all(units, fn(row: Row) {
    row.world_id == home.world_id
    && collect.from_centre(row: row, circle: home) <=. home.radius
  })
    as "each stands in the circle, in the circle's world"
}

pub fn placed_checklist_units_have_distinct_indexes_under_32_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables, placed <- with_placement(edits: [
    marked(objective: 21_294, circles: [circle], count: 5),
    marked(objective: 21_307, circles: [other_circle], count: 5),
  ])
  let units = collect.checklist_units(placed:, creature:)
  assert list.length(units) == 10 as "two circles of five units each"
  let given =
    checklist_index.assign(
      tables:,
      candidates: collect.candidates_of(
        tables:,
        rows: units,
        sets: creature_set.none(),
      ),
      counted: place_count.counted_groups(tables:),
    )
    |> dict.values
  assert list.length(given) == 10
    && list.length(list.unique(given)) == 10
    && list.all(given, fn(index) { index >= 0 && index < indexes })
    as "every unit both objectives count has a checklist index of its own under 32"
}

pub fn a_multi_creature_group_is_dealt_round_robin_test() -> Nil {
  use <- owned_test.run(60_000)
  use _, placed <- with_placement(edits: [
    marked(objective: 21_294, circles: [circle], count: 5),
    #("TargetGroup", group, [
      #("data1", Integer(73_422)),
      #("data2", Integer(73_492)),
    ]),
  ])
  assert list.map([creature, 73_422, 73_492], fn(one) {
      list.length(collect.checklist_units(placed:, creature: one))
    })
    == [2, 2, 1]
    as "five units go to three creatures in turn, each at least once"
}

pub fn units_of_one_creature_stand_at_least_1_m_apart_test() -> Nil {
  use <- owned_test.run(60_000)
  use _, placed <- with_placement(edits: [
    marked(objective: 21_294, circles: [narrow_circle], count: 10),
  ])
  let units = collect.checklist_units(placed:, creature:)
  assert list.length(units) == 10
  assert collect.nearest_pair(rows: units) >=. 0.999
    as "ten units in a circle of radius 1 widen the ring until they stand 1 m apart"
}

pub fn units_spread_over_all_circles_of_an_objective_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables, placed <- with_placement(edits: [
    marked(objective: 21_294, circles: [circle, 19_369, 29_526], count: 5),
  ])
  let units = collect.checklist_units(placed:, creature:)
  assert list.map([circle, 19_369, 29_526], fn(id) {
      let home = collect.circle_of(tables:, circle_id: id)
      list.count(units, fn(row: Row) {
        row.world_id == home.world_id
        && collect.from_centre(row: row, circle: home)
        <=. float.max(home.radius, 2.0)
      })
    })
    == [2, 2, 1]
    as "the count is dealt to the circles one at a time, each in its own world"
}

pub fn a_wide_circle_caps_the_ring_at_50_m_test() -> Nil {
  use <- owned_test.run(60_000)
  // Rows: a circle of radius 300 is capped, one of radius 80 keeps half its radius.
  list.each([#(300.0, 50.0), #(80.0, 40.0)], fn(row) {
    let #(radius, reach) = row
    use tables, placed <- with_placement(edits: [
      marked(objective: 21_294, circles: [circle], count: 5),
      #("WorldLocation2", circle, [#("radius", Float(radius))]),
    ])
    let home = collect.circle_of(tables:, circle_id: circle)
    let units = collect.checklist_units(placed:, creature:)
    assert list.length(units) == 5
    assert list.all(units, fn(unit) {
      float.absolute_value(
        collect.from_centre(row: unit, circle: home) -. reach,
      )
      <. 0.01
    })
      as {
        "the ring of a circle of radius "
        <> float.to_string(radius)
        <> " has radius "
        <> float.to_string(reach)
      }
  })
}

pub fn an_objective_with_stored_spawns_is_not_placed_again_test() -> Nil {
  use <- owned_test.run(60_000)
  use changed <- fixture_tables.changes(edits: [
    marked(objective: 21_294, circles: [circle], count: 5),
  ])
  let tables = character_tables.content_over(tables: changed)
  // Stored units count wherever they are: the objective's count of them serves it (with
  // fewer, the ones it misses are stood: objective_spawn_test).
  let stored_elsewhere =
    list.map([1, 2, 3, 4, 5], fn(id) {
      collect.stored(tables:, id:, creature_id: creature, world_id: 426)
    })
  assert collect.checklist_units(
      placed: collect.placed_over(tables:, stored: stored_elsewhere),
      creature:,
    )
    == []
    as "the count of stored spawns of the group's creature, in any world, serves the objective"
  assert list.length(collect.checklist_units(
      placed: collect.placed_in(tables:, worlds: [3460]),
      creature:,
    ))
    == 5
    as "with none stored the units are placed"
}

/// The client's tables and the world database's stored rows, with the placement's outcomes.
type Real {
  Real(
    tables: store.Tables,
    outcomes: List(objective_spawn.StepOutcome),
    stored: List(Row),
  )
}

/// What the tests over the real tables and world database need; each sweeps for it itself, as
/// `whole_table_rule` reads a test's own body.
fn needs() -> List(whole_data.Need) {
  [whole_data.client_tables(), whole_data.world_database()]
}

fn whole(body body: fn(Real) -> Nil) -> Nil {
  let tables = client_tables.with_content_tables()
  let stored = collect.stored_by_the_world_database()
  body(Real(
    tables:,
    stored:,
    outcomes: objective_spawn.step_outcomes(tables:, stored:),
  ))
}

fn placement_of(real: Real) -> Placed {
  collect.placed_over(tables: real.tables, stored: real.stored)
}

fn group_of(
  real real: Real,
  objective_id objective_id: Int,
) -> objective_spawn.StepGroup {
  let assert Ok(outcome) =
    list.find(real.outcomes, fn(one) { one.objective_id == objective_id })
    as "the checklist objective has an outcome"
  outcome.group
}

/// Whether one gap of the placement holds every one of the words.
fn a_gap_names(words: List(String)) -> Bool {
  list.any(objective_spawn_report.gaps(), fn(entry) {
    list.all(words, string.contains(entry.missing, _))
  })
}

/// The checklist objectives of a quest, with the TargetGroup each names.
fn quest_checklists(tables: store.Tables) -> List(#(QuestObjective, Int)) {
  let in_quest =
    quest2.all(tables)
    |> list.flat_map(fn(quest) { quest_row.objective_ids(quest:) })
    |> set.from_list
  quest_objective.all(tables)
  |> list.filter_map(fn(row) {
    let kind = objective_kind.of_row(row)
    case
      set.contains(in_quest, row.id),
      objective_kind.used_checklist_group(kind),
      objective_kind.talked_checklist_group(kind)
    {
      True, Ok(found), _ | True, _, Ok(found) -> Ok(#(row, found.value))
      _, _, _ -> Error(Nil)
    }
  })
}

pub fn a_count_over_32_places_nothing_and_is_a_named_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  use real <- whole
  list.each([2889, 2901, 7207, 7355], fn(objective_id) {
    let assert Ok(row) =
      quest_objective.get(real.tables, id: QuestObjectiveId(objective_id))
      as "the row is in the table"
    assert row.count > indexes
    assert group_of(real:, objective_id:)
      == objective_spawn.StepCountOverIndexes
      as { "objective " <> int.to_string(objective_id) <> " places nothing" }
    assert a_gap_names([int.to_string(objective_id), "32"])
      as { "a gap names objective " <> int.to_string(objective_id) }
  })
}

pub fn a_planted_count_of_33_places_no_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  use _, placed <- with_placement(edits: [
    marked(objective: 21_294, circles: [circle], count: 33),
  ])
  assert collect.checklist_units(placed:, creature:) == []
  assert list.contains(
    placed.checklist_skipped,
    objective_spawn.Skipped(21_294, objective_spawn.CountOverIndexes(33)),
  )
}

pub fn a_type_9_or_union_group_places_nothing_and_is_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  use real <- whole
  let unreadable =
    quest_checklists(real.tables)
    |> list.filter_map(fn(pair) {
      let #(row, group) = pair
      case
        quest_row.marker_ids(objective: row),
        target_group_row.get(real.tables, id: TargetGroupId(group))
      {
        [_, ..], Ok(found) if found.type_ != 1 -> Ok(row.id)
        _, _ -> Error(Nil)
      }
    })
    |> list.sort(int.compare)
  assert unreadable == [8222, 8895, 10_011, 10_076, 11_515, 11_516]
    as "three union groups and three type 9 groups have a circle"
  list.each(unreadable, fn(objective_id) {
    assert group_of(real:, objective_id:) == objective_spawn.StepGroupNotRead
  })
  assert a_gap_names(list.map(unreadable, int.to_string))
}

pub fn a_creature_with_no_creature_row_is_never_placed_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  use real <- whole
  let rowless = [5138, 8354, 8335, 8334, 1955]
  assert list.all(rowless, fn(id) {
    creature2.get(real.tables, Creature2Id(id)) == Error(Nil)
  })
  assert !list.any(objective_spawn.rows_of(placement_of(real)), fn(row: Row) {
    list.contains(rowless, row.creature_id)
  })
    as "no row is placed of a creature the client has no row of"
  list.each([1915, 3673], fn(objective_id) {
    assert group_of(real:, objective_id:) == objective_spawn.StepNoCreatureRow
    assert a_gap_names([int.to_string(objective_id), "no Creature2 row"])
  })
}

pub fn objective_16257_places_nothing_from_its_test_group_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  use real <- whole
  assert group_of(real:, objective_id: 16_257)
    == objective_spawn.StepGroupNotRead
  assert !list.any(placement_of(real).checklist_rows, fn(row: Row) {
    list.contains([1, 1972, 1974], row.creature_id)
  })
    as "no unit of the test group is placed"
  assert a_gap_names(["16257", "test"])
}

pub fn type_14_objectives_with_no_circle_are_counted_gaps_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  use real <- whole
  // A type 14 objective with a creature-list group of which no creature has a stored row, with
  // no circle of its own: those whose QuestDirection gives circles are named apart.
  let stored_creatures =
    list.filter(real.stored, fn(row: Row) {
      spawn.starts_entity_type(entity_type: row.entity_type)
    })
    |> list.map(fn(row: Row) { row.creature_id })
    |> set.from_list
  let uncircled =
    quest_checklists(real.tables)
    |> list.filter(fn(pair) {
      let #(row, group) = pair
      let creatures = target_group.creatures_of(tables: real.tables, group:)
      row.type_ == 14
      && quest_row.marker_ids(objective: row) == []
      && row.count <= indexes
      && creatures != []
      && !list.any(creatures, fn(one) {
        set.contains(stored_creatures, one.value)
      })
    })
  let #(directed, bare) =
    list.partition(uncircled, fn(pair) {
      place_count.places(tables: real.tables, objective: pair.0) != []
    })
  assert list.length(bare) == 47 && list.length(directed) == 9
  list.each(uncircled, fn(pair) {
    assert group_of(real:, objective_id: { pair.0 }.id)
      == objective_spawn.StepWithoutCircle
  })
  assert a_gap_names(["47", "no circle"])
  assert a_gap_names(["9", "QuestDirection"])
}

pub fn a_checklist_objective_with_fewer_units_than_count_is_named_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  use real <- whole
  let candidates =
    collect.candidates_of(
      tables: real.tables,
      rows: list.append(
        real.stored,
        objective_spawn.rows_of(placement_of(real)),
      ),
      sets: creature_set.taken_of(
        rows: creature_set_support.migrated_rows(),
        tables: real.tables,
      ),
    )
  let types = set.from_list([10, 14, 18])
  let checklists =
    checklist_index.checklists(
      tables: real.tables,
      candidates:,
      counted: place_count.counted_groups(tables: real.tables),
    )
    |> quest_support.quest_checklists
  let short =
    checklists
    |> list.filter(fn(found) {
      let #(_, objective_id, checklist) = found
      let assert Ok(row) =
        quest_objective.get(real.tables, id: QuestObjectiveId(objective_id))
        as "a checklist names a QuestObjective row"
      set.contains(types, row.type_)
      && target_group_row.get(real.tables, id: TargetGroupId(row.data))
      != Error(Nil)
      && list.length(checklist.targets) < checklist.count
    })
    |> list.map(fn(found) { found.1 })
    |> list.unique
    |> list.sort(int.compare)
  // Objectives 8895, 11515 and 11516 talk by creature set: the units of the creature_set
  // table's creatures are their targets.
  assert list.filter([8895, 11_515, 11_516], list.contains(short, _)) == []
    as "a talk goal by creature set has as many units as its count"
  assert short
    == list.sort(
      list.append(
        objective.short_group_objectives,
        objective.short_checklist_objectives,
      ),
      int.compare,
    )
    as "the objectives of types 10, 14 and 18 with fewer units than their count are the ones the gaps name"
  // Every placed objective has its count of targets with indexes of their own.
  let given =
    checklist_index.assign(
      tables: real.tables,
      candidates:,
      counted: place_count.counted_groups(tables: real.tables),
    )
  let placed_objectives =
    list.filter_map(real.outcomes, fn(one) {
      case one.group == objective_spawn.StepPlaced {
        True -> Ok(one.objective_id)
        False -> Error(Nil)
      }
    })
    |> set.from_list
  let alike =
    list.filter_map(checklists, fn(found) {
      let #(_, objective_id, checklist) = found
      let distinct =
        list.filter_map(checklist.targets, dict.get(given, _))
        |> list.unique
      case
        set.contains(placed_objectives, objective_id)
        && list.length(distinct) < checklist.count
      {
        True -> Ok(objective_id)
        False -> Error(Nil)
      }
    })
  assert alike == []
    as "no placed objective needs a checklist index past the mask's 32"
}

/// The rows as a place counts them: each spawn's unit, where it stands and the checklist
/// index the load gives it.
fn standings_of(
  tables tables: store.Tables,
  rows rows: List(Row),
) -> List(unit_standing.Standing) {
  let candidates =
    collect.candidates_of(tables:, rows:, sets: creature_set.none())
  let given =
    checklist_index.assign(
      tables:,
      candidates:,
      counted: place_count.counted_groups(tables:),
    )
  list.map2(rows, candidates, fn(row: Row, candidate) {
    unit_standing.Standing(
      unit: candidate.unit,
      checklist_index: result.unwrap(dict.get(given, candidate.spawn), 0),
      world_id: row.world_id,
      x: row.x,
      z: row.z,
      // No place of a type 14 objective, the ones these tests count at, reads it.
      hit_radius: 0.0,
    )
  })
}

pub fn a_place_counted_objective_counts_its_placed_units_at_its_places_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  use real <- whole
  let standing =
    standings_of(
      tables: real.tables,
      rows: list.append(
        real.stored,
        objective_spawn.rows_of(placement_of(real)),
      ),
    )
  // 14042 and 14573 (type 10, data 0) are place-counted and have no outcome: their kind
  // names no unit, so the placement never looks at them.
  let placed_counted =
    place_count.place_counted(tables: real.tables)
    |> list.filter(fn(row) {
      list.any(real.outcomes, fn(one) {
        one.objective_id == row.id && one.group == objective_spawn.StepPlaced
      })
    })
  // Quests 6279 and 6512 (QuestObjective 9730 and 10099, count 5, QuestDirection 2489), and
  // 9537 (18202, count 6).
  let assert [first, second, short] = placed_counted
    as "three place-counted objectives are placed"
  assert #(first.id, second.id, short.id) == #(9730, 10_099, 18_202)
  let counted_at = fn(objective_id, location: world_location2.WorldLocation2) {
    place_objective.indexes_counted(
      tables: real.tables,
      objective_id:,
      place: place_support.at(
        world_id: location.world_id,
        world_zone_id: location.world_zone_id,
        x: location.position0,
        y: location.position1,
        z: location.position2,
      ),
      standing: fn() { standing },
    )
  }
  // 18202 stays short of its 6: the world database stores 4 of its units, 3 of them 1 to 4 m
  // outside their places (46061, 46058 and 46062), circles of 1 m. So only the stored one in
  // 46057 and the 2 the placement stands, at 46059 and 46060, count.
  assert place_count.places(tables: real.tables, objective: short)
    |> list.filter(fn(location) { counted_at(short.id, location) != [] })
    |> list.map(fn(location) { location.id })
    == [46_059, 46_060, 46_057]
    as "18202 counts a unit at three of its places"
  list.each([first, second], fn(row) {
    let places = place_count.places(tables: real.tables, objective: row)
    assert list.map(places, fn(location) { location.id })
      == [52_820, 52_821, 52_822, 52_823, 52_824, 52_825, 52_826]
    let counted = list.map(places, counted_at(row.id, _))
    assert list.all(counted, fn(indexes) { list.length(indexes) == 1 })
      as {
        "each of the seven places of objective "
        <> int.to_string(row.id)
        <> " counts a unit"
      }
    assert list.length(list.unique(counted)) == 7
      as "and each counts its own checklist index"
  })
}

pub fn the_checklist_placement_counts_are_pinned_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  use real <- whole
  let placed_types =
    real.outcomes
    |> list.filter(fn(one) {
      one.checklist && one.group == objective_spawn.StepPlaced
    })
    |> list.map(fn(one) {
      let assert Ok(row) =
        quest_objective.get(real.tables, id: QuestObjectiveId(one.objective_id))
        as "the outcome names a row"
      row.type_
    })
  let placed = placement_of(real)
  let by_world =
    list.group(placed.checklist_rows, fn(row: Row) { row.world_id })
    |> dict.to_list
    |> list.map(fn(entry) { #(entry.0, list.length(entry.1)) })
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
  assert #(
      list.map([10, 14, 18], fn(type_) {
        list.count(placed_types, fn(one) { one == type_ })
      }),
      list.length(placed.checklist_rows),
      by_world,
    )
    // 21 of the units, of 8 objectives, are the ones a checklist short of stored units
    // misses: 4847, 5361, 6170, 7793, 9195, 15356, 16300 and 18202.
    == #([6, 154, 5], 724, [
      #(22, 48),
      #(51, 126),
      #(426, 6),
      #(790, 15),
      #(990, 3),
      #(1061, 170),
      #(1064, 3),
      #(1068, 87),
      #(1387, 5),
      #(1421, 132),
      #(1629, 75),
      #(1634, 4),
      #(1658, 22),
      #(2979, 7),
      #(2997, 16),
      #(3335, 5),
    ])
    as "placed checklist objectives by type (10, 14, 18), units, and units by world"
}

pub fn a_placed_unit_with_no_usable_click_is_a_stated_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: needs())
  use real <- whole
  // A click needs an activate spell on the creature (the client casts it) or a quest link
  // (the client offers Interact): `QuestObjective.type.14`. Rows: types 14 and 10. A
  // place-counted objective needs none: a unit counts when the player reaches its place
  // (record QuestObjective.21294.places).
  let unclickable =
    placement_of(real).checklist_rows
    |> list.filter_map(fn(row: Row) {
      let assert Ok(of) =
        creature2.get(real.tables, Creature2Id(row.creature_id))
        as "a placed creature has a row"
      let spells =
        list.any(activate.creature_of(of).columns, fn(column) {
          column.spell4_id != 0
        })
      case spells || objective_link.has_link(row: of) {
        True -> Error(Nil)
        False -> Ok(row.creature_id)
      }
    })
    |> set.from_list
  let cases =
    quest_checklists(real.tables)
    |> list.filter(fn(pair) {
      let #(row, group) = pair
      row.type_ != 18
      && !place_count.is_place_counted(tables: real.tables, objective: row)
      && group_of(real:, objective_id: row.id) == objective_spawn.StepPlaced
      && list.any(
        target_group.creatures_of(tables: real.tables, group:),
        fn(one) { set.contains(unclickable, one.value) },
      )
    })
    |> list.map(fn(pair) { { pair.0 }.id })
    |> list.sort(int.compare)
  assert cases == [6540, 7038, 14_176, 16_337, 16_476, 19_132]
  list.each(cases, fn(objective_id) {
    assert a_gap_names([int.to_string(objective_id), "click"])
      as { "a gap names objective " <> int.to_string(objective_id) }
  })
  // Record ActionBarShortcutSet.quest_sets: the spells of the two type 14 cases.
  assert a_gap_names(["6540", "320", "36177", "14176", "365", "41003"])
    as "a gap names the action bar sets 6540 and 14176 wait for"
  // QuestDirection 2489 names seven places for a count of five.
  assert a_gap_names(["9730", "10099", "each of the seven places"])
    as "a gap names the unit 9730 and 10099 stand at each of their places"
}

pub fn the_coverage_lists_the_checklist_placement_numbers_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("gaps")
  use tables, placed <- with_placement(edits: [
    marked(objective: 21_294, circles: [circle], count: 5),
    marked(objective: 21_307, circles: [other_circle], count: 33),
  ])
  let stored = collect.holding_spawns_in(tables:, worlds: [3460])
  let measured = step_class.placement(tables:, stored:)
  assert step_class.placement_ids(
      measured,
      group: objective_spawn.StepCountOverIndexes,
    )
    |> list.contains(21_307)
    as "the measure lists the checklist that counts too many"
  assert step_class.placement_ids(measured, group: objective_spawn.StepPlaced)
    |> list.contains(21_294)
    as "the measure lists the placed checklist"
  assert string.contains(
    step_class.render_placement(placement: measured),
    "a checklist that counts more units than the 32 checklist indexes of a mask: ",
  )
  assert list.any(objective_spawn_report.report(placed:), fn(line) {
    string.starts_with(
      line,
      "checklist objectives: placed "
        <> int.to_string(list.length(placed.checklist_rows))
        <> " ",
    )
  })
    as "the start log counts the checklist units"
}
