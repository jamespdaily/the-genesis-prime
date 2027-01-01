//// The arrival_objective content table (migration 0038,
//// `genesis_prime/root/content/objective_set`) and the load's check of its rows
//// (`genesis_prime/character/quest/arrival_objective`): the visible scripted objectives whose text
//// asks only to reach a place. Expected values come from these places.
//// - A row must be a place a position can complete: a visible, required type 5 objective
////   (`QuestObjective.type.5`, `QuestObjective.flags`) that no creature links
////   (`objective_link.is_linked`), with a marker whose WorldLocation2 row exists
////   (`0x140485fa0` tests a position against that row), that no spell effect or item names
////   (`Spell4Effects.effectType.42`, `0x140398cc0`).
//// - The fixture's rows: objective 4770 (quest 3667, type 5, flags 0x10, marker
////   WorldLocation2 7778) is a place; 4849 (quest 3769) is named by Spell4Effects 89873;
////   6589 (quest 4748) by Item2 12448; 9659 (quest 6296, type 12) is linked by Creature2
////   27768; 16132 (quest 6296, flags 8) is hidden; 1962 (quest 1859, no marker) is a script
////   with no marker.
//// - Migrations 0038, 0043 and 0064: 42, 8 and 22 rows, each a `server_choice`. The 22 of 0064
////   are scripted steps whose text asks to be at a place, or to use or watch something there,
////   and that the click table does not take (`click_objective`): the player's position at the
////   marker (`0x140485fa0`) shows them done. Two of them, 15723 and 15737, name a transport
////   officer the client offers a click on; the server builds no spell for that click.

import envoy
import genesis_prime/character/quest/arrival_objective
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/place_objective
import genesis_prime/data/content/refusal.{type Refusal, RowId}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{QuestObjectiveId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/root/content/objective_set
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/spell/activate
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string
import support/character_tables
import support/client_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/fixture_tables
import support/place_support
import support/quest_support
import tools/owned_test
import unitest

/// The objective of quest 3667 the fixture holds as a place.
const tower = 4770

pub fn a_row_naming_a_visible_marked_unlinked_script_is_a_place_test() -> Nil {
  use <- owned_test.run(60_000)
  assert arrival_objective.select(
      ids: [tower],
      tables: character_tables.shared(),
    )
    == Ok(set.from_list([tower]))
    as "QuestObjective 4770 is type 5, visible, required, marked at an existing row, linked by no creature and named by no cast"
}

pub fn the_load_refuses_a_row_that_is_not_a_visible_marked_unlinked_script_test() -> Nil {
  use <- owned_test.run(60_000)
  // 4849 is marked and visible, and Spell4Effects 89873 advances it by a cast.
  assert_refused(
    edits: [],
    objective: 4849,
    saying: "a spell effect or an item names it",
  )
  // 6589 is named by an item only.
  assert_refused(
    edits: [],
    objective: 6589,
    saying: "a spell effect or an item names it",
  )
  // 1962 has no marker.
  assert_refused(
    edits: [],
    objective: 1962,
    saying: "none of its worldLocationsIdIndicator markers names a WorldLocation2 row",
  )
  // The Tower's objective with a marker naming no row.
  assert_refused(
    edits: [
      #(tower, "worldLocationsIdIndicator00", 4_000_000),
    ],
    objective: tower,
    saying: "none of its worldLocationsIdIndicator markers names a WorldLocation2 row",
  )
  // 9659 is type 12 and linked.
  assert_refused(
    edits: [],
    objective: 9659,
    saying: "not 5 (a scripted objective)",
  )
  // 16132 has flag 8.
  assert_refused(edits: [], objective: 16_132, saying: "flag 0x8 hides it")
  // The Tower's objective made optional with flag 0x20.
  assert_refused(
    edits: [#(tower, "flags", 0x20)],
    objective: tower,
    saying: "flag 0x20 makes it optional",
  )
  // 9659 made a marked visible script keeps the creature that links it.
  assert_refused(
    edits: [
      #(9659, "type", 5),
      #(9659, "flags", 0),
      #(9659, "worldLocationsIdIndicator00", 21_383),
    ],
    objective: 9659,
    saying: "a creature links it",
  )
  // A copy of the Tower's objective that no quest lists, and one the table lacks.
  use tables <- fixture_tables.added(
    table: "QuestObjective",
    copy_of: tower,
    id: 99_001,
    with: [],
  )
  let assert Error([refusal]) = arrival_objective.select(ids: [99_001], tables:)
    as "one refusal: the copy lists in no quest"
  assert refusal.row == RowId(99_001)
  assert string.contains(refusal.rule, "no Quest2 row lists the objective")
  let assert Error([missing]) =
    arrival_objective.select(
      ids: [4_000_000],
      tables: character_tables.shared(),
    )
    as "one refusal: the table lacks the row"
  assert string.contains(missing.rule, "QuestObjective table has no row")
}

pub fn the_load_names_every_refused_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Error(refusals) =
    arrival_objective.select(
      ids: [4_000_000, tower, 4849],
      tables: character_tables.shared(),
    )
    as "two rows are refused"
  assert list.map(refusals, fn(refusal: Refusal) { refusal.row })
    == [RowId(4_000_000), RowId(4849)]
    as "the sound row passes and each other row is named"
}

/// The one refusal the objective gets over the tables with these QuestObjective cells
/// edited, and that its rule says this.
fn assert_refused(
  edits edits: List(#(Int, String, Int)),
  objective objective_id: Int,
  saying saying: String,
) -> Nil {
  use tables <- quest_support.with_objectives(edits:)
  let assert Error([refusal]) =
    arrival_objective.select(ids: [objective_id], tables:)
    as "one refusal for the objective"
  assert refusal.row == RowId(objective_id)
  assert string.contains(refusal.rule, saying)
    as { "the rule says: " <> saying <> "; it said: " <> refusal.rule }
}

pub fn the_arrival_table_refuses_bad_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  list.each(
    [
      #(
        "insert into arrival_objective (objective_id, source) values (1, 'nobody')",
        "arrival_objective_source_is_a_content_source",
      ),
      #(
        "insert into arrival_objective (objective_id, source) values (4770, 'server_choice')",
        "arrival_objective_pkey",
      ),
      #(
        "insert into arrival_objective (objective_id, source) values (0, 'server_choice')",
        "arrival_objective_id_is_positive",
      ),
      #(
        "insert into arrival_objective (objective_id, source, source_row) values (1, 'server_choice', 5)",
        "arrival_objective_world_database_row_has_a_source_row",
      ),
    ],
    fn(bad) {
      let assert Error(failed) =
        database_support.psql(
          with: database_support.settings(),
          database:,
          arguments: ["-c", bad.0],
        )
        as "the database refuses the row"
      assert string.contains(failed.output, bad.1)
        as "the refusal names its constraint"
    },
  )
}

