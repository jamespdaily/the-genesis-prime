//// What a kill or a use gives a collect objective (`genesis_prime/character/quest/collect_source`).
//// Expected values come from these places.
//// - `QuestObjective.type.4`: the client counts nothing for a collect objective, it shows the
////   count of the item held (`quest.held_count`), and no client table gives the item to a
////   player (the Map, section 1: no Quest2 push, no Spell4Effects give or loot
////   effect, no type 42 row on a type 4 objective). So a source is the server's rule, which
////   Jim approved on 2026-12-03: a kill of a creature of an open type 4 objective's reward pane
////   (the pane the client reads for a kill objective, `0x140550c50`, which counts nothing for a
////   type 4 objective), or a use of a creature the objective is linked to
////   (`Creature2.objective_link`) that the objective has not used yet, owes 1 of the item while
////   the held count is short of the objective's count.
//// - Quest 3777: objective 4859 (type 4, flags 3, item 6998, count 8) has the type 1 reward pane
////   7534 (Creature2 13120), after objectives 5075 and 5076, which must be done first (flags 3).
//// - Quest 5474: objective 8080 (item 13391, count 1) has the pane 6364 (Creature2 23428).
//// - Quest 6571: objective 10224 (item 16136, count 1) has the pane 10427, a type 11 union of
////   10426 and 7787 that lists 57 type 1 creatures.
//// - Quest 3089: objective 4030 (item 5966, count 1) is linked by Creature2 9066 (questAnim 3089,
////   index 0). Quest 4070: objective 5376 (item 7234, count 1) is linked through Creature2
////   14395 (and 14402), whose prerequisiteIdAnimState 4120 passes a type 43 row 4118 for it
////   and which casts Spell4 25513. Quest 7422: objective 13917 (item 20785, count 2) has the
////   pane 8503 and is also linked by a creature.
//// - Quests 9058 and 9059: objectives 16312 and 16315 (item 81821, count 5), edited to the pane
////   7534.
//// - The Map of 2026-12-03 over the client's tables: Item2Family 24 is the client's "Quest
////   Item" family (text 190358). A drop leaves out an item of that family that a type 4 objective
////   names, unless an open objective of an Accepted quest still needs it (`short`). Iron Chunk
////   12542 and Omni-Plasm 14781 (family 27), Tarnished Eldan Gift 38769 and Encrypted Datashard
////   40490 (family 31) and Handsewn Ultraplate Polyboots 13567 (family 1) are named by type 4
////   objectives 7706, 16249, 17778, 17903 and 5780 and are general loot. Item 4861 (family 24) is
////   the activation item of quest 2417 (Item2 `quest2IdActivation`), and 18062, 27903 and 27935
////   (family 24) are named by no objective, Quest2 or Prerequisite: Jim's decision of 2026-12-03
////   is that they roll for any player. The edits that point objective 10224 at an item stand in
////   for no client row: they show that the link and the family decide, as each row's control
////   changes one of them.

