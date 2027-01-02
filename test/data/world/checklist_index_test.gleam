//// The checklist index of each spawn (`genesis_prime/data/world/checklist_index`): the bit
//// the unit stands for in the mask of every checklist objective that counts it. Expected
//// values come from these places.
//// - `opcode.0x262`: the unit's index is one signed byte, the same for every player.
//// - `0x140611680` (`IsLogObjectiveTargetCounted`): the client tests the bit
////   `mask & (1 << index)` and counts an index of 32 or more as never counted, so a
////   checklist needs the indexes of its targets distinct in 0 to 31 to reach its count
////   (`opcode.0x361`: the server's mask has 32 bits).
//// - The world database gives all three spawns of Creature2 73500 (29338 to 29340, the
////   targets of objectives 21294 and 21307, count 3 each) the index 0 and the seven of
////   Creature2 73422 (29186 to 29192, the targets of 21319 and 21378, count 2 each) the
////   index 0: its indexes cannot complete them.
////
//// The client's rows in the fixture (`table_rows -- QuestObjective`):
//// - 21294 (quest 10520) and 21307 (quest 10523): type 14, TargetGroup 14425, which is
////   Creature2 73500, count 3.
//// - 21319 (quest 10525) and 21378 (quest 10526): type 18, TargetGroup 14368, which is
////   Creature2 73422, count 2.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/checklist_index.{Candidate}
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/target_group.{type Unit, Unit}
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/quest/place_count
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import simplifile
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test
import unitest

/// The unit a spawn of the creature is, read from the creature's row: its faction and
/// race are the row's.
fn unit_of(tables tables: table_store.Tables, creature creature: Int) -> Unit {
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature))
    as "the fixture holds the creature's row"
  Unit(
    creature_id: Creature2Id(creature),
    faction_id: Faction2Id(row.faction_id),
    unit_race_id: creature2.unit_race_id(row),
    set_id: 0,
  )
}

/// A spawn of the creature numbered `number`.
fn spawn_of(
  tables tables: table_store.Tables,
  creature creature: Int,
  number number: Int,
) -> checklist_index.Candidate {
  Candidate(
    spawn: SpawnId(number),
    world_id: 0,
    unit: unit_of(tables:, creature:),
  )
}

fn spawns_of(
  tables tables: table_store.Tables,
  creature creature: Int,
  numbers numbers: List(Int),
) -> List(checklist_index.Candidate) {
  list.map(numbers, fn(number) { spawn_of(tables:, creature:, number:) })
}

/// The numbers from `from` to `last`, both included.
fn upto(last: Int, from from: Int) -> List(Int) {
  int.range(from:, to: last + 1, with: [], run: list.prepend) |> list.reverse
}

fn index_of(indexes indexes: Dict(SpawnId, Int), number number: Int) -> Int {
  let assert Ok(index) = dict.get(indexes, SpawnId(number))
    as "every candidate spawn is given an index"
  index
}

fn indexes_of(
  indexes indexes: Dict(SpawnId, Int),
  numbers numbers: List(Int),
) -> List(Int) {
  list.map(numbers, fn(number) { index_of(indexes:, number:) })
}

pub fn six_circuits_of_a_ship_have_six_list_places_test() -> Nil {
  use <- owned_test.run(60_000)
  // QuestObjective 13965 (Dominion) and 14622 (Exile) count 6 circuits each. Creature2 37853
  // alone is in their TargetGroup 4685; the others are the circuits of their reward panes,
  // 39974 to 39978 and 50601, 50603 to 50607. The mask needs the six bits apart
  // (0x140611680).
  let tables = fixture_tables.shared()
  [
    [37_853, 39_974, 39_975, 39_976, 39_977, 39_978],
    [50_601, 50_603, 50_604, 50_605, 50_606, 50_607],
  ]
  |> list.each(fn(ship) {
    let candidates =
      list.index_map(ship, fn(creature, number) {
        spawn_of(tables:, creature:, number: number + 1)
      })
    let indexes =
      checklist_index.assign(
        tables:,
        candidates:,
        counted: place_count.counted_groups(tables:),
      )
    assert indexes_of(indexes:, numbers: [1, 2, 3, 4, 5, 6])
      == [0, 1, 2, 3, 4, 5]
      as "each circuit of a ship takes a list place of its own"
  })
}

