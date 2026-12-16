//// The collect objectives of the client's quests (`QuestObjective.type.4`) against what the server
//// gives them (`genesis_prime/character/quest/collect_source`) and the coverage measure's classes
//// (`tools/coverage/collect_class`). Expected values come from these places.
//// - The Map artifact (2026-12-03), read with `table_rows -- QuestObjective type=4`
////   joined to `Quest2`, `Item2`, `TargetGroup`, `Creature2` and `Prerequisite`: a collect
////   objective a quest's slot names is of one class by where its item can come from.
////   - B: a creature is linked to it (`questAnimStateId`, Prerequisite type 43 of comparison 1,
////     the spell proxy), 49 objectives, 46 with an Item2 row. The Map counted 48 and 45: it
////     counted objective 3184 (Prerequisite 2123 at comparison 2, creature 9875), which the
////     server's link (`objective_link`) does not read, and left out objectives 16431 and 16446,
////     which Prerequisite 23462 and 24235 link to Creature2 53310 and 53449.
////   - R: no link, a reward pane that lists creatures, 3 (the Map counted 5, with 16431 and
////     16446).
////   - A: no Item2 row, 25 (and 3 of the B).
////   - H: a harvest node or its resource, 15. S: a salvage result, 8.
////   - Qr: another quest's fixed reward, 9. Rr: a creature only a retail record names, 6.
////   - M: only a marker circle, 32. N: nothing, 50 (the Map counted 49, without 3184).
////   The sum is 197 objectives.
//// - Creature2 23428 has one NonPlayer spawn row, in world 22 only (Jim's world database): the
////   client's tables hold no spawn, so a pane creature with none is a gap the code lists, not a
////   load failure.
//// Skipped where `GENESIS_NO_CLIENT=1`.

import envoy
import genesis_prime/character/quest/collect_source
import genesis_prime/data/gap
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/communicator_messages
import genesis_prime/data/table/creature2
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/map/objective_spawn
import genesis_prime/root/content/tutorial_quest
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/item/item_property
import genesis_prime/shared/quest/quest_row
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string
import support/client_tables
import support/collect_placement_support as collect
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/whole_data
import tools/coverage/collect_class
import tools/owned_test
import unitest

/// Each type 4 objective of a quest's slots with an Item2 row, with its quest and index.
fn with_an_item_row(
  tables tables: table_store.Tables,
) -> List(#(Int, Int, quest_row.Objective)) {
  quest2.all(tables)
  |> list.flat_map(fn(quest) {
    let assert Ok(read) =
      quest_row.quest_of(tables:, id: quest2.id(quest).value)
    list.index_map(read.objectives, fn(objective, index) {
      #(read.id, index, objective)
    })
  })
  |> list.filter(fn(found) {
    case objective_kind.collected_item({ found.2 }.kind) {
      Ok(item2_id) -> result.is_ok(item2.get(tables:, id: item2_id))
      Error(Nil) -> False
    }
  })
}

pub fn every_type_4_objective_with_a_pane_or_link_and_an_item_row_has_a_source_in_the_rule_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let sources =
    list.map(with_an_item_row(tables:), fn(found) {
      collect_source.source_of(
        tables:,
        quest_id: found.0,
        index: found.1,
        objective: found.2,
      )
    })
  let linked =
    list.count(sources, fn(source) {
      case source {
        collect_source.Linked(..) -> True
        _ -> False
      }
    })
  let pane =
    list.count(sources, fn(source) {
      case source {
        collect_source.Pane(..) -> True
        _ -> False
      }
    })
  assert linked == 46
    as "46 objectives with an Item2 row have a creature linked to them (the issue counted 45: Creature2 53310 and 53449 are linked by Prerequisite 23462 and 24235 too, objectives 16431 and 16446, which the issue counted as pane objectives)"
  assert pane == 3
    as "3 more have no link and a reward pane that lists creatures: objectives 4859, 8080 and 10224"
}

pub fn a_pane_group_naming_a_creature_without_a_row_or_a_spawn_is_refused_or_listed_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("gaps")
  // The load: a pane whose group lists Creature2 99999999, which the table lacks, fails the
  // load naming the objective's column and the creature.
  let assert Ok(rows) =
    fixture_tables.add(
      rows: fixture_tables.rows(),
      table: "TargetGroup",
      copy_of: 7534,
      id: 9_900_001,
      with: [#("data0", Integer(99_999_999))],
    )
  let assert Ok(rows) =
    fixture_tables.change(rows:, table: "QuestObjective", id: 4859, with: [
      #("targetGroupIdRewardPane", Integer(9_900_001)),
    ])
  assert fixture_tables.load(rows:)
    == Error(table_store.RowMissing(
      from_table: "QuestObjective",
      column: "targetGroupIdRewardPane",
      to_table: "Creature2",
      id: 99_999_999,
    ))
    as "the pane of objective 4859 lists a creature the Creature2 table lacks"
  // The fixture's own rows load, and the client's own tables have no such creature.
  let assert Ok(_) = fixture_tables.load(rows: fixture_tables.rows())
    as "the unchanged fixture loads"
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  assert list.flat_map(collect_source.requirements(), fn(requirement) {
      requirement.missing(tables)
    })
    == []
    as "every creature of a collect objective's reward pane has a Creature2 row"
  // The spawn: the client's tables hold none (a creature has its spawns in the world database),
  // so a pane creature with none is listed as a gap.
  assert list.any(collect_source.gaps(), fn(entry: gap.Entry) {
    string.contains(entry.missing, "reward pane")
    && string.contains(entry.missing, "spawn")
  })
    as "the gaps list a pane creature the world database places in no spawn"
}

