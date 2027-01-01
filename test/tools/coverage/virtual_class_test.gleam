//// The coverage measure of the type 32 slots no creature links (`tools/coverage/virtual_class`)
//// prints the counts of the slots the rule gave (`genesis_prime/character/quest/virtual_pane`:
//// the function the load puts the counted set from). The test reads the print, not the rule;
//// the rule's own cases are tested with it. Expected values come from these places.
//// - Jim's decision of 2026-12-06 on the issue: a slot counts only where a creature of its
////   reward pane stands (a stored `spawn` row); with none standing no slot counts.
//// - Quest 3486's slot 1 (QuestObjective 4485, type 32, pane 4985 = Creature2 11924 and 11925;
////   the fixture holds Creature2 11925 of creation type 0): the slot that counts once a Crystal
////   Guardian stands, and that is stopped for want of a standing creature while none does.
//// - The numbers in each print are counted here from the slots the rule gave, by the class of
////   each slot.
//// The type 4 measure does the same (`collect_class` asks `collect_source`).

import genesis_prime/character/quest/virtual_pane.{
  type Slot, Counted, DoneWithTheQuest, NoPaneCreatureStands, Slot, Stopped,
}
import genesis_prime/shared/creature/creature_set
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import support/fixture_tables
import tools/coverage/virtual_class
import tools/owned_test

/// How many quests hold a slot of the given slots.
fn quests_of(slots slots: List(Slot)) -> Int {
  list.map(slots, fn(slot) { slot.quest_id }) |> list.unique |> list.length
}

pub fn the_measure_classes_each_unlinked_type_32_slot_by_the_gates_own_function_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // A Crystal Guardian stands: quest 3486's slot counts, and the print counts it.
  let standing = set.from_list([11_925])
  let given =
    virtual_pane.counted(
      tables:,
      standing:,
      sets: creature_set.none(),
      touched: set.new(),
    )
  assert list.contains(
    given,
    Slot(quest_id: 3486, index: 1, objective_id: 4485, class: Counted),
  )
    as "with a Crystal Guardian standing the rule counts quest 3486's slot 1"
  let printed = virtual_class.render(slots: given)
  assert !string.contains(printed, "the server counts 0 of them")
    as "the print counts a slot where a Crystal Guardian stands"
  // Nothing stands: no slot counts, and the print puts quest 3486's slot 1 under the one stop
  // only the spawns decide.
  let none =
    virtual_pane.counted(
      tables:,
      standing: set.new(),
      sets: creature_set.none(),
      touched: set.new(),
    )
  assert list.contains(
    none,
    Slot(
      quest_id: 3486,
      index: 1,
      objective_id: 4485,
      class: Stopped(NoPaneCreatureStands),
    ),
  )
    as "with no creature standing the rule stops quest 3486's slot 1 for want of one"
  let printed_none = virtual_class.render(slots: none)
  assert string.contains(
    printed_none,
    "the server counts 0 of them in 0 quests",
  )
    as "with no creature standing the print counts no slot"
  assert !string.contains(
    printed_none,
    virtual_pane.label(stop: NoPaneCreatureStands) <> ": 0 slots",
  )
    as "the print stops at least quest 3486's slot 1 for want of a standing creature"
  // The print states the rule's numbers, for both inputs.
  list.each([standing, set.new()], fn(standing) {
    let given =
      virtual_pane.counted(
        tables:,
        standing:,
        sets: creature_set.none(),
        touched: set.new(),
      )
    let counted = list.filter(given, fn(slot) { slot.class == Counted })
    let printed = virtual_class.render(slots: given)
    assert string.contains(
      printed,
      int.to_string(list.length(given))
        <> " slots of type 32; the server counts "
        <> int.to_string(list.length(counted))
        <> " of them in "
        <> int.to_string(quests_of(slots: counted))
        <> " quests",
    )
      as "the print gives the rule's number of slots, of counted slots and of their quests"
    let stopped_counts =
      list.map(virtual_pane.every_stop, fn(stop) {
        let count = list.count(given, fn(slot) { slot.class == Stopped(stop) })
        assert string.contains(
          printed,
          virtual_pane.label(stop:) <> ": " <> int.to_string(count) <> " slots",
        )
          as {
            "the print gives the rule's slots stopped for: "
            <> virtual_pane.label(stop:)
          }
        count
      })
    let done_with =
      list.count(given, fn(slot) { slot.class == DoneWithTheQuest })
    assert done_with > 0
      as "the fixture holds hidden slots with no pane, such as 13426"
    assert string.contains(
      printed,
      "finishes " <> int.to_string(done_with) <> " with their quest",
    )
      as "the print gives the rule's slots done with their quest"
    assert list.length(given)
      == list.length(counted) + done_with + int.sum(stopped_counts)
      as "the print's classes cover every class the rule gives a slot"
  })
}
