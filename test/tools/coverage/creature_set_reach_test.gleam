//// The kill objectives that reach a creature set (`tools/coverage/creature_set_reach`),
//// over the client's real tables. Expected values come from these places.
//// - A kill objective of type 8 or 16 counts a unit of its data group or of its reward pane
////   (`QuestObjective.type.8`, `QuestObjectiveCountsUnit` `0x140550c50`), and a type 9
////   group holds a unit whose creature-set value is one of its words (`TargetGroup.type.9`).
////   The objectives that reach a set are therefore read from QuestObjective and TargetGroup
////   alone (`target_group.set_words_of` follows the groups a type 10 or 11 group names), and
////   how many there are is not written here.
//// - A creature of the creature_set table serves an objective when a kill of it counts for
////   it (`objective.counts` over a unit with the set value the table gives); the table's
////   rows are those a migrated database holds. Quests 3797, 4536, 5347, 5397, 9426 and 9475
////   hold the six objectives the table serves (the objective and its quest are those of
////   `creature_set_objectives_test`).

import genesis_prime/character/quest/objective
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective
import genesis_prime/data/world/target_group
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/quest/quest_row
import gleam/dict
import gleam/int
import gleam/list
import gleam/string
import support/client_tables
import support/creature_set_support
import support/whole_data
import tools/coverage/creature_set_reach.{type Entry}
import tools/owned_test
import unitest

/// The objectives the table serves and the quest that holds each.
const served_objectives = [
  #(4918, 3797),
  #(6176, 4536),
  #(7898, 5347),
  #(7941, 5397),
  #(17_983, 9426),
  #(18_095, 9475),
]

pub fn a_kill_objective_whose_type_9_group_no_seeded_creature_serves_is_named_unreached_test() -> Nil {
  // deadline: the client's whole tables and a migrated database are read once
  use <- owned_test.run(60_000)
  use <- unitest.tags(["coverage"])
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let rows = creature_set_support.migrated_rows()
  let sets = creature_set.taken_of(rows:, tables:)
  let entries = creature_set_reach.find(tables:, sets:)

  let reaching =
    quest_objective.all(tables)
    |> list.filter(fn(row) {
      { row.type_ == 8 || row.type_ == 16 }
      && {
        target_group.set_words_of(tables:, group: row.data) != []
        || target_group.set_words_of(
          tables:,
          group: row.target_group_id_reward_pane,
        )
        != []
      }
    })
    |> list.map(fn(row) { row.id })
    |> list.sort(int.compare)
  assert reaching != []
    as "the client's tables hold kill objectives that reach a set"
  assert list.sort(
      list.map(entries, fn(entry) { entry.objective }),
      int.compare,
    )
    == reaching
    as "every type 8 or 16 objective that reaches a type 9 group is listed, each once, and no other"

  let served = list.filter(entries, creature_set_reach.is_served)
  let unreached =
    list.filter(entries, fn(entry) { !creature_set_reach.is_served(entry) })
  assert list.sort(list.map(served, fn(entry) { entry.objective }), int.compare)
    == list.map(served_objectives, fn(pair) { pair.0 })
    as "the table serves the six objectives it is seeded for and no other"
  list.each(served_objectives, fn(pair) {
    let assert Ok(entry) = find_entry(entries, pair.0)
    assert list.contains(entry.quests, pair.1)
      as "an entry names the quest that holds the objective"
  })

  list.each(entries, fn(entry) {
    let counting = counting_creatures(tables:, sets:, entry:)
    assert list.sort(entry.served_by, int.compare)
      == list.sort(counting, int.compare)
      as "an entry names exactly the table's creatures whose kill counts for the objective"
    assert entry.words != [] as "an entry holds the set values it reaches"
  })
  // The client's QuestObjective holds kill rows that no Quest2 row names: a kill counts only
  // in a quest's slot, so nothing serves them. These eleven were read from Quest2 and
  // QuestObjective alone.
  assert list.sort(
      list.filter_map(entries, fn(entry) {
        case entry.quests {
          [] -> Ok(entry.objective)
          _ -> Error(Nil)
        }
      }),
      int.compare,
    )
    == [
      1014, 2461, 4345, 4364, 4365, 4366, 6356, 14_342, 14_344, 14_345, 14_373,
    ]
    as "the objectives that reach a set and that no quest holds are these eleven"
  assert list.all(unreached, fn(entry) {
    counting_creatures(tables:, sets:, entry:) == []
  })
    as "no creature of the table counts for an unreached objective"

  let count_line = creature_set_reach.count_line(entries)
  assert string.contains(
    count_line,
    ": "
      <> int.to_string(list.length(entries))
      <> ", served by a seeded creature "
      <> int.to_string(list.length(served))
      <> ", unreached "
      <> int.to_string(list.length(unreached)),
  )
    as "the count line counts the objectives, those served and those unreached"
  let lines = string.split(creature_set_reach.report(entries), "\n")
  list.each(unreached, fn(entry) {
    let name = "QuestObjective " <> int.to_string(entry.objective) <> " "
    let assert Ok(line) = list.find(lines, string.contains(_, name))
      as "the report names the unreached objective"
    assert string.contains(line, "unreached")
      as "the report says the objective is unreached"
    assert list.all(entry.words, fn(word) {
      string.contains(line, int.to_string(word))
    })
      as "the report gives the reason: the set values no creature of the table holds"
  })
  list.each(served, fn(entry) {
    let name = "QuestObjective " <> int.to_string(entry.objective) <> " "
    let assert Ok(line) = list.find(lines, string.contains(_, name))
      as "the report names the served objective"
    assert list.all(entry.served_by, fn(creature) {
      string.contains(line, "Creature2 " <> int.to_string(creature))
    })
      as "the report names the creatures that serve the objective"
  })
}

fn find_entry(entries: List(Entry), objective: Int) -> Result(Entry, Nil) {
  list.find(entries, fn(entry) { entry.objective == objective })
}

/// The creatures of the table whose kill counts for the entry's objective, by
/// `objective.counts` in each quest that holds it.
fn counting_creatures(
  tables tables: table_store.Tables,
  sets sets: creature_set.Sets,
  entry entry: Entry,
) -> List(Int) {
  list.filter(dict.to_list(sets.by_creature), fn(pair) {
    let #(creature, value) = pair
    let unit = creature_set_support.unit_of(tables:, creature:, set_id: value)
    list.any(entry.quests, fn(quest) {
      let assert Ok(row) = quest_row.quest_of(tables:, id: quest)
        as "the client's Quest2 holds the quest"
      list.index_map(row.objectives, fn(objective, index) {
        #(index, objective)
      })
      |> list.any(fn(pair) {
        { pair.1 }.objective_id == entry.objective
        && creature_set_support.counted(
          tables:,
          unit:,
          quest:,
          index: pair.0,
          objective: pair.1,
          scripts: objective.no_rows(),
        )
      })
    })
  })
  |> list.map(fn(pair) { pair.0 })
}