import genesis_prime/character/loot_holder
import genesis_prime/character/quest/collect_source
import genesis_prime/character/quest/quest_log
import genesis_prime/data/table/id.{Creature2DifficultyId, Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/quest/objective_event.{type Event}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import gleam/list
import gleam/option.{None}
import shared/item/item_expiry_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test

/// `count` of the item in the bag.
fn held(item2 item2: Int, count count: Int) -> List(HeldItem) {
  case count {
    0 -> []
    _ -> [
      item_expiry_support.held(
        guid: 500,
        item2:,
        location: 1,
        bag_index: 0,
        count:,
        expires_at_unix_ms: None,
      ),
    ]
  }
}

fn kill_of(creature creature: Int) -> Event {
  objective_event.Killed(
    target: quest_support.unit_of(creature:),
    checklist_index: -1,
    difficulty: Creature2DifficultyId(0),
    hostile: False,
  )
}

/// The view of a log holding the quest accepted, every objective before `index` done.
fn open_at(quest_id quest_id: Int, index index: Int) -> QuestView {
  quest_log.view(log: quest_support.logged(
    tables: fixture_tables.shared(),
    quest_id:,
    done: list.take([0, 1, 2, 3, 4, 5], index),
  ))
}

fn owed(
  view view: QuestView,
  items items: List(HeldItem),
  event event: Event,
) -> List(Int) {
  collect_source.owed(
    view:,
    tables: fixture_tables.shared(),
    items:,
    holding: loot_holder.empty(),
    event:,
    materials: [],
  )
  |> list.map(fn(item) { item.value })
}

pub fn a_kill_of_a_reward_pane_creature_gives_one_item_test() -> Nil {
  use <- owned_test.run(60_000)
  // Count 8: the shortage is one item for each kill, whatever the shortage is.
  let eight = open_at(quest_id: 3777, index: 2)
  assert owed(view: eight, items: [], event: kill_of(creature: 13_120))
    == [6998]
    as "count 8, none held: a kill of the pane's creature owes 1 of item 6998"
  assert owed(
      view: eight,
      items: held(item2: 6998, count: 7),
      event: kill_of(creature: 13_120),
    )
    == [6998]
    as "count 8, 7 held: the shortage is 1, so 1"
  // Count 1: a creature of a type 1 group, then three of the 57 a type 11 union reaches.
  let one = open_at(quest_id: 5474, index: 0)
  assert owed(view: one, items: [], event: kill_of(creature: 23_428))
    == [13_391]
    as "count 1, pane 6364 of the one creature 23428"
  let unions = open_at(quest_id: 6571, index: 0)
  let members =
    target_group.listed_creatures(
      tables: fixture_tables.shared(),
      group: 10_427,
    )
  assert list.length(members) == 57
    as "the union 10427 of 10426 and 7787 lists 57 creatures"
  let assert [first, ..] = members
  let assert Ok(last) = list.last(members)
  let assert Ok(middle) = list.first(list.drop(members, 30))
  list.each([first, middle, last], fn(creature) {
    assert owed(view: unions, items: [], event: kill_of(creature:)) == [16_136]
      as "each creature the union reaches gives item 16136"
  })
}

pub fn no_item_is_owed_when_the_objective_is_not_open_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let kill = kill_of(creature: 13_120)
  // The control: the same kill of the same open objective, 7 held of 8, owes the item.
  assert owed(
      view: open_at(quest_id: 3777, index: 2),
      items: held(item2: 6998, count: 7),
      event: kill,
    )
    == [6998]
    as "control: open, short by 1, the creature of the pane: the item is owed"
  // Held at the count (8), though the objective is not yet settled as done.
  assert owed(
      view: open_at(quest_id: 3777, index: 2),
      items: held(item2: 6998, count: 8),
      event: kill,
    )
    == []
    as "8 held of 8: no shortage"
  assert owed(
      view: open_at(quest_id: 3777, index: 2),
      items: held(item2: 6998, count: 9),
      event: kill,
    )
    == []
    as "9 held of 8: no shortage"
  // The quest is not in the log.
  assert owed(view: quest_support.view_of(rows: []), items: [], event: kill)
    == []
    as "no quest in the log"
  assert owed(
      view: quest_support.view_of(rows: [quest_support.known(3777, state: 4)]),
      items: [],
      event: kill,
    )
    == []
    as "a quest the client holds only a state of"
  // The objective is done: the log holds it at its count with its bit set.
  let done = quest_support.logged(tables:, quest_id: 3777, done: [0, 1, 2])
  assert owed(view: quest_log.view(log: done), items: [], event: kill) == []
    as "the objective is done"
  // The quest is Achieved (state 2): the client's count is full, though the objective's bit
  // is not set (the log's state 2 with the third bit clear).
  let achieved =
    quest_support.view_of(rows: [
      quest_support.active(
        quest_id: 3777,
        state: 2,
        placeholder: 0,
        tracked: False,
        done_mask: 0b011,
        progress: [1, 1, 8],
      ),
    ])
  assert owed(view: achieved, items: [], event: kill) == []
    as "an Achieved quest has no open objective"
  // The earlier objectives are not done: the objective of flags 3 is not reachable.
  let unreached =
    quest_log.view(log: quest_support.logged(tables:, quest_id: 3777, done: []))
  assert owed(view: unreached, items: [], event: kill) == []
    as "objective 4859 of flags 3 waits for the objectives before it"
}

