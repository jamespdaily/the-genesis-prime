//// The coverage measure of the type 32 slots no creature links (`tools/coverage/virtual_class`)
//// counts the slots the server counts and the slots it stops, by the same function the load
//// puts the counted set from (`genesis_prime/character/quest/virtual_pane`). Expected values
//// come from these places.
//// - Jim's decision of 2026-12-06 on the issue: a slot counts only where a creature of its
////   reward pane stands (a stored `spawn` row); with none standing no slot counts.
//// - Quest 3486's slot 1 (QuestObjective 4485, type 32, pane 4985 = Creature2 11924 and 11925;
////   the fixture holds Creature2 11925 of creation type 0): the slot that counts once a Crystal
////   Guardian stands.
//// The type 4 measure does the same (`collect_class` asks `collect_source`).

import genesis_prime/character/quest/virtual_pane.{
  Counted, NoPaneCreatureStands, Slot, Stopped,
}
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import support/fixture_tables
import tools/coverage/virtual_class
import tools/owned_test

pub fn the_measure_classes_each_unlinked_type_32_slot_by_the_gates_own_function_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // A Crystal Guardian stands: quest 3486's slot counts.
  let standing = set.from_list([11_925])
  let report = virtual_class.measure(tables:, standing:)
  assert list.contains(
    report.slots,
    Slot(quest_id: 3486, index: 1, objective_id: 4485, class: Counted),
  )
    as "with a Crystal Guardian standing the measure counts quest 3486's slot 1"
  assert virtual_class.counted_slots(report:) >= 1
    as "at least that slot counts"
  assert virtual_class.counted_quests(report:) >= 1
    as "at least its quest counts"
  // Nothing stands: no slot counts, and the stop only the spawns decide is the one named.
  let empty = virtual_class.measure(tables:, standing: set.new())
  assert virtual_class.counted_slots(report: empty) == 0
    as "with no creature standing no slot counts"
  assert virtual_class.stopped(report: empty, stop: NoPaneCreatureStands) >= 1
    as "quest 3486's slot 1 stops for want of a standing creature"
  assert list.contains(
    empty.slots,
    Slot(
      quest_id: 3486,
      index: 1,
      objective_id: 4485,
      class: Stopped(NoPaneCreatureStands),
    ),
  )
    as "the measure names the stop of quest 3486's slot 1"
  // The numbers equal the gate's own, for both inputs.
  list.each([set.new(), standing], fn(standing) {
    let given = virtual_pane.counted(tables:, standing:)
    let report = virtual_class.measure(tables:, standing:)
    assert virtual_class.counted_slots(report:)
      == list.count(given, fn(slot) { slot.class == Counted })
      as "the measure's counted slots are the gate's"
    assert virtual_class.counted_quests(report:)
      == list.length(
        list.unique(
          list.filter_map(given, fn(slot) {
            case slot.class {
              Counted -> Ok(slot.quest_id)
              Stopped(..) -> Error(Nil)
            }
          }),
        ),
      )
      as "the measure's counted quests are the gate's"
    list.each(virtual_pane.every_stop, fn(stop) {
      assert virtual_class.stopped(report:, stop:)
        == list.count(given, fn(slot) { slot.class == Stopped(stop) })
        as { "the measure's slots stopped for: " <> virtual_pane.label(stop:) }
    })
    assert list.length(given)
      == virtual_class.counted_slots(report:)
      + list.fold(virtual_pane.every_stop, 0, fn(sum, stop) {
        sum + virtual_class.stopped(report:, stop:)
      })
      as "every slot is counted or stopped for one named reason"
    let printed = virtual_class.render(report:)
    assert string.contains(
      printed,
      int.to_string(list.length(given)) <> " slots of type 32",
    )
      as "the print gives the number of slots"
    list.each(virtual_pane.every_stop, fn(stop) {
      assert string.contains(printed, virtual_pane.label(stop:))
        as "the print names each stop"
    })
  })
}