pub fn the_three_manifestations_hold_distinct_checklist_indexes_test() -> Nil {
  use <- owned_test.run(10_000)
  // Objectives 21294 and 21307 count three of the three spawns of Creature2 73500: the
  // client's mask needs the three bits apart (0x140611680), and the world database's
  // 0, 0 and 0 would leave a mask of one bit.
  let tables = fixture_tables.shared()
  let spawns =
    spawns_of(tables:, creature: 73_500, numbers: [29_338, 29_339, 29_340])
  let indexes =
    checklist_index.assign(
      tables:,
      candidates: spawns,
      counted: place_count.counted_groups(tables:),
    )
  assert indexes_of(indexes:, numbers: [29_338, 29_339, 29_340]) == [0, 1, 2]
    as "opcode.0x262: each spawn takes the lowest index no other target of its objectives holds, in spawn order"
  let found =
    checklist_index.checklists(
      tables:,
      candidates: spawns,
      counted: place_count.counted_groups(tables:),
    )
    |> quest_support.quest_checklists
    |> list.filter(fn(found) { list.contains([21_294, 21_307], found.1) })
  assert list.length(found) == 2
    as "both objectives of the creature are checklists with the three spawns as targets"
  assert list.all(found, fn(found) {
    list.sort({ found.2 }.targets, fn(a, b) {
      int.compare(spawn_number(a), spawn_number(b))
    })
    == [SpawnId(29_338), SpawnId(29_339), SpawnId(29_340)]
  })
    as "each lists the three spawns of Creature2 73500 as its targets"
}

fn spawn_number(spawn: SpawnId) -> Int {
  let SpawnId(number) = spawn
  number
}

pub fn placed_targets_take_the_indexes_after_the_stored_ones_in_the_order_of_their_ids_test() -> Nil {
  use <- owned_test.run(10_000)
  // The three stored spawns of Creature2 73500 (29338 to 29340, objectives 21294 and 21307,
  // count 3) hold 0, 1 and 2. Two spawns the server placed for the same creature have ids
  // far above the stored ones (the first placed id is 1,000,000,000): the one with the lower
  // id takes 3 and the other 4, whichever order the candidates are given in, because the
  // client's mask needs the bits apart (0x140611680, opcode.0x361).
  let tables = fixture_tables.shared()
  let stored =
    spawns_of(tables:, creature: 73_500, numbers: [29_338, 29_339, 29_340])
  let first_placed = 1_000_000_000
  let placed =
    spawns_of(tables:, creature: 73_500, numbers: [
      first_placed + 7,
      first_placed + 3,
    ])
  let numbers = [
    29_338,
    29_339,
    29_340,
    first_placed + 3,
    first_placed + 7,
  ]
  list.each(
    [
      #("the placed spawns after the stored ones", list.append(stored, placed)),
      #("the placed spawns before the stored ones", list.append(placed, stored)),
      #("the placed spawns reversed", list.append(list.reverse(placed), stored)),
    ],
    fn(row) {
      let indexes =
        checklist_index.assign(
          tables:,
          candidates: row.1,
          counted: place_count.counted_groups(tables:),
        )
      assert indexes_of(indexes:, numbers:) == [0, 1, 2, 3, 4] as row.0
    },
  )
}

