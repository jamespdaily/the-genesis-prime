//// The communicator calls only the server starts: a CommunicatorMessages row whose flags
//// have bit 1 is never fired by the client itself, so the server sends it (message
//// 0x757) when the player enters the row's zone.

import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/table/loader/store as table_store

/// A row the server starts, with the zone it rings in or why it never rings.
pub type Call {
  Call(row_id: Int, quest_id: Int, outcome: Outcome)
}

pub type Outcome {
  /// The row rings on entering this zone or a zone below it.
  Rings(zone_id: Int)
  Silent(reason: Silence)
}

/// Why a row that delivers a quest never rings.
pub type Silence {
  /// The quest it delivers has no Quest2 row.
  NoQuestRow
  /// The row's creature does not give the quest.
  NotAGiver
  /// Neither the row nor its quest names a zone.
  NoZone
}

/// Every row the server starts that delivers a quest, in row id order.
pub fn server_started(tables _tables: table_store.Tables) -> List(Call) {
  []
}

/// The ids of the rows to ring for a player in this zone chain, in row id order.
pub fn calls_due(
  tables _tables: table_store.Tables,
  log _log: QuestLog,
  zone_chain _zone_chain: List(Int),
) -> List(Int) {
  []
}
