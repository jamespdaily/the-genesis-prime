//// The type 32 objectives (a virtual item) of the client's quests that no creature links
//// against what the server counts by their reward pane
//// (`genesis_prime/character/quest/virtual_pane`). Expected values come from these places.
//// - The Map (2026-12-06, tables of 2026-12-05), read with
////   `table_rows -- QuestObjective type=32` joined to `Quest2`, `TargetGroup`, `Creature2`:
////   677 type 32 slots in 522 quests; 380 of them in 306 quests that no Creature2 row links
////   (`Creature2.questAnimStateId`, Prerequisite type 43); of the 380, 47 have the pane group
////   0, 11 have a pane that lists no creature (7 type 9, 3 type 11, 1 type 3) and 322 have a
////   pane that lists a creature.
//// - 15 of the 47 are hidden (flag 8) and required, so each is done with its quest and no
////   stop: QuestObjective 13426, 13839 to 13842, 14698, 16145, 16147, 16508, 16574, 18061,
////   18062, 18168, 18170 and 19001. No spell effect advances one of them.
//// - Quest 3486, objective 4485 (its slot 1): type 32, virtual item 206, count 5, pane group
////   4985 = Creature2 11924 and 11925 (Crystal Guardian, creation type 0). Jabbithole (retail
////   record, 2017): "Collect Loftite Crystal Fragments outside Exo-Lab 729 by jumping into
////   them or by destroying Crystal Guardians".
//// - Jim's decision of 2026-12-06 on the issue: a slot counts only where every unlinked type 32
////   slot of its quest has a pane creature that stands and that the server fights (creation
////   type 0), and a slot a spell effect advances stays with the cast.
//// - A pane that is a type 9 group lists no creature; the creatures whose creature_set value
////   is one of its words are its members (`TargetGroup.type.9`, `0x1403b4a20`). The set rows
////   are the migrated ones.
//// - Quest 7896 objective 14171 and quest 8040 objective 14538 (type 32, pane 7090, a type 9
////   group): Jabbithole's pages of Creature2 56489, 56490, 38079, 38082 and 38083 name the
////   quest "Xenophobia" among their quests (retail record, 2017).
//// - The goal texts of 7911, 14171 and 14538 name their prey (texts 192562, 354601, 369206),
////   and these three are the slots of the 11 whose pane lists no creature that a set row opens.
//// Skipped where `GENESIS_NO_CLIENT=1`.

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/virtual_pane.{
  type Class, type Slot, Counted, DoneWithTheQuest, NamedByCast, NoPane,
  NoPaneCreatureStands, PaneListsNoCreature, Stopped,
}
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, TargetGroupId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/table/target_group as target_group_table
import genesis_prime/data/world/target_group
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/quest/objective_action
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/quest_row
import gleam/int
import gleam/list
import gleam/set
import support/client_tables
import support/creature_set_support
import support/quest_plan_support
import tools/owned_test
import unitest

/// One type 32 slot of a quest no creature links, read from the tables without the rule: its
/// quest, its index, its QuestObjective id and its reward pane group.
type Found {
  Found(quest_id: Int, index: Int, objective_id: Int, pane: Int)
}

/// The hidden required unlinked slots with no reward pane.
const done_with_their_quest = [
  13_426, 13_839, 13_840, 13_841, 13_842, 14_698, 16_145, 16_147, 16_508, 16_574,
  18_061, 18_062, 18_168, 18_170, 19_001,
]

/// Every type 32 slot of the quests' objectives, each with whether a Creature2 row links it.
fn type_32_slots(tables tables: table_store.Tables) -> List(#(Found, Bool)) {
  quest2.all(tables)
  |> list.flat_map(fn(quest) {
    let assert Ok(read) =
      quest_row.quest_of(tables:, id: quest2.id(quest).value)
    list.index_map(read.objectives, fn(objective, index) {
      #(read, index, objective)
    })
  })
  |> list.filter_map(fn(found) {
    let #(quest, index, objective) = found
    case objective.kind {
      objective_kind.CollectVirtualItem(_) ->
        Ok(#(
          Found(
            quest_id: quest.id,
            index:,
            objective_id: objective.objective_id,
            pane: objective.reward_pane,
          ),
          objective_link.is_linked(tables:, quest_id: quest.id, index:),
        ))
      _ -> Error(Nil)
    }
  })
}

