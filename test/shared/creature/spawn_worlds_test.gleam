//// The selection of the spawn rows one world at a time (`spawn.plan_routed`,
//// `spawn.judge_world`), against the selection of every row at once
//// (`spawn.select_routed`), which stays the oracle. Expected values come from
//// these places.
//// - The single pass: every value a world's selection holds is the value the single
////   pass gives for the same rows. The server's start judges the worlds one at a time
////   so that no more than one world's spawns are held at once (measured on the play
////   data: all rows judged in one process peaked at 3.05 GiB of footprint).
//// - `checklist_index.assign` (genesis_prime/data/world/checklist_index): the checklist
////   index of a spawn is assigned over the spawns of every world, in spawn-id order
////   (`opcode.0x262`: the unit's index is one signed byte, the same for every player;
////   `0x140611680`: the client's mask has 32 bits). Creature2 73500 is the target of the
////   fixture's objectives 21294 and 21307 (TargetGroup 14425, count 3).
//// - The combat values of the spawns of one creature, level, display and faction are the
////   same in every world, though each world works them out again: a dictionary carried
////   from world to world was measured on the play data at 310 MiB flat, copied by every
////   collection of the loading process, and made the judging take twice as long.
//// - Memory: the most live words of a process that judges the rows, against those of one
////   that judges them the other way (`support/live_words`), so no number of words is held.