pub fn a_spawn_in_two_objectives_keeps_one_index_distinct_in_both_test() -> Nil {
  use <- owned_test.run(10_000)
  // Objective 21307 (quest 10523) counts the group 14425, which this test gives a second
  // member, Creature2 73422: then Creature2 73422's spawn 1 is a target of 21307 beside
  // the three spawns of 73500 and the spawn 5 of 73422, and of 21319 and 21378 beside
  // the spawn 5. One index per unit has to be apart from the other targets of all three.
  use tables <- fixture_tables.changed(table: "TargetGroup", id: 14_425, with: [
    #("data1", Integer(73_422)),
  ])
  let spawns =
    list.flatten([
      spawns_of(tables:, creature: 73_422, numbers: [1]),
      spawns_of(tables:, creature: 73_500, numbers: [2, 3, 4]),
      spawns_of(tables:, creature: 73_422, numbers: [5]),
    ])
  let indexes =
    checklist_index.assign(
      tables:,
      candidates: spawns,
      counted: place_count.counted_groups(tables:),
    )
  let checklists =
    checklist_index.checklists(
      tables:,
      candidates: spawns,
      counted: place_count.counted_groups(tables:),
    )
    |> quest_support.quest_checklists
  let of_quest = fn(quest_id) {
    let assert Ok(#(_, _, found)) =
      list.find(checklists, fn(found) { found.0 == quest_id })
      as "the quest's checklist is found"
    found
  }
  let distinct = fn(quest_id) {
    let targets = { of_quest(quest_id) }.targets
    let found =
      list.map(targets, fn(spawn) {
        index_of(indexes:, number: spawn_number(spawn))
      })
    #(list.length(targets), set.size(set.from_list(found)))
  }
  assert distinct(10_523) == #(5, 5)
    as "the five targets of 21307 (spawn 1 of 73422, 2, 3 and 4 of 73500 and spawn 5 of 73422) hold five indexes"
  assert distinct(10_525) == #(2, 2)
    as "the two spawns of 73422 that 21319 counts hold two indexes, whichever the other objective's targets hold"
  assert distinct(10_526) == #(2, 2) as "and so do the two that 21378 counts"
}

pub fn a_spawn_that_is_no_checklist_target_gets_index_0_test() -> Nil {
  use <- owned_test.run(10_000)
  // The Virtual Battle Beast (Creature2 73464) is the target of no checklist objective in
  // the fixture, so its spawn takes no bit even beside spawns that do: the client reads
  // the index 0 of a unit that no objective counts and offers nothing for it.
  let tables = fixture_tables.shared()
  let spawns =
    list.flatten([
      spawns_of(tables:, creature: 73_500, numbers: [29_338, 29_339, 29_340]),
      spawns_of(tables:, creature: 73_464, numbers: [1, 29_339_000]),
    ])
  let indexes =
    checklist_index.assign(
      tables:,
      candidates: spawns,
      counted: place_count.counted_groups(tables:),
    )
  assert indexes_of(indexes:, numbers: [1, 29_339_000]) == [0, 0]
    as "opcode.0x262: a spawn that no checklist counts has the index 0, before and after the targets in spawn order"
  assert indexes_of(indexes:, numbers: [29_338, 29_339, 29_340]) == [0, 1, 2]
    as "and it takes no index from the targets"
}

pub fn an_objective_with_more_than_32_targets_still_completes_on_distinct_targets_test() -> Nil {
  use <- owned_test.run(10_000)
  // Objective 21307 with its count at 32 and forty spawns of 73500: the mask has 32
  // bits (opcode.0x361), so each of its 32 bits is one of the targets' indexes and the
  // objective completes on 32 distinct targets, with the other eight sharing a bit.
  use tables <- fixture_tables.changed(
    table: "QuestObjective",
    id: 21_307,
    with: [#("count", Integer(32))],
  )
  let numbers = upto(40, from: 1)
  let spawns = spawns_of(tables:, creature: 73_500, numbers:)
  let indexes =
    checklist_index.assign(
      tables:,
      candidates: spawns,
      counted: place_count.counted_groups(tables:),
    )
  let found = indexes_of(indexes:, numbers:)
  assert set.from_list(found) == set.from_list(upto(31, from: 0))
    as "the forty spawns use every index from 0 to 31 and none above"
  assert list.take(found, 32) == upto(31, from: 0)
    as "the first 32 spawns hold 32 distinct indexes, in order"
}

pub fn a_spawn_in_an_objective_of_more_than_32_targets_and_a_small_one_takes_an_index_free_in_the_small_one_test() -> Nil {
  use <- owned_test.run(10_000)
  // Four objectives, from the fixture's four with their groups changed:
  // - 21294 and 21307 count the group 14425, Creature2 73500 and 73422: 33 spawns of
  //   73500 and one of 73422, 34 targets, more than the 32 bits of the mask.
  // - 21319 counts the group 14368, Creature2 73422 and 73464: that spawn of 73422 and 31
  //   of 73464, 32 targets.
  // - 21378 counts the new group 99001, Creature2 73465 and 73464: one spawn of 73465 and
  //   the same 31 of 73464, which makes them take 1 to 31 (the spawn of 73465 holds 0 in
  //   21378) and leaves 0 the only index free in 21319.
  // The client's mask needs the 32 targets of 21319 apart (0x140611680): the spawn of
  // 73422 must take 0, though the 33rd spawn of 73500 took 0 again in the big objective,
  // which makes 0 the most held index there.
  let rows =
    fixture_tables.rows()
    |> fixture_tables.add(
      table: "TargetGroup",
      copy_of: 14_368,
      id: 99_001,
      with: [#("data0", Integer(73_465)), #("data1", Integer(73_464))],
    )
    |> result.try(
      fixture_tables.change(_, table: "QuestObjective", id: 21_378, with: [
        #("data", Integer(99_001)),
      ]),
    )
    |> result.try(
      fixture_tables.change(_, table: "TargetGroup", id: 14_425, with: [
        #("data1", Integer(73_422)),
      ]),
    )
    |> result.try(
      fixture_tables.change(_, table: "TargetGroup", id: 14_368, with: [
        #("data1", Integer(73_464)),
      ]),
    )
  let assert Ok(rows) = rows as "the four objectives' groups are changed"
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  let shared = 100
  let spawns =
    list.flatten([
      spawns_of(tables:, creature: 73_465, numbers: [1]),
      spawns_of(tables:, creature: 73_464, numbers: upto(32, from: 2)),
      spawns_of(tables:, creature: 73_500, numbers: upto(65, from: 33)),
      spawns_of(tables:, creature: 73_422, numbers: [shared]),
    ])
  let indexes =
    checklist_index.assign(
      tables:,
      candidates: spawns,
      counted: place_count.counted_groups(tables:),
    )
  let checklists =
    checklist_index.checklists(
      tables:,
      candidates: spawns,
      counted: place_count.counted_groups(tables:),
    )
    |> quest_support.quest_checklists
  let of_objective = fn(objective_id) {
    let assert Ok(#(_, _, found)) =
      list.find(checklists, fn(found) { found.1 == objective_id })
      as "the objective is a checklist"
    found
  }
  assert list.length({ of_objective(21_294) }.targets) == 34
    as "21294 counts the 34 spawns of 73500 and 73422"
  assert list.length({ of_objective(21_319) }.targets) == 32
    as "21319 counts the 31 spawns of 73464 and the one of 73422"
  let held_in_21319 =
    list.map({ of_objective(21_319) }.targets, fn(spawn) {
      index_of(indexes:, number: spawn_number(spawn))
    })
  assert set.size(set.from_list(held_in_21319)) == 32
    as "the 32 targets of 21319 hold 32 distinct indexes, so the objective reaches its count in the client's mask"
  assert index_of(indexes:, number: shared) == 0
    as "the spawn of 73422 takes 0, the one index no other target of 21319 holds"
}

/// How many spawns each target creature gets in the whole-table test: as many as a
/// 32-bit mask has bits, the most an objective can count.
const spawns_each = 32

pub fn every_checklist_objective_in_a_quest_has_distinct_indexes_for_its_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The client's whole tables, with a creature of the Creature2 table first given one
  // spawn to find the creatures any checklist objective counts, then 32 spawns each. Each
  // type 14, 18 and 28 objective of a quest has at least min(count, 32) distinct indexes
  // among its targets, or is listed with its gap: no creature that it counts, or a
  // count above 32, which a 32-bit mask cannot reach (`opcode.0x361`).
  let tables = client_tables.shared()
  let units =
    creature2.all(tables)
    |> list.map(fn(row) {
      Unit(
        creature_id: creature2.id(row),
        faction_id: Faction2Id(row.faction_id),
        unit_race_id: creature2.unit_race_id(row),
        set_id: 0,
      )
    })
  let counted =
    list.map(units, fn(unit) {
      Candidate(spawn: SpawnId(unit.creature_id.value), world_id: 0, unit:)
    })
    |> fn(candidates) {
      checklist_index.checklists(
        tables:,
        candidates:,
        counted: place_count.counted_groups(tables:),
      )
    }
    |> list.flat_map(fn(checklist) { checklist.targets })
    |> list.map(spawn_number)
    |> set.from_list
  let candidates =
    list.filter(units, fn(unit) {
      set.contains(counted, unit.creature_id.value)
    })
    |> list.flat_map(fn(unit) {
      list.map(upto(spawns_each - 1, from: 0), fn(at) {
        Candidate(
          spawn: SpawnId(unit.creature_id.value * 100 + at),
          world_id: 0,
          unit:,
        )
      })
    })
  let indexes =
    checklist_index.assign(
      tables:,
      candidates:,
      counted: place_count.counted_groups(tables:),
    )
  let checklists =
    checklist_index.checklists(
      tables:,
      candidates:,
      counted: place_count.counted_groups(tables:),
    )
  let quests = quest_support.quest_checklists(checklists)
  // A saved quest mask is read by these indexes, so no quest target's index moves for the
  // path missions: the indexes of the quests' checklists alone are those of all of them.
  assert list.length(checklists) > list.length(quests)
    as "the path mission checklists are among them"
  let alone =
    checklist_index.indexes(checklists: list.map(quests, fn(found) { found.2 }))
    |> dict.to_list
  assert list.filter(alone, fn(found) {
      dict.get(indexes, found.0) != Ok(found.1)
    })
    == []
    as "no quest target's index moves"
  let outcomes =
    list.map(quests, fn(found) {
      let checklist = found.2
      let distinct =
        list.filter_map(checklist.targets, dict.get(indexes, _))
        |> set.from_list
        |> set.size
      let outcome = case
        checklist.targets,
        checklist.count > 32,
        distinct >= checklist.count
      {
        _, True, _ -> "count above 32"
        [], False, _ -> "no creature counted"
        _, False, True -> "distinct"
        _, False, False -> "shared"
      }
      #(found.1, outcome)
    })
  let of_outcome = fn(outcome) {
    list.filter_map(outcomes, fn(found) {
      case found.1 == outcome {
        True -> Ok(found.0)
        False -> Error(Nil)
      }
    })
    |> list.sort(int.compare)
  }
  // The twenty-five objectives that count no creature, by what leaves them none:
  // - 1915 and 3673: TargetGroup 310 and 738 (type 1) name Creature2 ids 5138, 8354, 8335
  //   and 8334, which the Creature2 table has no row for.
  // - 3801, 4061, 5316, 6080, 6095, 8559, 13114, 15778, 15952, 16571, 16572, 17804 and
  //   18154: data 0, no TargetGroup row.
  // - 6218, 6298, 8895, 11515 and 11516: TargetGroup 1615, 1611, 2787, 3665 and 3666 are
  //   of type 9, which reads the unit's race, class and third tagged value, so no unit
  //   the server holds is a member.
  // - 6989, 10392, 17898, 18020 and 18021: type 10 with data 18876, 30840, 56902, 56902 and
  //   56902, which no TargetGroup row has.
  assert of_outcome("no creature counted")
    == [
      1915, 3673, 3801, 4061, 5316, 6080, 6095, 6218, 6298, 6989, 8559, 8895,
      10_392, 11_515, 11_516, 13_114, 15_778, 15_952, 16_571, 16_572, 17_804,
      17_898, 18_020, 18_021, 18_154,
    ]
    as "the objectives that count no creature are the twenty-five listed above, and no others"
  let count_of = fn(outcome) { list.length(of_outcome(outcome)) }
  // Two of the distinct ones, 14042 and 14573, are type 10 with data 0, whose units are
  // their reward panes' (`place_count.counted_group`).
  assert #(
      count_of("distinct"),
      count_of("no creature counted"),
      count_of("count above 32"),
      count_of("shared"),
    )
    == #(444, 25, 2, 0)
    as "objectives by outcome: distinct, listed with no creature counted, listed with a count above 32 (7207 and 7355), sharing indexes"
}

/// The ids of the spawn rows of the bot measure's world data that are of the creature (the
/// file's columns are the spawn id, entity type and Creature2 id), in the file's order.
fn measure_spawns_of(creature creature: Int) -> List(Int) {
  let assert Ok(text) =
    simplifile.read("test/fixture/world_data_bot_measure/spawn.tsv")
    as "the measure's spawn fixture reads"
  string.split(text, "\n")
  |> list.filter_map(fn(line) {
    case string.split(line, "\t") {
      [id, _, creature_id, ..] ->
        case int.parse(id), int.parse(creature_id) {
          Ok(id), Ok(found) if found == creature -> Ok(id)
          _, _ -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

pub fn the_flares_and_huts_of_the_measure_worlds_hold_distinct_indexes_for_their_checklists_count_test() -> Nil {
  use <- owned_test.run(60_000)
  // The measure's world data holds 12 spawns of Creature2 26016, the Signal Flares that
  // TargetGroup 2766 lists (objective 10601, quest 6780 slot 1, count 5), and 9 of
  // Creature2 13623, the Skeech Huts of TargetGroup 1460 (objective 5052, quest 3886
  // slot 1, count 3). Its quest_checklist_index of the 12 flares is 0 for each, which
  // would leave a mask of one bit; the index the server tells (`assign`) is its own. The
  // client counts a mask of 32 bits and never counts an index of 32 or more
  // (`0x140611680`), so each objective needs as many distinct indexes in 0 to 31 as its
  // count.
  let tables = fixture_tables.shared()
  list.each(
    [
      #(26_016, 12, 6780, 1, "flares"),
      #(13_623, 9, 3886, 1, "huts"),
    ],
    fn(row) {
      let #(creature, spawns, quest, slot, name) = row
      let numbers = measure_spawns_of(creature:)
      assert list.length(numbers) == spawns
        as { "the world data holds " <> int.to_string(spawns) <> " " <> name }
      let indexes =
        checklist_index.assign(
          tables:,
          candidates: spawns_of(tables:, creature:, numbers:),
          counted: place_count.counted_groups(tables:),
        )
      let held = indexes_of(indexes:, numbers:)
      assert list.all(held, fn(index) { index >= 0 && index < 32 })
        as {
          "every index of the " <> name <> " is one the client's mask holds"
        }
      assert set.size(set.from_list(held)) == spawns
        as { "the " <> name <> " hold distinct indexes" }
      assert set.size(set.from_list(held))
        >= quest_support.objective_at(tables:, quest_id: quest, index: slot).count
        as { "the " <> name <> " reach the count of their objective" }
    },
  )
}

pub fn the_four_cannons_of_creature_11251_hold_distinct_checklist_indexes_for_objective_4489_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objective 4489 (quest 3487 slot 0) is a type 10 checklist of TargetGroup 1322, which is
  // Creature2 11251, count 4. The measure's world data holds four spawns of the creature; a
  // count of 4 needs four bits apart (0x140611680), and the world database's index is
  // dropped at import and worked out from the tables here.
  use tables <- quest_support.with_group(
    group: 1322,
    creature: 11_251,
    edits: [],
  )
  let numbers = measure_spawns_of(creature: 11_251)
  assert numbers == [18_039, 18_040, 18_041, 18_042]
    as "the measure's world data holds the four cannons"
  let spawns = spawns_of(tables:, creature: 11_251, numbers:)
  let indexes =
    checklist_index.assign(
      tables:,
      candidates: spawns,
      counted: place_count.counted_groups(tables:),
    )
  assert indexes_of(indexes:, numbers:) == [0, 1, 2, 3]
    as "each cannon takes the lowest index no other target of objective 4489 holds, in spawn order"
  assert quest_support.objective_at(tables:, quest_id: 3487, index: 0).count
    == 4
    as "the count of objective 4489 is the four bits"
  let found =
    checklist_index.checklists(
      tables:,
      candidates: spawns,
      counted: place_count.counted_groups(tables:),
    )
    |> quest_support.quest_checklists
    |> list.filter(fn(found) { found.1 == 4489 })
  assert list.map(found, fn(found) {
      list.sort({ found.2 }.targets, fn(a, b) {
        int.compare(spawn_number(a), spawn_number(b))
      })
    })
    == [[SpawnId(18_039), SpawnId(18_040), SpawnId(18_041), SpawnId(18_042)]]
    as "objective 4489 is a checklist whose targets are the four cannons"
}

pub fn the_targets_of_an_event_checklist_hold_distinct_indexes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Infestation's objectives 228 (the three vents of TargetGroup 2324, Creature2 22493) and
  // 1007 (six of the breaches of TargetGroup 4516, Creature2 36844) are type 4, so the
  // client reads their count as a mask of the units' indexes (0x1405f5860, 0x14007b2d0).
  let tables = client_tables.shared()
  let in_world = fn(world_id, creature, numbers) {
    list.map(numbers, fn(number) {
      Candidate(..spawn_of(tables:, creature:, number:), world_id:)
    })
  }
  let vents = in_world(1232, 22_493, [1, 2, 3])
  let breaches = in_world(1232, 36_844, [11, 12, 13, 14, 15, 16, 17, 18, 19])
  // A vent of another world is no target of Infestation's event.
  let elsewhere = in_world(51, 22_493, [4])
  let candidates = list.flatten([vents, breaches, elsewhere])
  let indexes =
    checklist_index.assign(
      tables:,
      candidates:,
      counted: place_count.counted_groups(tables:),
    )
  assert indexes_of(indexes:, numbers: [1, 2, 3]) == [0, 1, 2]
  assert indexes_of(indexes:, numbers: [11, 12, 13, 14, 15, 16, 17, 18, 19])
    == [0, 1, 2, 3, 4, 5, 6, 7, 8]
  assert indexes_of(indexes:, numbers: [4]) == [0]

  // The event's run takes its indexes after the quests' and the paths', so none of theirs
  // moves: a creature of every Creature2 row stands in Infestation's world.
  let everyone =
    creature2.all(tables)
    |> list.map(fn(row) {
      Candidate(
        spawn: SpawnId(row.id),
        world_id: 1232,
        unit: Unit(
          creature_id: creature2.id(row),
          faction_id: Faction2Id(row.faction_id),
          unit_race_id: creature2.unit_race_id(row),
          set_id: 0,
        ),
      )
    })
  let checklists =
    checklist_index.checklists(
      tables:,
      candidates: everyone,
      counted: place_count.counted_groups(tables:),
    )
  let others =
    list.filter(checklists, fn(checklist) {
      case checklist.counter {
        checklist_index.EventCounter(..) -> False
        checklist_index.QuestCounter(..)
        | checklist_index.PathMissionCounter(..) -> True
      }
    })
  let events =
    list.filter_map(checklists, fn(checklist) {
      case checklist.counter {
        checklist_index.EventCounter(objective_id:) -> Ok(objective_id)
        checklist_index.QuestCounter(..)
        | checklist_index.PathMissionCounter(..) -> Error(Nil)
      }
    })
  assert list.filter([228, 461, 1007, 4454, 4455, 4635], fn(goal) {
      !list.contains(events, goal)
    })
    == []
    as "type 4 goals the server runs: Infestation's two, Kel Voreth's Forges, Fragment Zero's two recordings and its panels"
  let alone = checklist_index.indexes(checklists: others)
  let together = checklist_index.indexes(checklists:)
  assert list.filter(dict.to_list(alone), fn(found) {
      dict.get(together, found.0) != Ok(found.1)
    })
    == []
}

pub fn members_of_a_set_goal_get_a_checklist_index_each_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objective 8895 (quest 5853 slot 1) is a type 18 checklist of TargetGroup 2787, a type 9
  // group of the set word 25575, count 3 [client]; its text names Creature2 34846. Three
  // stands of it need three bits apart (0x140611680), so the units the indexes are worked
  // out over carry the creature's set.
  let tables = fixture_tables.shared()
  let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(34_846))
    as "the fixture holds the chanter"
  let sets = creature_set.Sets(by_creature: dict.from_list([#(34_846, 25_575)]))
  let candidates =
    list.map([1, 2, 3], fn(number) {
      spawn.checklist_candidate(
        spawn_id: SpawnId(number),
        world_id: 51,
        creature:,
        faction_id: creature.faction_id,
        sets:,
      )
    })
  let indexes =
    checklist_index.assign(
      tables:,
      candidates:,
      counted: place_count.counted_groups(tables:),
    )
  assert indexes_of(indexes:, numbers: [1, 2, 3]) == [0, 1, 2]
    as "each chanter takes an index of its own"
}