/// Every type 32 slot of the quests' objectives that no Creature2 row links.
fn unlinked(tables tables: table_store.Tables) -> List(Found) {
  list.filter_map(type_32_slots(tables:), fn(slot) {
    case slot.1 {
      False -> Ok(slot.0)
      True -> Error(Nil)
    }
  })
}

fn quests_of(found found: List(Found)) -> Int {
  list.map(found, fn(slot) { slot.quest_id }) |> list.unique |> list.length
}

/// The class the rule gave the slot found, or Error(Nil) when it left it out.
fn class_in(slots slots: List(Slot), found found: Found) -> Result(Class, Nil) {
  case
    list.find(slots, fn(slot) {
      slot.quest_id == found.quest_id && slot.objective_id == found.objective_id
    })
  {
    Ok(slot) -> Ok(slot.class)
    Error(Nil) -> Error(Nil)
  }
}

pub fn the_clients_unlinked_type_32_slots_fall_into_the_gates_classes_by_their_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let every_slot = list.map(type_32_slots(tables:), fn(slot) { slot.0 })
  assert list.length(every_slot) == 677
    as "677 type 32 slots in the quests' objectives"
  assert quests_of(found: every_slot) == 522
    as "those 677 slots are in 522 quests"
  let slots = unlinked(tables:)
  assert list.length(slots) == 380
    as "380 type 32 slots in the quests' objectives have no creature linking them"
  assert quests_of(found: slots) == 306 as "those 380 slots are in 306 quests"
  // Every creature stands, so no slot stops for want of a standing creature: each slot's class
  // follows from its pane and from whether a spell effect advances it.
  let everyone = quest_plan_support.everyone_spawned(tables:)
  let given =
    virtual_pane.counted(
      tables:,
      standing: everyone,
      sets: creature_set.none(),
      touched: set.new(),
    )
  assert list.length(given) == 380
    as "the rule classes each of the 380 slots, no more and no fewer"
  let no_pane = list.filter(slots, fn(slot) { slot.pane == 0 })
  assert list.length(no_pane) == 47 as "47 of the slots have the pane group 0"
  let lists_none =
    list.filter(slots, fn(slot) {
      slot.pane != 0
      && target_group.listed_creatures(tables:, group: slot.pane) == []
    })
  assert list.length(lists_none) == 11
    as "11 slots have a pane that lists no creature"
  let lists_none_of_type = fn(type_number) {
    list.count(lists_none, fn(slot) {
      let assert Ok(row) =
        target_group_table.get(tables:, id: TargetGroupId(slot.pane))
        as "a slot's pane group has a TargetGroup row"
      row.type_ == type_number
    })
  }
  assert lists_none_of_type(9) == 7
    as "7 of the slots whose pane lists no creature have a type 9 pane"
  assert lists_none_of_type(11) == 3 as "3 of them have a type 11 pane"
  assert lists_none_of_type(3) == 1 as "1 of them has a type 3 pane"
  let lists_some =
    list.filter(slots, fn(slot) {
      slot.pane != 0
      && target_group.listed_creatures(tables:, group: slot.pane) != []
    })
  assert list.length(lists_some) == 322
    as "322 slots have a pane that lists a creature"
  let named = fn(slot: Found) {
    objective_action.by_effect(
      tables:,
      quest_id: slot.quest_id,
      index: slot.index,
    )
  }
  list.each(no_pane, fn(slot) {
    let expected = case
      list.contains(done_with_their_quest, slot.objective_id),
      named(slot)
    {
      True, _ -> DoneWithTheQuest
      False, True -> Stopped(NamedByCast)
      False, False -> Stopped(NoPane)
    }
    assert class_in(slots: given, found: slot) == Ok(expected)
      as "a slot with no pane group is done with its quest when it is hidden and required, and else stopped for it (or for the cast that advances it)"
  })
  let done_with =
    list.filter(no_pane, fn(slot) {
      list.contains(done_with_their_quest, slot.objective_id)
    })
  assert list.length(done_with) == 15
    as "15 of the slots with no pane group are done with their quest"
  assert !list.any(done_with, named)
    as "no spell effect advances one of them: none has a source"
  list.each(lists_none, fn(slot) {
    assert class_in(slots: given, found: slot)
      == Ok(
        Stopped(case named(slot) {
          True -> NamedByCast
          False -> PaneListsNoCreature
        }),
      )
      as "a slot whose pane lists no creature is stopped for it (or for the cast)"
  })
  list.each(lists_some, fn(slot) {
    let assert Ok(class) = class_in(slots: given, found: slot)
      as "the rule lists a slot whose pane lists a creature"
    // A creature the Creature2 table lacks has no stored spawn row, so it never stands: the one
    // such pane is quest 5748's slot 0 (objective 8584), whose pane 3230 lists Creature2 25151.
    let none_has_a_row =
      list.all(
        target_group.listed_creatures(tables:, group: slot.pane),
        fn(creature) { !set.contains(everyone, creature) },
      )
    assert class != Stopped(NoPane) && class != Stopped(PaneListsNoCreature)
      as "a pane that lists a creature stops for neither of those"
    assert { class == Stopped(NoPaneCreatureStands) }
      == { none_has_a_row && !named(slot) }
      as "a pane stops for want of a standing creature only where none of its creatures has a Creature2 row"
    assert { class == Stopped(NamedByCast) } == named(slot)
      as "a slot stops for the cast exactly where a spell effect advances it"
  })
  let without_a_row =
    list.filter(given, fn(slot) { slot.class == Stopped(NoPaneCreatureStands) })
  assert list.map(without_a_row, fn(slot) {
      #(slot.quest_id, slot.objective_id)
    })
    == [#(5748, 8584)]
    as "with every Creature2 row standing, one slot stops for want of a standing creature: quest 5748's, whose pane 3230 lists only Creature2 25151, which the table lacks"
}

