//// The type 32 objectives (a virtual item) of the client's quests that no creature links, by
//// what the server does for them: counted by a kill or a press of a creature of the slot's
//// reward pane,
//// counted by a move through a creature, finished with the quest, or stopped with a reason.
////
//// The measure prints the classes `virtual_pane.counted` gives, the rule the load puts the
//// counted set from, so it cannot disagree with it. A slot is Counted only where a pane
//// creature stands, so the caller gives the rule the Creature2 ids that have a stored spawn
//// row, and the creature sets, whose creatures are a set pane's.

import genesis_prime/character/quest/virtual_pane.{type Class, type Slot}
import genesis_prime/data/table/loader/store
import genesis_prime/shared/creature/creature_set.{type Sets}
import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string

/// The slots the server counts, by a kill or a press.
fn counted(slots slots: List(Slot)) -> List(Slot) {
  list.filter(slots, fn(slot) {
    slot.class == virtual_pane.Counted || is_pressed(slot:)
  })
}

/// Whether a press counts the slot.
fn is_pressed(slot slot: Slot) -> Bool {
  case slot.class {
    virtual_pane.CountedByPress(..) -> True
    _ -> False
  }
}

/// How many of the slots are of this class.
fn count_of(slots slots: List(Slot), class class: Class) -> Int {
  list.count(slots, fn(slot) { slot.class == class })
}

/// The slots `virtual_pane.counted` gave, as the coverage output prints them: how many are
/// counted and in how many quests, how many of those by a press and in which quests, how many
/// are finished with their quest, how many a move through their creature counts, and how many
/// are stopped for each reason.
pub fn render(slots slots: List(Slot)) -> String {
  let counted = counted(slots:)
  let pressed = list.filter(counted, fn(slot) { is_pressed(slot:) })
  string.join(
    [
      "Virtual-item slots no creature links: "
        <> int.to_string(list.length(slots))
        <> " slots of type 32; the server counts "
        <> int.to_string(list.length(counted))
        <> " of them in "
        <> int.to_string(quests_of(slots: counted))
        <> " quests, "
        <> int.to_string(list.length(pressed))
        <> " of them by a press of a creature of the reward pane and the rest by a kill of one, finishes "
        <> int.to_string(count_of(slots:, class: virtual_pane.DoneWithTheQuest))
        <> " with their quest, leaves "
        <> int.to_string(count_of(slots:, class: virtual_pane.ByTouch))
        <> " to a move through their creature and stops the others:",
      "- a press counts a goal of quests: "
        <> string.join(
        list.map(pressed, fn(slot) { slot.quest_id })
          |> list.unique
          |> list.sort(int.compare)
          |> list.map(int.to_string),
        ", ",
      ),
      ..list.map(virtual_pane.every_stop, fn(stop) {
        "- "
        <> virtual_pane.label(stop:)
        <> ": "
        <> int.to_string(count_of(slots:, class: virtual_pane.Stopped(stop)))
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
  sets sets: Sets,
  touched touched: Set(Int),
) -> String {
  let by_rows =
    counted(slots: virtual_pane.counted(
      tables:,
      standing: stored,
      sets:,
      touched:,
    ))
  let by_starts =
    counted(slots: virtual_pane.counted(
      tables:,
      standing: started,
      sets:,
      touched:,
    ))
    |> list.map(fn(slot) { slot.objective_id })
    |> set.from_list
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
