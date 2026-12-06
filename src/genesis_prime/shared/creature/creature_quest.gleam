//// The quests a creature gives and receives, read from its Creature2 columns
//// questIdGiven00 to 24 and questIdReceive00 to 24.

import genesis_prime/data/table/creature2.{type Creature2}
import gleam/list

/// The quests the creature gives and receives, by quest id, in the order of its
/// Creature2 columns questIdGiven00 to 24 and questIdReceive00 to 24; 0 is an empty
/// column.
pub fn quest_ids(row: Creature2) -> List(Int) {
  list.append(given_quest_ids(row), received_quest_ids(row))
}

/// Whether the creature gives or receives a quest: any of its columns questIdGiven00 to 24
/// and questIdReceive00 to 24 holds a quest id (is not 0).
pub fn gives_or_receives_quest(row: Creature2) -> Bool {
  list.any(quest_ids(row), fn(id) { id != 0 })
}

/// The quests the creature gives, by quest id, in the order of its Creature2
/// columns questIdGiven00 to 24; 0 is an empty column.
pub fn given_quest_ids(row: Creature2) -> List(Int) {
  [
    row.quest_id_given00,
    row.quest_id_given01,
    row.quest_id_given02,
    row.quest_id_given03,
    row.quest_id_given04,
    row.quest_id_given05,
    row.quest_id_given06,
    row.quest_id_given07,
    row.quest_id_given08,
    row.quest_id_given09,
    row.quest_id_given10,
    row.quest_id_given11,
    row.quest_id_given12,
    row.quest_id_given13,
    row.quest_id_given14,
    row.quest_id_given15,
    row.quest_id_given16,
    row.quest_id_given17,
    row.quest_id_given18,
    row.quest_id_given19,
    row.quest_id_given20,
    row.quest_id_given21,
    row.quest_id_given22,
    row.quest_id_given23,
    row.quest_id_given24,
  ]
}

/// The quests the creature receives, by quest id, in the order of its Creature2
/// columns questIdReceive00 to 24; 0 is an empty column.
pub fn received_quest_ids(row: Creature2) -> List(Int) {
  [
    row.quest_id_receive00,
    row.quest_id_receive01,
    row.quest_id_receive02,
    row.quest_id_receive03,
    row.quest_id_receive04,
    row.quest_id_receive05,
    row.quest_id_receive06,
    row.quest_id_receive07,
    row.quest_id_receive08,
    row.quest_id_receive09,
    row.quest_id_receive10,
    row.quest_id_receive11,
    row.quest_id_receive12,
    row.quest_id_receive13,
    row.quest_id_receive14,
    row.quest_id_receive15,
    row.quest_id_receive16,
    row.quest_id_receive17,
    row.quest_id_receive18,
    row.quest_id_receive19,
    row.quest_id_receive20,
    row.quest_id_receive21,
    row.quest_id_receive22,
    row.quest_id_receive23,
    row.quest_id_receive24,
  ]
}

/// The distinct quests the creature receives: `received_quest_ids` without its empty columns
/// and without a quest repeated in two columns.
pub fn distinct_received_quest_ids(row: Creature2) -> List(Int) {
  received_quest_ids(row)
  |> list.filter(fn(quest_id) { quest_id != 0 })
  |> list.unique
}