pub fn a_kill_outside_the_reward_pane_gives_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let eight = open_at(quest_id: 3777, index: 2)
  assert owed(view: eight, items: [], event: kill_of(creature: 13_120))
    == [6998]
    as "control: the pane's own creature gives the item"
  // The Virtual Battle Beast, the creature of quest 5474's pane, and one of the union 10427
  // are outside the pane 7534.
  list.each([73_464, 23_428, 14_395], fn(creature) {
    assert owed(view: eight, items: [], event: kill_of(creature:)) == []
      as "a creature the pane does not list gives nothing"
  })
  // A kill gives nothing to an objective with no pane: quest 3089's objective has none.
  assert owed(
      view: open_at(quest_id: 3089, index: 0),
      items: [],
      event: kill_of(creature: 9066),
    )
    == []
    as "a kill is no use: a linked creature's kill gives nothing"
  // A use of a pane creature is no kill: the pane gives on a kill only.
  assert owed(
      view: eight,
      items: [],
      event: quest_support.a_use_event(
        creature: 13_120,
        spawn: 11,
        by_item: False,
      ),
    )
    == []
    as "a use of the pane's creature gives nothing"
}

pub fn a_use_of_a_linked_creature_gives_one_item_test() -> Nil {
  use <- owned_test.run(60_000)
  // The questAnimStateId link: Creature2 9066 serves objective 0 of quest 3089.
  let anim = open_at(quest_id: 3089, index: 0)
  assert owed(
      view: anim,
      items: [],
      event: quest_support.a_use_event(
        creature: 9066,
        spawn: 11,
        by_item: False,
      ),
    )
    == [5966]
    as "a use of the creature linked by questAnim gives 1 of item 5966"
  assert owed(
      view: anim,
      items: held(item2: 5966, count: 1),
      event: quest_support.a_use_event(
        creature: 9066,
        spawn: 11,
        by_item: False,
      ),
    )
    == []
    as "the count 1 is held: nothing"
  // The prerequisite and the spell proxy: Creature2 14395 and 14402 carry Prerequisite 4120
  // (type 43 on quest 4070's objective 0) and cast Spell4 25513.
  let spell = open_at(quest_id: 4070, index: 0)
  list.each([14_395, 14_402], fn(creature) {
    assert owed(
        view: spell,
        items: [],
        event: quest_support.a_use_event(creature:, spawn: 11, by_item: False),
      )
      == [7234]
      as "a use of a creature the prerequisite links gives 1 of item 7234"
  })
  // A creature linked to another objective gives nothing here.
  assert owed(
      view: spell,
      items: [],
      event: quest_support.a_use_event(
        creature: 9066,
        spawn: 11,
        by_item: False,
      ),
    )
    == []
    as "a creature linked to quest 3089 gives nothing to quest 4070's objective"
  // A type 5 link keeps its count and gives no item: Creature2 14395 is also asked of no
  // type 4 objective of quest 3777.
  let five = open_at(quest_id: 3777, index: 1)
  assert owed(
      view: five,
      items: [],
      event: quest_support.a_use_event(
        creature: 13_120,
        spawn: 11,
        by_item: False,
      ),
    )
    == []
    as "a type 5 objective of the pane gives no item to a use: only a type 4 does"
  // A use by an item is no use of the creature.
  assert owed(
      view: anim,
      items: [],
      event: objective_event.Used(
        target: quest_support.unit_of(creature: 9066),
        checklist_index: 0,
        unit: quest_support.unit_ref(unit_id: 11),
        by_item: True,
      ),
    )
    == []
    as "an item's use is no use of the linked creature"
}

