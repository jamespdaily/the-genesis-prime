//// The type 32 objectives (a virtual item) of the client's quests that no creature links, by
//// what the server does for them: counted by a kill of a creature of the slot's reward pane,
//// or stopped with a reason.
////
//// The measure asks `virtual_pane.counted`, the rule the load puts the counted set from, so
//// it cannot disagree with it. A slot is Counted only where a pane creature stands, so the
//// measure takes the Creature2 ids that have a stored spawn row.

import genesis_prime/character/quest/virtual_pane.{type Slot, type Stop}
import genesis_prime/data/table/loader/store
import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string

/// What the measure found: every unlinked type 32 slot with its class.
pub type Report {
  Report(slots: List(Slot))
}

/// The measure over the loaded tables, for the creatures that stand.
pub fn measure(
  tables tables: store.Tables,
  standing standing: Set(Int),
) -> Report {
  Report(slots: virtual_pane.counted(tables:, standing:))
}

/// How many slots the server counts.
pub fn counted_slots(report report: Report) -> Int {
  list.length(counted(report:))
}

/// How many quests hold a slot the server counts.
pub fn counted_quests(report report: Report) -> Int {
  quests_of(slots: counted(report:))
}

/// How many slots are stopped for this reason.
pub fn stopped(report report: Report, stop stop: Stop) -> Int {
  list.count(report.slots, fn(slot) { slot.class == virtual_pane.Stopped(stop) })
}

fn counted(report report: Report) -> List(Slot) {
  list.filter(report.slots, fn(slot) { slot.class == virtual_pane.Counted })
}

/// The measure as the coverage output prints it.
pub fn render(report report: Report) -> String {
  string.join(
    [
      "Virtual-item slots no creature links: "
        <> int.to_string(list.length(report.slots))
        <> " slots of type 32; the server counts "
        <> int.to_string(counted_slots(report:))
        <> " of them in "
        <> int.to_string(counted_quests(report:))
        <> " quests, by a kill of a creature of the reward pane, and stops the others:",
      ..list.map(virtual_pane.every_stop, fn(stop) {
        "- "
        <> virtual_pane.label(stop:)
        <> ": "
        <> int.to_string(stopped(report:, stop:))
        <> " slots"
      })
    ],
    "\n",
  )
}

/// The slots the stored rows count that the spawns the load starts would not: a stored row of a
/// pane creature stands for the load's counted set, but a row `spawn.select` leaves out puts
/// no creature in the world to kill.
pub fn render_difference(
  tables tables: store.Tables,
  stored stored: Set(Int),
  started started: Set(Int),
) -> String {
  let by_rows = counted(report: measure(tables:, standing: stored))
  let by_starts =
    virtual_pane.objectives(
      slots: counted(report: measure(tables:, standing: started)),
    )
  let only_stored =
    list.filter(by_rows, fn(slot) {
      !set.contains(by_starts, slot.objective_id)
    })
  "Virtual-item slots a stored row counts that no spawn the load starts stands for: "
  <> int.to_string(list.length(only_stored))
  <> " of the "
  <> int.to_string(list.length(by_rows))
  <> " slots, in "
  <> int.to_string(quests_of(slots: only_stored))
  <> " quests"
}

fn quests_of(slots slots: List(Slot)) -> Int {
  list.map(slots, fn(slot) { slot.quest_id })
  |> list.unique
  |> list.length
}
