//// A creature the server shows a player only once a goal of a quest is done, where her
//// Creature2 row names no visibility prerequisite and the quest needs her away before that.
////
//// The server's guess, for Brinlanya Moonstone (Creature2 31923): she is shown once the
//// goal of quest 6810's data device (its objective of index 0) is done, and stays shown
//// after the quest is completed. The device's Prerequisite 11604 opens only while the player
//// holds no unit of her within 128 m, so a player shown her before the data is taken could
//// never take it. No client row and no retail record says when she appears. The lead is
//// bezgelor, which gates her on the same quest and shows her only while the quest's kill
//// goal is open; this server does not hide her after the kill or the hand-in. Giving the
//// quest up hides her, as the goal is then not done.
////
//// ```
//// spawn gate ─▶ PrerequisiteId -31923 ─▶ a row of type 68 (objective done) the server holds
//// ─▶ loaded, checked and hidden as any visibility prerequisite of the client's
//// ```

import genesis_prime/data/table/id.{type PrerequisiteId, PrerequisiteId}
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/shared/quest/prerequisite

const brinlanya_moonstone = 31_923

/// Negative, so no row of the client's Prerequisite table has it.
const brinlanya_gate = -31_923

/// The gate the server gives the creature of this Creature2 id; none for any other.
pub fn gate_of(creature_id creature_id: Int) -> Result(PrerequisiteId, Nil) {
  case creature_id == brinlanya_moonstone {
    True -> Ok(PrerequisiteId(brinlanya_gate))
    False -> Error(Nil)
  }
}

/// The client's lookups, with the rows of the server's gates read beside the table's.
pub fn lookups(client client: prerequisite.Lookups) -> prerequisite.Lookups {
  prerequisite.Lookups(..client, rows: fn(id) {
    case id == PrerequisiteId(brinlanya_gate) {
      True ->
        Ok(prerequisite_table.Prerequisite(
          id: brinlanya_gate,
          flags: 0,
          prerequisite_type_id0: 68,
          prerequisite_type_id1: 0,
          prerequisite_type_id2: 0,
          prerequisite_comparison_id0: 1,
          prerequisite_comparison_id1: 0,
          prerequisite_comparison_id2: 0,
          object_id0: 6810,
          object_id1: 0,
          object_id2: 0,
          value0: 0,
          value1: 0,
          value2: 0,
          localized_text_id_failure: 0,
        ))
      False -> client.rows(id)
    }
  })
}