pub fn two_open_objectives_for_one_item_take_their_shortage_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quests 9058 and 9059 each hold an objective for 5 of item 81821, with no pane; both are
  // given the pane 7534 here, and both are open.
  use tables <- quest_support.with_objectives(edits: [
    #(16_312, "targetGroupIdRewardPane", 7534),
    #(16_315, "targetGroupIdRewardPane", 7534),
  ])
  let rows = [
    quest_support.active(
      quest_id: 9058,
      state: 1,
      placeholder: 0,
      tracked: False,
      done_mask: 0b11,
      progress: [1, 1, 0],
    ),
    quest_support.active(
      quest_id: 9059,
      state: 1,
      placeholder: 0,
      tracked: False,
      done_mask: 0b11,
      progress: [1, 1, 0],
    ),
  ]
  let assert Ok(log) = quest_log.from_rows(rows:, tables:)
  let view = quest_log.view(log:)
  let items = held(item2: 81_821, count: 2)
  let kill = kill_of(creature: 13_120)
  assert collect_source.owed(
      view:,
      tables:,
      items:,
      holding: loot_holder.empty(),
      event: kill,
      materials: [],
    )
    == [Item2Id(81_821)]
    as "one kill owes 1 of the item, not 1 for each of the two objectives"
  assert collect_source.owed(
      view:,
      tables:,
      items: held(item2: 81_821, count: 5),
      holding: loot_holder.empty(),
      event: kill,
      materials: [],
    )
    == []
    as "5 held: the shortage of both is 0"
}

pub fn a_pane_of_unions_is_read_through_its_groups_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // The pane 10427 holds no creature itself: it is a type 11 union of 10426 and 7787, each of
  // them a union or a list of type 1 groups.
  let unions = open_at(quest_id: 6571, index: 0)
  let listed = target_group.listed_creatures(tables:, group: 10_427)
  assert list.length(listed) == 57
  let outside = [73_464, 13_120, 23_428]
  assert list.all(listed, fn(creature) {
    owed(view: unions, items: [], event: kill_of(creature:)) == [16_136]
  })
    as "every creature the union reaches gives the item"
  assert list.all(outside, fn(creature) {
    owed(view: unions, items: [], event: kill_of(creature:)) == []
  })
    as "a creature the union does not reach gives nothing"
  // Quest 7422's pane 8503 and a creature link serve one objective: both give 1 item.
  let both = open_at(quest_id: 7422, index: 0)
  let assert [pane_creature, ..] =
    target_group.listed_creatures(tables:, group: 8503)
  assert owed(view: both, items: [], event: kill_of(creature: pane_creature))
    == [20_785]
    as "a pane creature of quest 7422's objective gives item 20785"
}

/// Whether a drop may give the item to a player with this quest view and these bags.
fn rollable(
  tables tables: table_store.Tables,
  view view: QuestView,
  items items: List(HeldItem),
  item item: Int,
) -> Bool {
  collect_source.rollable(
    view:,
    tables:,
    items:,
    holding: loot_holder.empty(),
    item: Item2Id(item),
    materials: [],
  )
}

