//// What a death takes from the gear a player wears.

import genesis_prime/data/message/combat_log
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type DurabilityChange, type HeldItem}

/// The changes a death makes to `items`.
pub fn taken(
  tables _tables: table_store.Tables,
  items _items: List(HeldItem),
  percent _percent: Int,
) -> List(DurabilityChange) {
  []
}

/// The combat log line of a death's loss.
pub fn loss_frame(unit_id _unit_id: Int, amount _amount: Float) -> Frame {
  Frame(message_id: combat_log.message_id, body: <<>>)
}
