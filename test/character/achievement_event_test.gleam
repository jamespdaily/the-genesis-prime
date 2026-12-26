//// What one event earns in the rows a craft, a use or a quest count names (`achievement_earn`).
//// Expected values come from these places.
//// - Achievement 1471 (type 35, craft 3 of Item2 14838), 1844 (type 15, use Creature2 30056, a
////   Dominion row) and 1132 (type 82, use Creature2 23111, an Exile row), from the client's table.
//// - `NameAchievementChecklistSlot` 0x14048c100: a type 40 slot names an Item2; types 45 and 76
////   are class 7 (`0x1406428d0`), so their need is `Achievement.value` (0x14048c320) and word A
////   their progress (0x14048c3d0), as for types 15, 35 and 82.
//// - Achievement 3529 (type 45, 15 of the listed quests) and 4394 (type 3, "complete 100 quests").
//// - What raises each type is a marked guess of the server: a craft counts one for each craft,
////   not one for each item it makes, a use of the creature counts one, and a quest count reads the
////   completed quests, so a quest counts once.

import character/quest/quest_turn_in_support.{Scene}
import genesis_prime/character/achievement_earn.{
  ItemCrafted, ItemGained, ItemUsed, Quest, UsedCreature,
}
import genesis_prime/character/quest/quest.{type Asker}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldAchievement}
import gleam/int
import gleam/list
import support/achievement_support.{type Listed, Listed}
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test

/// Item2 rows the fixture holds, listed by the added rows.
const first_item = 13_025

const second_item = 37_649

const made = 14_838

fn counted_rows() -> List(Listed) {
  [
    achievement_support.valued_listing(
      id: 20_001,
      type_id: 76,
      objects: [first_item, second_item],
      value: 2,
    ),
    achievement_support.valued_listing(
      id: 20_002,
      type_id: 40,
      objects: [first_item, second_item],
      value: 0,
    ),
    Listed(
      ..achievement_support.object_listing(
        id: 20_003,
        type_id: 35,
        object: made,
        value: 1,
      ),
      flags: 4,
    ),
    achievement_support.object_listing(
      id: 20_004,
      type_id: 35,
      object: made,
      value: 1,
    ),
  ]
}

/// The changes to the rows these tests read, by their ids.
fn changes(
  tables tables: table_store.Tables,
  held held: List(HeldAchievement),
  subjects subjects: List(achievement_earn.Subject),
  asker asker: Asker,
) -> List(HeldAchievement) {
  achievement_support.earn_by(tables:, held:, subjects:, asker:).changes
  |> list.filter(fn(change) {
    list.contains(
      [1132, 1471, 1844, 20_001, 20_002, 20_003, 20_004],
      change.achievement_id,
    )
  })
}

pub fn an_event_counts_toward_the_rows_that_name_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: counted_rows())
  let exile = achievement_support.exile(level: 10)
  let done = achievement_support.held(id: 20_004, word_a: 1, completed: 5)
  let earned = fn(held, subjects) {
    changes(tables:, held: [done, ..held], subjects:, asker: exile)
  }
  assert earned([], [ItemCrafted(made)])
    == [achievement_support.ticked(id: 1471, word_a: 1)]
    as "a craft counts one in the row of the item: the guild row and the complete row stay"
  assert earned([achievement_support.ticked(id: 1471, word_a: 2)], [
      ItemCrafted(made),
    ])
    == [achievement_support.completed(id: 1471, word_a: 3)]
    as "the third craft completes it, at its value 3"
  assert earned([], [ItemCrafted(first_item), ItemCrafted(first_item)])
    == [
      achievement_support.completed(id: 20_001, word_a: 2),
      achievement_support.ticked(id: 20_002, word_a: 1),
    ]
    as "two crafts of a listed item count two in the type 76 row and set its slot in the type 40 row"
  assert earned([], [ItemCrafted(second_item)])
    == [
      achievement_support.ticked(id: 20_001, word_a: 1),
      achievement_support.ticked(id: 20_002, word_a: 2),
    ]
    as "another listed item counts one and sets its own slot"
  assert changes(
      tables:,
      held: [],
      subjects: [UsedCreature(30_056)],
      asker: achievement_support.dominion(level: 10),
    )
    == [achievement_support.completed(id: 1844, word_a: 1)]
    as "a use of the creature completes the type 15 row"
  assert earned([], [UsedCreature(23_111)])
    == [achievement_support.completed(id: 1132, word_a: 1)]
    as "a use of the Secret Stash completes the type 82 row"
  assert earned([], [ItemGained(made)]) == []
    as "a gathered or given item is no craft"
  assert earned([], [ItemUsed(made)]) == [] as "nor is an item used up"
}