pub fn the_arrival_migrations_seed_72_server_choice_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    objective_set.rows(db: content_support.connect(database:))
    as "the query ran"
  assert list.length(objective_set.ids(rows:, table: arrival_objective.table))
    == 72
    as "migration 0038 seeds 42 rows, migration 0043 adds 8 and migration 0064 adds 22"
  assert content_support.count(
      database:,
      sql: "select count(*) from arrival_objective where source = 'server_choice' and source_row is null",
    )
    == 72
    as "each row is the server's choice"
}

/// The QuestObjective ids migration 0064 adds: scripted steps (type 5), each visible, required,
/// marked and linked by no creature, whose text asks to be at a place, or to use or watch
/// something there.
const step_1_ids = [
  6159, 7551, 7915, 8328, 8419, 8968, 9209, 9998, 10_314, 11_553, 15_723, 15_737,
  16_430, 16_434, 16_461, 16_568, 16_582, 16_583, 16_584, 18_908, 18_910, 18_911,
]

/// The rows of `step_1_ids` that share a marker with an objective before them in their quest.
/// Their flag 2 keeps each closed behind that objective (`0x140553790`), so each completes once
/// the earlier one is done, if the player still stands at the marker.
const step_1_rows_sharing_a_marker = [
  7551, 7915, 8328, 8968, 9998, 10_314, 11_553, 16_568,
]

pub fn every_row_of_the_arrival_table_passes_the_load_check_over_the_client_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let ids =
    content_support.objective_ids(table: arrival_objective.table)
    |> set.to_list
    |> list.sort(int.compare)
  assert list.length(ids) == 72
    as "the table holds the 72 rows of migrations 0038, 0043 and 0064"
  assert arrival_objective.select(ids:, tables: client_tables.shared())
    == Ok(set.from_list(ids))
    as "each row is a visible, required, marked script that no creature links and no spell effect or item names, over the client's own rows"
}

pub fn every_new_arrival_row_but_the_two_transport_officers_has_no_creature_the_client_offers_a_click_on_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let arrivals = content_support.objective_ids(table: arrival_objective.table)
  assert list.filter(step_1_ids, fn(id) { !set.contains(arrivals, id) }) == []
    as "migration 0064's 22 objectives are rows of the arrival table"
  // The client sends a click for a creature with an activate spell or an Interact flag
  // (`activate.offers_click`); a pane with one is a step a click can complete.
  let offered =
    list.filter(step_1_ids, fn(id) {
      let assert Ok(row) =
        quest_objective.get(tables:, id: QuestObjectiveId(id))
        as "the objective is a row of the client's table"
      quest_support.pane_creatures(
        tables:,
        pane: row.target_group_id_reward_pane,
      )
      |> list.any(fn(creature) { activate.offers_click(row: creature) })
    })
  assert offered == [15_723, 15_737]
    as "only the rows of the transport officer Creature2 45780 (quests 8768 and 8767) have a creature the client offers a click on: its transport spell is one the server does not build, so the arrival completes the step without the trip"
  let taken =
    list.filter(step_1_ids, fn(id) {
      result.is_ok(click_objective.select(ids: [id], tables:))
    })
  assert taken == []
    as "the click table takes none of the 22, so no objective has two completing rules"
}