pub fn the_coverage_measure_lists_each_class_with_its_count_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.guard(client_tables.present())
  let report = collect_class.measure(tables: client_tables.every_table())
  let counts = [
    #(collect_class.Linked, 49),
    #(collect_class.Pane, 3),
    #(collect_class.NoItemRow, 25),
    #(collect_class.Harvest, 15),
    #(collect_class.Salvage, 8),
    #(collect_class.QuestReward, 9),
    #(collect_class.RetailRecord, 6),
    #(collect_class.Marked, 32),
    #(collect_class.NoSource, 50),
  ]
  list.each(counts, fn(entry) {
    assert collect_class.count(report:, class: entry.0) == entry.1
      as { "the objectives of class " <> collect_class.label(entry.0) }
  })
  assert list.fold(counts, 0, fn(sum, entry) { sum + entry.1 }) == 197
  let rendered = collect_class.render(report:)
  list.each(counts, fn(entry) {
    assert string.contains(
      rendered,
      collect_class.label(entry.0)
        <> ": "
        <> int.to_string(entry.1)
        <> " objectives",
    )
      as "the printed measure names each class with its count"
  })
}

pub fn the_coverage_measure_lists_what_the_placement_does_for_each_linked_collect_objective_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  let tables = client_tables.with_content_tables()
  let placement =
    collect_class.placement(
      tables:,
      stored: collect.stored_by_the_world_database(),
    )
  // The groups are measured against the world database's rows. Each linked objective with an
  // Item2 row is in one group: the Linked class's 49 are 46 of these and 3 with no Item2 row.
  // The empty-world group holds objectives whose markers are all in worlds with no stored row
  // (4130 and 4275 in World 790, 4652 to 4654 in World 860, 6372 and 6430 in World 825 and
  // others), listed and not placed. The served group is 13917, 16431 and 16446: a stored row of
  // their creature stands in the marker's world.
  let expected = [
    #(objective_spawn.CollectPlaced, 8),
    #(objective_spawn.CollectServed, 3),
    #(objective_spawn.CollectInEmptyWorld, 8),
    #(objective_spawn.CollectStoredWithoutMarker, 2),
    #(objective_spawn.CollectNoHolder, 25),
  ]
  list.each(expected, fn(entry) {
    assert list.length(collect_class.placement_ids(placement:, group: entry.0))
      == entry.1
      as {
        "the objectives of the group " <> collect_class.group_label(entry.0)
      }
  })
  assert list.fold(expected, 0, fn(sum, entry) { sum + entry.1 }) == 46
  let rendered = collect_class.render_placement(placement:)
  list.each(expected, fn(entry) {
    assert string.contains(
      rendered,
      collect_class.group_label(entry.0)
        <> ": "
        <> int.to_string(entry.1)
        <> " objectives",
    )
      as "the printed measure names each group with its count"
  })
}

/// The quests a player can start: a creature of the client's tables gives one (Creature2
/// questIdGiven00 to 24), an item starts one (Item2 `quest2IdActivation`), a communicator
/// message delivers one (CommunicatorMessages `questIdDelivered`), or a tutorial row lists one.
fn startable_quests(
  tables tables: table_store.Tables,
  database database: String,
) -> Set(Int) {
  let assert Ok(tutorial) =
    tutorial_quest.rows(db: content_support.connect(database:))
    as "the tutorial rows of the migrations are read"
  let given =
    creature2.all(tables)
    |> list.flat_map(creature_quest.given_quest_ids)
  let started =
    item2.all(tables) |> list.map(fn(row) { row.quest2_id_activation })
  let called =
    communicator_messages.all(tables)
    |> list.map(fn(row) { row.quest_id_delivered })
  let listed = list.map(tutorial, fn(row) { row.quest_id })
  list.flatten([given, started, called, listed])
  |> list.filter(fn(quest_id) { quest_id != 0 })
  |> set.from_list
}

pub fn stand_in_collect_objectives_unobtainable_test() -> Nil {
  // deadline: the client's whole tables and a migrated database are read once
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.every_table()
  let database = database_support.new_database(on: database_support.shared())
  let startable = startable_quests(tables:, database:)
  // A collect objective may name a deprecated item: no drop, vendor or reward gives one, so the
  // objective can be done only if the item comes another way. Jim, 2026-12-10: no exception;
  // the quest of such an objective must be one no player can start.
  let reachable =
    list.filter(with_an_item_row(tables:), fn(found) {
      let assert Ok(item2_id) = objective_kind.collected_item({ found.2 }.kind)
      item_property.is_deprecated(tables:, item: item2_id)
      && set.contains(startable, found.0)
    })
    |> list.map(fn(found) { #(found.0, found.1, { found.2 }.kind) })
  assert reachable == []
    as "a quest a player can start has a collect objective that names a deprecated item"
}