/// The quests 30001 to 30017, which the log may hold completed, and 30018, which repeats.
const listed_quests = [
  30_001, 30_002, 30_003, 30_004, 30_005, 30_006, 30_007, 30_008, 30_009, 30_010,
  30_011, 30_012, 30_013, 30_014, 30_015, 30_016,
]

const foreign = 30_017

const repeatable = 30_018

/// The fixture's tables with these quests as copies of quest 10520, the last repeating daily, a
/// type 45 row of 15 of the listed quests and a type 3 row of 20 quests.
fn with_quests(body: fn(table_store.Tables) -> Nil) -> Nil {
  let rows =
    list.fold(
      [foreign, repeatable, ..listed_quests],
      fixture_tables.rows(),
      fn(rows, id) {
        let repeats = case id == repeatable {
          True -> 1
          False -> 0
        }
        let assert Ok(rows) =
          fixture_tables.add(
            rows:,
            table: "Quest2",
            copy_of: 10_520,
            id:,
            with: [#("questRepeatPeriodEnum", Integer(repeats))],
          )
          as "the quest is added"
        rows
      },
    )
  let rows =
    achievement_support.listed_rows(rows:, listed: [
      achievement_support.valued_listing(
        id: 20_001,
        type_id: 45,
        objects: listed_quests,
        value: 15,
      ),
      achievement_support.object_listing(
        id: 20_002,
        type_id: 3,
        object: 0,
        value: 20,
      ),
    ])
  fixture_tables.on_rows(rows:, reaching: [], body:)
}

/// An asker whose log holds these quests completed.
fn having_completed(
  tables tables: table_store.Tables,
  quests quests: List(Int),
) -> Asker {
  quest_turn_in_support.asker(
    scene: Scene(
      ..quest_turn_in_support.scene(quest_id: 10_520),
      entry_tables: tables,
      log: list.map(quests, quest_support.completed(quest_id: _, at: 1000)),
    ),
  )
}

pub fn a_quest_count_counts_each_quest_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- with_quests
  let counted = fn(held, completed, quest_id) {
    achievement_support.earn_by(
      tables:,
      held:,
      subjects: [Quest(quest_id)],
      asker: having_completed(tables:, quests: completed),
    ).changes
    |> list.filter(fn(change) {
      list.contains([20_001, 20_002], change.achievement_id)
    })
    |> list.sort(fn(a, b) { int.compare(a.achievement_id, b.achievement_id) })
  }
  let fourteen = list.take(listed_quests, 14)
  let held_fourteen = [
    achievement_support.ticked(id: 20_001, word_a: 14),
    achievement_support.ticked(id: 20_002, word_a: 14),
  ]
  assert counted([], fourteen, 30_014) == held_fourteen
    as "14 of the 15 listed quests: both counts are 14 and neither row is complete"
  assert counted(held_fourteen, list.take(listed_quests, 15), 30_015)
    == [
      achievement_support.completed(id: 20_001, word_a: 15),
      achievement_support.ticked(id: 20_002, word_a: 15),
    ]
    as "the 15th completes the zone's row"
  assert counted(held_fourteen, fourteen, 30_014) == []
    as "a quest counted already counts nothing again"
  assert counted(held_fourteen, [foreign, ..fourteen], foreign)
    == [achievement_support.ticked(id: 20_002, word_a: 15)]
    as "a quest the zone does not list counts for the all-quest row only"
  assert counted(held_fourteen, [repeatable, ..fourteen], repeatable) == []
    as "a quest that repeats counts in neither"
}