import genesis_prime/data/content/refusal
import genesis_prime/data/table/id.{type Creature2Id, Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_kind.{type Kinds}
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/spawn.{type Row, type Selection, Row}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set.{type Set}
import gleam/string
import shared/combat/rating_support
import shared/creature/spawn_support
import support/character_tables
import support/fixture_tables
import support/live_words
import support/planted_table.{Integer}
import tools/owned_test

/// The worlds of the tests: Warfare Woods' world, Eastern's and Western's, rows of the
/// client's World table.
const worlds = [3460, 51, 22]

/// A Virtual Battle Beast row of the world.
fn beast(number number: Int, world world: Int) -> Row {
  Row(..spawn_support.beast_row(number:), world_id: world)
}

/// A row of Creature2 `creature_id` with the first display of its group, in the world, in
/// faction 1441 (the Virtual Battle Beast's): the faction of 73500 and 73422 is 219,
/// Friendly to both player factions, and a creature of it with no quest is left out
/// (`spawn.left_out_of`, `FriendlyToBoth`), so it would hold no index.
fn creature(
  tables tables: table_store.Tables,
  number number: Int,
  creature_id creature_id: Int,
  world world: Int,
) -> Row {
  Row(
    ..spawn_support.creature_row_of(tables:, number:, creature_id:),
    world_id: world,
    faction_id: 1441,
    base_faction_id: 1441,
  )
}

/// The single pass over the rows: every row judged in one fold.
fn single_pass(
  tables tables: table_store.Tables,
  kinds kinds: Kinds,
  vendor_creatures vendor_creatures: Set(Creature2Id),
  rows rows: List(Row),
) -> Selection {
  spawn.select_routed(
    rows:,
    tables:,
    kills: set.new(),
    formulas: rating_support.formulas(),
    kinds:,
    factions: creature_faction.none(),
    sets: creature_set.none(),
    standing_creatures: set.new(),
    vendor_creatures:,
    bound_of: spawn.no_bound,
    grounds: dict.new(),
  )
}

/// The selection the worlds' judgings make together, each world judged on its own.
fn world_by_world(
  tables tables: table_store.Tables,
  kinds kinds: Kinds,
  vendor_creatures vendor_creatures: Set(Creature2Id),
  rows rows: List(Row),
) -> Selection {
  let plan =
    spawn.plan_routed(
      rows:,
      tables:,
      kills: set.new(),
      formulas: rating_support.formulas(),
      kinds:,
      factions: creature_faction.none(),
      sets: creature_set.none(),
      standing_creatures: set.new(),
      vendor_creatures:,
      bound_of: spawn.no_bound,
      grounds: dict.new(),
    )
  let judged =
    list.map(spawn.world_ids(plan:), fn(world_id) {
      spawn.judge_world(plan:, world_id:)
    })
  spawn.Selection(
    worlds: list.filter_map(judged, fn(found) {
      option.map(found.spawns, fn(spawns) { #(found.world_id, spawns) })
      |> option.to_result(Nil)
    })
      |> dict.from_list,
    refusals: list.append(
      spawn.planned_refusals(plan:),
      list.flat_map(judged, fn(found) { found.refusals }),
    ),
    out_of_range_levels: list.flat_map(judged, fn(found) {
      found.out_of_range_levels
    }),
    coverage: list.filter_map(judged, fn(found) {
      option.to_result(found.coverage, Nil)
    }),
    visibility: list.filter_map(judged, fn(found) {
      case found.visibility {
        [] -> Error(Nil)
        loaded -> Ok(#(found.world_id, loaded))
      }
    })
      |> dict.from_list,
  )
}

/// The refusals by the row they name, so two lists of the same refusals in another
/// order are equal.
fn refused(selection selection: Selection) -> List(String) {
  list.map(selection.refusals, refusal.describe)
  |> list.sort(by: string.compare)
}

/// The numbers from `first` to `last`, both included.
fn numbers(first: Int, last: Int) -> List(Int) {
  int.range(from: first, to: last + 1, with: [], run: fn(so_far, number) {
    [number, ..so_far]
  })
  |> list.reverse
}

/// The ids of the spawns that started, in the order the numbers go, with the checklist
/// index of each.
fn indexes_of(selection selection: Selection) -> List(#(Int, Int)) {
  dict.values(selection.worlds)
  |> list.flat_map(fn(world) { dict.values(world.by_id) })
  |> list.map(fn(found) {
    let SpawnId(number) = found.id
    #(number, found.checklist_index)
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// The ids of the spawns that started, in each world.
fn started_in(
  selection selection: Selection,
  world world: Int,
) -> List(SpawnId) {
  case dict.get(selection.worlds, world) {
    Ok(spawns) -> dict.keys(spawns.by_id)
    Error(Nil) -> []
  }
}

pub fn a_selection_by_world_equals_the_single_pass_on_three_worlds_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 73464's visibility prerequisite is changed to 41803, a Prerequisite row of
  // the fixture, so each world's started spawns and sent objects name one.
  use tables <- fixture_tables.changed(table: "Creature2", id: 73_464, with: [
    #("prerequisiteIdVisibility", Integer(41_803)),
  ])
  let tables = character_tables.content_over(tables:)
  let rows = [
    beast(1, 3460),
    beast(2, 3460),
    // A static object (entity type 10), sent whatever its creature.
    Row(..beast(3, 3460), entity_type: 10),
    beast(4, 51),
    // A captured health of 0, a creature just killed: it starts, at full.
    Row(..beast(5, 51), health: Some(0.0)),
    beast(6, 22),
    // An entity type the load only counts.
    Row(..beast(7, 22), entity_type: 7),
    // Level 99 is outside the creature's range: started, and listed.
    Row(..beast(8, 22), level: Some(99.0)),
  ]
  let single =
    single_pass(
      tables:,
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      rows:,
    )
  assert single.refusals == [] as "every row passes the checks"
  assert list.map(worlds, fn(world) { list.length(started_in(single, world)) })
    == [2, 2, 2]
    as "spawns start in each of the three worlds"
  assert list.length(single.coverage) == 3
    && list.length(single.out_of_range_levels) == 1
    && dict.size(single.visibility) == 3
    as "each world has a coverage and a visibility index, and one level is out of range"
  let by_world =
    world_by_world(
      tables:,
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      rows:,
    )
  assert by_world.worlds == single.worlds
    as "each world's term is the single pass's, with an empty term for every other world of the World table"
  assert refused(by_world) == refused(single) as "the same refusals"
  assert by_world.out_of_range_levels == single.out_of_range_levels
    as "the same spawns out of range"
  assert by_world.coverage == single.coverage
    as "the same coverage of each world"
  assert by_world.visibility == single.visibility
    as "the same loaded prerequisites of each world"
}

pub fn a_checklist_objectives_targets_in_three_worlds_hold_distinct_indexes_in_spawn_order_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objectives 21294 and 21307 count Creature2 73500, count 3: four spawns of it in
  // three worlds, numbered across the worlds (10 and 12 in 51, 11 in 3460, 13 in 22),
  // take 0, 1, 2 and 3 in the order of their numbers, as one pass over all of them does,
  // and the world judged last does not start again at 0.
  let tables = character_tables.content_tables()
  let rows = [
    creature(tables:, number: 10, creature_id: 73_500, world: 51),
    creature(tables:, number: 11, creature_id: 73_500, world: 3460),
    creature(tables:, number: 12, creature_id: 73_500, world: 51),
    creature(tables:, number: 13, creature_id: 73_500, world: 22),
  ]
  let single =
    single_pass(
      tables:,
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      rows:,
    )
  assert indexes_of(single) == [#(10, 0), #(11, 1), #(12, 2), #(13, 3)]
    as "the single pass: distinct indexes in spawn order"
  let by_world =
    world_by_world(
      tables:,
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      rows:,
    )
  assert indexes_of(by_world) == indexes_of(single)
    as "the world-by-world selection gives the same indexes: world 22, judged first, does not take 0 for its spawn 13"
  assert by_world.worlds == single.worlds as "and the same terms"
}

pub fn an_objective_of_more_than_32_targets_split_across_worlds_takes_the_single_passs_indexes_test() -> Nil {
  use <- owned_test.run(60_000)
  // Objective 21307 with its count at 32 and forty spawns of 73500 (as
  // test/data/world/checklist_index_test.gleam's one-world case), spread over three worlds by their numbers:
  // the objective has more targets than the mask has bits, and the eight spawns after
  // the first 32 take an index that is "none free", chosen from the objective's total
  // count, which every world's judging has to know.
  use tables <- fixture_tables.changed(
    table: "QuestObjective",
    id: 21_307,
    with: [#("count", Integer(32))],
  )
  let tables = character_tables.content_over(tables:)
  let rows =
    numbers(1, 40)
    |> list.map(fn(number) {
      creature(tables:, number:, creature_id: 73_500, world: case number % 3 {
        0 -> 3460
        1 -> 51
        _ -> 22
      })
    })
  let single =
    single_pass(
      tables:,
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      rows:,
    )
  let found = list.map(indexes_of(single), fn(entry) { entry.1 })
  assert set.from_list(found) == set.from_list(numbers(0, 31))
    as "the single pass: the forty spawns use every index from 0 to 31 and none above"
  assert list.take(found, 32) == numbers(0, 31)
    as "the first 32 hold 32 distinct indexes"
  let by_world =
    world_by_world(
      tables:,
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      rows:,
    )
  assert indexes_of(by_world) == indexes_of(single)
    as "each of the forty takes the index the single pass gives it, the last eight included"
}

pub fn a_creature_that_sells_starts_though_it_is_friendly_to_both_factions_test() -> Nil {
  use <- owned_test.run(60_000)
  // Faction 219 is level 10 to the parent of both player factions (Faction2Relationship 726),
  // so no player may attack a creature of it: the faction of the Protostar vendbots (Creature2
  // 35997, 36130, 36131 and 36133). With no quest and no objective link such a creature is left
  // out, unless a stored vendor row makes it sell: then it starts, in both passes, with a
  // checklist index of its own.
  let tables = character_tables.content_tables()
  let friendly = fn(number, world) {
    Row(
      ..creature(tables:, number:, creature_id: 73_500, world:),
      faction_id: 219,
      base_faction_id: 219,
    )
  }
  let rows = [friendly(10, 51), friendly(11, 3460)]
  let kinds = spawn_support.kinds()
  let silent = single_pass(tables:, kinds:, vendor_creatures: set.new(), rows:)
  assert indexes_of(silent) == []
    as "a creature friendly to both that sells nothing does not start"
  let vendor_creatures = set.from_list([Creature2Id(73_500)])
  let single = single_pass(tables:, kinds:, vendor_creatures:, rows:)
  assert indexes_of(single) == [#(10, 0), #(11, 1)]
    as "the same creature starts when it sells"
  let by_world = world_by_world(tables:, kinds:, vendor_creatures:, rows:)
  assert indexes_of(by_world) == indexes_of(single)
    as "and the world-by-world selection starts it with the same indexes"
  assert by_world.worlds == single.worlds as "and the same terms"
}

pub fn spawns_of_one_creature_in_two_worlds_hold_equal_combat_values_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Virtual Battle Beast at level 1 with display 26565 and faction 1441 in two
  // worlds: each world works the values out on its own, as the single pass does, so the
  // two spawns hold the same values.
  let tables = character_tables.content_tables()
  let rows = [beast(1, 51), beast(2, 3460)]
  let by_world =
    world_by_world(
      tables:,
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      rows:,
    )
  let single =
    single_pass(
      tables:,
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      rows:,
    )
  let spawn_in = fn(selection: Selection, world, number) {
    let assert Ok(spawns) = dict.get(selection.worlds, world)
      as "the world has spawns"
    let assert Ok(found) = dict.get(spawns.by_id, SpawnId(number))
      as "the beast starts"
    found
  }
  let first = spawn_in(by_world, 51, 1)
  let second = spawn_in(by_world, 3460, 2)
  assert first.combat == second.combat
    && first.context == second.context
    && first.bases == second.bases
    as "the same creature, level, display and faction give equal values in two worlds"
  assert first.combat == spawn_in(single, 51, 1).combat
    && second.context == spawn_in(single, 3460, 2).context
    as "and the single pass's values"
}

pub fn refusals_in_worlds_one_and_three_are_both_listed_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spawn 1, a beast of World 3460, whose kind's attack names a Spell4 row that does not
  // exist: refused where its combat is worked out, in its world's judging. Spawn 2, a
  // creature of 51, passes. Spawn 3, of World 22, names a display that is not in its
  // creature's group: refused by the checks that run before any world is judged. Both
  // refusals are listed, so the start names every bad row at once.
  let tables = character_tables.content_tables()
  let kinds =
    spawn_support.kinds_with_autos(creature_id: 73_464, spell4_ids: [
      999_999_999,
    ])
  let rows = [
    beast(1, 3460),
    creature(tables:, number: 2, creature_id: 73_500, world: 51),
    Row(
      ..creature(tables:, number: 3, creature_id: 73_500, world: 22),
      display_info_id: 1,
    ),
  ]
  let single = single_pass(tables:, kinds:, vendor_creatures: set.new(), rows:)
  assert list.length(single.refusals) == 2
    as "the single pass refuses spawns 1 and 3"
  let by_world =
    world_by_world(tables:, kinds:, vendor_creatures: set.new(), rows:)
  assert refused(by_world) == refused(single)
    as "the world-by-world selection lists both, whichever judging finds each"
  assert list.length(by_world.refusals) == 2 as "each once"
}

/// How many worlds the memory test judges, and how many rows each has: enough worlds that
/// one world's data is little beside all of it.
const memory_worlds = 9

const rows_each = 2000

/// The rows of the memory test, made in the process that judges them: a value passed
/// to it would be copied onto its heap and counted.
fn generated_rows() -> List(Row) {
  character_tables.content_worlds()
  |> list.take(memory_worlds)
  |> list.flat_map(fn(world) {
    list.map(numbers(1, rows_each), fn(number) {
      beast(world * 10_000 + number, world)
    })
  })
}

/// How many spawns the worlds' judgings start, each world's term dropped before the next
/// is judged.
fn started_by_world() -> Int {
  let tables = character_tables.content_tables()
  let plan =
    spawn.plan_routed(
      rows: generated_rows(),
      tables:,
      kills: set.new(),
      formulas: rating_support.formulas(),
      kinds: spawn_support.kinds(),
      factions: creature_faction.none(),
      sets: creature_set.none(),
      standing_creatures: set.new(),
      vendor_creatures: set.new(),
      bound_of: spawn.no_bound,
      grounds: dict.new(),
    )
  list.fold(spawn.world_ids(plan:), 0, fn(count, world_id) {
    let found = live_words.held(spawn.judge_world(plan:, world_id:))
    count
    + list.length(
      option.values([found.spawns])
      |> list.flat_map(fn(spawns) { dict.keys(spawns.by_id) }),
    )
  })
}

/// How many spawns the single pass starts of the same rows, all held at once.
fn started_at_once() -> Int {
  let rows = generated_rows()
  let selection =
    single_pass(
      tables: character_tables.content_tables(),
      kinds: spawn_support.kinds(),
      vendor_creatures: set.new(),
      rows:,
    )
  // The rows are held with the spawns, as the plan holds them beside each world's.
  let #(_rows, selection) = live_words.held(#(rows, selection))
  list.fold(dict.values(selection.worlds), 0, fn(count, spawns) {
    count + dict.size(spawns.by_id)
  })
}

pub fn judging_the_worlds_one_at_a_time_holds_less_than_judging_all_rows_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // 18,000 rows in nine worlds. Judged one world at a time the process holds the rows, the
  // plan and one world's data, 0.68 million words at most; judged at once it holds the rows and
  // every world's data, 1.26 million, 1.85 times as much. With every world's judging kept, the
  // fault this guards against, the first is 0.86 million and the ratio 1.46 (tried by hand).
  // The 1.65 asked for lies midway, a guess of this project. On the
  // play data the same direction is measured by hand (world 51 alone held 575 MiB of main
  // heap at its judged mark against 991 MiB for all rows).
  //
  // The one-time builds the judging reads come first: one that ran inside a measured
  // process would be counted on its heap.
  let _tables = character_tables.content_tables()
  let _formulas = rating_support.formulas()
  let _kinds = spawn_support.kinds()
  let #(by_world, held_by_world) = live_words.most(body: started_by_world)
  let #(at_once, held_at_once) = live_words.most(body: started_at_once)
  assert #(by_world, at_once)
    == #(memory_worlds * rows_each, memory_worlds * rows_each)
    as "both start every row"
  assert held_at_once * 100 >= held_by_world * 165
    as {
      "judged one world at a time the process holds one world's data and not all nine: "
      <> int.to_string(held_by_world)
      <> " live words at most, against "
      <> int.to_string(held_at_once)
      <> " judged at once"
    }
}