pub fn quest_3486_slot_1_is_counted_when_a_crystal_guardian_stands_and_stopped_when_none_does_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let slot_1 = Found(quest_id: 3486, index: 1, objective_id: 4485, pane: 4985)
  assert list.contains(unlinked(tables:), slot_1)
    as "objective 4485 is quest 3486's slot 1, a type 32 slot no creature links, with the pane 4985"
  assert target_group.listed_creatures(tables:, group: 4985) == [11_924, 11_925]
    as "pane 4985 lists Creature2 11924 and 11925"
  assert class_in(
      slots: virtual_pane.counted(
        tables:,
        standing: set.new(),
        sets: creature_set.none(),
        touched: set.new(),
      ),
      found: slot_1,
    )
    == Ok(Stopped(NoPaneCreatureStands))
    as "no creature stands: the slot is stopped for it"
  assert class_in(
      slots: virtual_pane.counted(
        tables:,
        standing: set.from_list([11_925]),
        sets: creature_set.none(),
        touched: set.new(),
      ),
      found: slot_1,
    )
    == Ok(Counted)
    as "a Crystal Guardian (11925) stands: the slot counts"
}

pub fn for_any_standing_set_the_counted_slots_hold_the_gate_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let slots = unlinked(tables:)
  let pane_creatures =
    list.flat_map(slots, fn(slot) {
      target_group.listed_creatures(tables:, group: slot.pane)
    })
    |> list.unique
    |> list.sort(int.compare)
  let every_third =
    list.index_map(pane_creatures, fn(creature, position) {
      #(creature, position)
    })
    |> list.filter_map(fn(pair) {
      case pair.1 % 3 == 0 {
        True -> Ok(pair.0)
        False -> Error(Nil)
      }
    })
  list.each(
    [
      #("every pane creature", pane_creatures),
      #("every third pane creature by id", every_third),
      #("no creature", []),
    ],
    fn(planted) {
      let standing = set.from_list(planted.1)
      let given =
        virtual_pane.counted(
          tables:,
          standing:,
          sets: creature_set.none(),
          touched: set.new(),
        )
      let counted_found =
        list.filter(slots, fn(slot) {
          class_in(slots: given, found: slot) == Ok(Counted)
        })
      assert list.length(given) == list.length(slots)
        as { planted.0 <> ": the rule classes each unlinked type 32 slot" }
      assert { planted.1 == [] } == { counted_found == [] }
        as { planted.0 <> ": a counted slot needs a creature standing" }
      list.each(counted_found, fn(slot) {
        let fought_and_standing =
          list.filter(
            target_group.listed_creatures(tables:, group: slot.pane),
            fn(creature) {
              set.contains(standing, creature)
              && case creature2.get(tables, Creature2Id(creature)) {
                Ok(row) ->
                  row.creation_type_enum == 0
                  || harvest_node.is_plant(tables:, creature: row)
                Error(Nil) -> False
              }
            },
          )
        assert fought_and_standing != []
          as {
            planted.0
            <> ": counted slot "
            <> int.to_string(slot.objective_id)
            <> " lists a creature that stands and that the server fights, or a plant"
          }
        assert !objective_action.by_effect(
          tables:,
          quest_id: slot.quest_id,
          index: slot.index,
        )
          as {
            planted.0 <> ": a counted slot is not one a spell effect advances"
          }
        let siblings =
          list.filter(slots, fn(other) { other.quest_id == slot.quest_id })
        assert list.all(siblings, fn(other) {
          let class = class_in(slots: given, found: other)
          class == Ok(Counted) || class == Ok(DoneWithTheQuest)
        })
          as {
            planted.0
            <> ": every unlinked type 32 slot of quest "
            <> int.to_string(slot.quest_id)
            <> " is counted, or done with the quest, with slot "
            <> int.to_string(slot.objective_id)
          }
      })
    },
  )
}

