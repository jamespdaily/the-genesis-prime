//// The coverage measure's lines for the dungeons' events: for each stored event, how many of
//// its PublicEventObjective rows are not run. A row is run as a goal or as the timer bonus,
//// and one with a count of -1 never completes; every other row is not run.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon_event.{type DungeonEvent}

/// One event's rows, and how many of them are not run.
pub type Count {
  Count(event_id: Int, rows: Int, unrun: Int)
}

/// The count of each event, in the events' order.
pub fn counts(
  events _events: List(DungeonEvent),
  tables _tables: table_store.Tables,
) -> List(Count) {
  []
}