pub fn the_new_arrival_rows_that_share_a_marker_with_an_earlier_objective_are_the_eight_the_migration_names_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let sharing =
    list.filter_map(
      listed_rows(tables:, ids: set.from_list(step_1_ids)),
      fn(row) {
        let #(objective_id, quest_id) = row
        let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
          as "the quest of a row is a quest of the tables"
        let markers_of = fn(id) {
          let assert Ok(objective_row) =
            quest_objective.get(tables:, id: QuestObjectiveId(id))
            as "an objective of the quest is a row of the table"
          quest_row.marker_ids(objective: objective_row)
        }
        let own = markers_of(objective_id)
        let before =
          list.take_while(quest.objectives, fn(objective) {
            objective.objective_id != objective_id
          })
        case
          list.any(before, fn(objective) {
            list.any(markers_of(objective.objective_id), fn(marker) {
              list.contains(own, marker)
            })
          })
        {
          True -> Ok(objective_id)
          False -> Error(Nil)
        }
      },
    )
    |> list.sort(int.compare)
  assert sharing == step_1_rows_sharing_a_marker
    as "the migration's header lists the rows that share a marker with an earlier objective of their quest"
  list.each(sharing, fn(objective_id) {
    let assert Ok(row) =
      quest_objective.get(tables:, id: QuestObjectiveId(objective_id))
      as "the objective is a row of the table"
    assert int.bitwise_and(row.flags, 2) == 2
      as {
        "objective "
        <> int.to_string(objective_id)
        <> " is closed behind the one before it (flag 2)"
      }
  })
}

pub fn no_arrival_row_marker_holds_a_spawn_of_its_quests_giver_test() -> Nil {
  // deadline: the world database is imported and every stored spawn is read back once
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  let tables = client_tables.shared()
  let ids = content_support.objective_ids(table: arrival_objective.table)
  let rows = listed_rows(tables:, ids:)
  assert list.length(rows) == 72
    as "each of the 72 rows is listed by one quest, and the load gives each a marker row"
  let givers = givers_by_quest(tables:)
  let spawned =
    list.group(collect.stored_by_the_world_database(), fn(row) {
      row.creature_id
    })
  // A spawn inside the marker would complete the row at accept, as the stand-in does today
  // (`0x140485fa0`: horizontal distance within the radius, height within the limit).
  let inside =
    list.flat_map(rows, fn(row) {
      let #(objective_id, quest_id) = row
      dict.get(givers, quest_id)
      |> result.unwrap(set.new())
      |> set.to_list
      |> list.flat_map(fn(creature_id) {
        dict.get(spawned, creature_id) |> result.unwrap([])
      })
      |> list.filter(fn(spawn) { is_at_marker(tables:, objective_id:, spawn:) })
      |> list.map(fn(spawn) {
        #(objective_id, quest_id, spawn.creature_id, spawn.world_id)
      })
    })
  assert inside == []
    as "no giver of a row's quest stands inside the row's marker: a player taking the quest there would complete the row at accept"
  // Only this step's rows are held to it: four older rows (objectives 18630, 19192, 19346 and
  // 19357) name a quest whose giver creatures have no stored spawn in the world database.
  let unspawned =
    list.filter(rows, fn(row) {
      let none_spawned =
        dict.get(givers, row.1)
        |> result.unwrap(set.new())
        |> set.to_list
        |> list.all(fn(creature_id) { !dict.has_key(spawned, creature_id) })
      list.contains(step_1_ids, row.0) && none_spawned
    })
  assert unspawned == []
    as "each of this step's rows has a quest with a giver that has a stored spawn, so a player can take the quest"
}

/// The arrival rows the client's quests list, each as its objective id and its quest id.
fn listed_rows(
  tables tables: table_store.Tables,
  ids ids: Set(Int),
) -> List(#(Int, Int)) {
  list.filter_map(quest_support.type_5_places(tables:), fn(place) {
    let #(quest, _, objective) = place
    case set.contains(ids, objective.objective_id) {
      True -> Ok(#(objective.objective_id, quest.id))
      False -> Error(Nil)
    }
  })
}

/// The creatures that give each quest (Creature2 questIdGiven00 to 24), by quest id.
fn givers_by_quest(tables tables: table_store.Tables) -> Dict(Int, Set(Int)) {
  list.fold(creature2.all(tables), dict.new(), fn(found, row) {
    list.fold(creature_quest.given_quest_ids(row), found, fn(found, quest_id) {
      case quest_id {
        0 -> found
        _ ->
          dict.insert(
            found,
            quest_id,
            set.insert(
              dict.get(found, quest_id) |> result.unwrap(set.new()),
              row.id,
            ),
          )
      }
    })
  })
}

/// Whether a stored spawn stands at a marker of the objective, in the marker's world.
fn is_at_marker(
  tables tables: table_store.Tables,
  objective_id objective_id: Int,
  spawn spawn: Row,
) -> Bool {
  place_objective.at_marker(
    tables:,
    stored: dict.new(),
    objective_id:,
    place: place_support.at(
      world_id: spawn.world_id,
      world_zone_id: spawn.area_id,
      x: spawn.x,
      y: spawn.y,
      z: spawn.z,
    ),
  )
}
