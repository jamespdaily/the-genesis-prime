//// A creature the server shows a player by a gate of its own, in place of its Creature2
//// row's visibility prerequisite: where the row names none and a quest needs the creature
//// away, and where the row's own gate can never hold for the quest it serves.
////
//// ```
//// spawn gate ─▶ PrerequisiteId -creature ─▶ a row of conditions the server holds
//// ─▶ loaded, checked and hidden as any visibility prerequisite of the client's
//// ```
////
//// - **Brinlanya Moonstone** (Creature2 31923), the server's guess: she is shown once the
////   goal of quest 6810's data device (its objective of index 0, a condition of type 68) is
////   done, and stays shown after the quest is completed. The device's Prerequisite 11604
////   opens only while the player holds no unit of her within 128 m, so a player shown her
////   before the data is taken could never take it. No client row and no retail record says
////   when she appears. The lead is bezgelor, which gates her on the same quest and shows her
////   only while the quest's kill goal is open; this server does not hide her after the kill
////   or the hand-in. Giving the quest up hides her, as the goal is then not done.
//// - **Marcel Vinos** (Creature2 41904) receives quest 7176. His Prerequisite 16469 asks
////   that quests 7173, 7174 and 7175 are not completed, which 7176 needs completed, so no
////   player on the quest could see him. He is shown while 7176 is achieved (state 2) or
////   completed (state 3), conditions of type 6, the opposite of the gate of Creature2 34746,
////   who gives it (Prerequisite 16476), so one of the two stands. That he stays once the
////   quest is handed in is a guess. The lead is bezgelor, which shows him to whoever no
////   longer sees the giver.

import genesis_prime/data/table/id.{type PrerequisiteId, PrerequisiteId}
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/shared/quest/prerequisite
import gleam/result

const brinlanya_moonstone = 31_923

const marcel_vinos = 41_904

/// One condition of a gate, which compares equal (comparison 1): its Prerequisite type, the
/// quest it names and its value. Type 0 is no condition.
type Condition {
  Condition(type_id: Int, quest_id: Int, value: Int)
}

const no_condition = Condition(type_id: 0, quest_id: 0, value: 0)

/// The gate the server gives the creature of this Creature2 id; none for any other.
pub fn gate_of(creature_id creature_id: Int) -> Result(PrerequisiteId, Nil) {
  row_for(creature_id) |> result.map(fn(row) { PrerequisiteId(row.id) })
}

/// The client's lookups, with the rows of the server's gates read beside the table's.
pub fn lookups(client client: prerequisite.Lookups) -> prerequisite.Lookups {
  prerequisite.Lookups(..client, rows: fn(id: PrerequisiteId) {
    case row_for(0 - id.value) {
      Ok(row) -> Ok(row)
      Error(Nil) -> client.rows(id)
    }
  })
}

/// The server's gate row of the creature. Its id is the negative of the creature's, so no
/// row of the client's Prerequisite table has it.
fn row_for(creature_id: Int) -> Result(prerequisite_table.Prerequisite, Nil) {
  case creature_id {
    id if id == brinlanya_moonstone ->
      Ok(row(
        creature_id:,
        flags: 0,
        first: Condition(type_id: 68, quest_id: 6810, value: 0),
        second: no_condition,
      ))
    id if id == marcel_vinos ->
      // Flags 1: any one condition is enough.
      Ok(row(
        creature_id:,
        flags: 1,
        first: Condition(type_id: 6, quest_id: 7176, value: 2),
        second: Condition(type_id: 6, quest_id: 7176, value: 3),
      ))
    _ -> Error(Nil)
  }
}

fn row(
  creature_id creature_id: Int,
  flags flags: Int,
  first first: Condition,
  second second: Condition,
) -> prerequisite_table.Prerequisite {
  let comparison = fn(condition: Condition) {
    case condition.type_id {
      0 -> 0
      _ -> 1
    }
  }
  prerequisite_table.Prerequisite(
    id: 0 - creature_id,
    flags:,
    prerequisite_type_id0: first.type_id,
    prerequisite_type_id1: second.type_id,
    prerequisite_type_id2: 0,
    prerequisite_comparison_id0: comparison(first),
    prerequisite_comparison_id1: comparison(second),
    prerequisite_comparison_id2: 0,
    object_id0: first.quest_id,
    object_id1: second.quest_id,
    object_id2: 0,
    value0: first.value,
    value1: second.value,
    value2: 0,
    localized_text_id_failure: 0,
  )
}