pub fn a_kill_of_each_creature_the_retail_pages_name_counts_for_xenophobia_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let sets =
    creature_set.taken_of(rows: creature_set_support.migrated_rows(), tables:)
  let named = [56_489, 56_490, 38_079, 38_082, 38_083]
  let scripts =
    objective.ScriptRows(
      ..objective.no_rows(),
      virtual_panes: virtual_pane.objectives(slots: virtual_pane.counted(
        tables:,
        standing: set.from_list(named),
        sets:,
        touched: set.new(),
      )),
    )
  list.each([#(7896, 14_171), #(8040, 14_538)], fn(goal) {
    let #(quest_id, objective_id) = goal
    let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
      as "the client's Quest2 holds the quest"
    let assert [slot] = quest.objectives as "the quest is its one collect goal"
    assert slot.objective_id == objective_id as "the goal is the one named"
    list.each(named, fn(creature) {
      let unit =
        creature_set_support.unit_of(
          tables:,
          creature:,
          set_id: creature_set.value_of(sets:, creature2_id: creature),
        )
      assert creature_set_support.counted(
        tables:,
        unit:,
        quest: quest_id,
        index: 0,
        objective: slot,
        scripts:,
      )
        as {
          "a kill of Creature2 "
          <> int.to_string(creature)
          <> " counts for objective "
          <> int.to_string(objective_id)
        }
    })
  })
}

pub fn the_goals_whose_pane_lists_no_creature_are_opened_only_by_a_set_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let sets =
    creature_set.taken_of(rows: creature_set_support.migrated_rows(), tables:)
  let everyone = quest_plan_support.everyone_spawned(tables:)
  let lists_none =
    list.filter(unlinked(tables:), fn(slot) {
      slot.pane != 0
      && target_group.listed_creatures(tables:, group: slot.pane) == []
    })
  assert list.length(lists_none) == 11
    as "11 slots have a pane that lists no creature"
  let without =
    virtual_pane.counted(
      tables:,
      standing: everyone,
      sets: creature_set.none(),
      touched: set.new(),
    )
  list.each(lists_none, fn(slot) {
    assert class_in(slots: without, found: slot) != Ok(Counted)
      as "with no set row none of them is counted"
  })
  let with_rows =
    virtual_pane.counted(tables:, standing: everyone, sets:, touched: set.new())
  let #(opened, kept) =
    list.partition(lists_none, fn(slot) {
      class_in(slots: with_rows, found: slot) == Ok(Counted)
    })
  assert list.map(opened, fn(slot) { slot.objective_id })
    |> list.sort(int.compare)
    == [7911, 14_171, 14_538]
    as "the set rows open the three goals whose text names their prey"
  assert list.map(kept, fn(slot) { slot.quest_id })
    |> list.sort(int.compare)
    == [7992, 8016, 8065, 8066, 9284, 10_063, 10_064, 10_104]
    as "the other eight are not opened"
  list.each(kept, fn(slot) {
    assert class_in(slots: with_rows, found: slot)
      == class_in(slots: without, found: slot)
      as "each stays stopped with the same reason"
  })
}