pub fn a_family_24_item_is_needed_only_while_an_open_objective_is_short_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Quest 7422: objective 13917, item 20785 (family 24), count 2.
  let open = open_at(quest_id: 7422, index: 0)
  let achieved =
    quest_support.view_of(rows: [
      quest_support.active(
        quest_id: 7422,
        state: 2,
        placeholder: 0,
        tracked: False,
        done_mask: 0b1,
        progress: [2],
      ),
    ])
  let done =
    quest_log.view(
      log: quest_support.logged(tables:, quest_id: 7422, done: [0]),
    )
  list.each(
    [
      #("open, none held", open, 0, True),
      #("open, 1 held of 2", open, 1, True),
      #("open, 2 held of 2: the count is held", open, 2, False),
      #("open, 3 held of 2", open, 3, False),
      #(
        "the quest is not in the log",
        quest_support.view_of(rows: []),
        0,
        False,
      ),
      #("the quest is Achieved (state 2)", achieved, 0, False),
      #("the objective is done", done, 0, False),
    ],
    fn(row) {
      assert rollable(
          tables:,
          view: row.1,
          items: held(item2: 20_785, count: row.2),
          item: 20_785,
        )
        == row.3
        as { row.0 }
    },
  )
  // Two open objectives for one item (item 81821 of quests 9058 and 9059's objective 2, made a
  // family 24 item): the item is needed while either is short.
  use tables <- fixture_tables.changed(table: "Item2", id: 81_821, with: [
    #("item2FamilyId", Integer(24)),
  ])
  // The saved rows of both quests with the objectives before the item's (0 and 1) done, and
  // the item's own (2) done or not.
  let rows = fn(first: List(Int), second: List(Int)) {
    [
      quest_support.saved_row(
        log: quest_support.logged(tables:, quest_id: 9058, done: first),
        quest_id: 9058,
      ),
      quest_support.saved_row(
        log: quest_support.logged(tables:, quest_id: 9059, done: second),
        quest_id: 9059,
      ),
    ]
  }
  let both_open = rows([0, 1], [0, 1])
  let first_done = rows([0, 1, 2], [0, 1])
  let both_done = rows([0, 1, 2], [0, 1, 2])
  list.each(
    [
      #("both open, 2 held of 5", both_open, 2, True),
      #("both open, 5 held of 5", both_open, 5, False),
      #("one done, the other open and short", first_done, 2, True),
      #("both done", both_done, 2, False),
    ],
    fn(row) {
      let assert Ok(log) = quest_log.from_rows(rows: row.1, tables:)
      assert rollable(
          tables:,
          view: quest_log.view(log:),
          items: held(item2: 81_821, count: row.2),
          item: 81_821,
        )
        == row.3
        as { row.0 }
    },
  )
}

pub fn a_general_loot_item_named_by_an_objective_is_never_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let nothing = quest_support.view_of(rows: [])
  // Each item, named by objective 10224 (quest 6571's, whose item is 16136 in the client): its
  // own family keeps it rollable with no quest; made a family 24 item it is refused (control).
  list.each(
    [
      #(12_542, "Iron Chunk, family 27"),
      #(14_781, "Omni-Plasm, family 27"),
      #(38_769, "Tarnished Eldan Gift, family 31"),
      #(40_490, "Encrypted Datashard, family 31"),
      #(13_567, "Handsewn Ultraplate Polyboots, family 1"),
    ],
    fn(row) {
      use tables <- fixture_tables.changes(edits: [
        #("QuestObjective", 10_224, [#("data", Integer(row.0))]),
      ])
      assert rollable(tables:, view: nothing, items: [], item: row.0)
        as { row.1 <> ": rolled with no quest" }
      use tables <- fixture_tables.changes(edits: [
        #("QuestObjective", 10_224, [#("data", Integer(row.0))]),
        #("Item2", row.0, [#("item2FamilyId", Integer(24))]),
      ])
      assert !rollable(tables:, view: nothing, items: [], item: row.0)
        as { row.1 <> ", made family 24: the control is refused" }
    },
  )
}

pub fn a_family_24_item_with_no_type_4_link_is_never_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let nothing = quest_support.view_of(rows: [])
  let tables = fixture_tables.shared()
  // A start item (4861, Item2 `quest2IdActivation` 2417) and the three with no client tie.
  list.each(
    [
      #(4861, "the activation item of quest 2417"),
      #(18_062, "no client tie"),
      #(27_903, "no client tie"),
      #(27_935, "no client tie"),
    ],
    fn(row) {
      assert rollable(tables:, view: nothing, items: [], item: row.0)
        as {
          row.1 <> ": a family 24 item no objective names rolls for any player"
        }
      // The control: an objective that names it makes it a quest item.
      use tables <- fixture_tables.changes(edits: [
        #("QuestObjective", 10_224, [#("data", Integer(row.0))]),
      ])
      assert !rollable(tables:, view: nothing, items: [], item: row.0)
        as { row.1 <> ", named by a type 4 objective: the control is refused" }
    },
  )
}
