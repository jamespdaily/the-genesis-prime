//// The coverage measure's lines for the dungeons' events: for each stored event, how many of
//// its PublicEventObjective rows are not run. A row is run as a goal or as the timer bonus,
//// and one with a count of -1 never completes; every other row is not run.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/world/dungeon_event.{type DungeonEvent}
import gleam/int
import gleam/list
import gleam/set
import gleam/string

/// One event's rows, and how many of them are not run.
pub type Count {
  Count(event_id: Int, rows: Int, unrun: Int)
}

/// The count of each event, in the events' order.
pub fn counts(
  events events: List(DungeonEvent),
  tables tables: table_store.Tables,
) -> List(Count) {
  let rows = public_event_objective.all(tables)
  use record <- list.map(events)
  let own =
    list.filter(rows, fn(row) { row.public_event_id == record.event_id.value })
  let run =
    set.from_list([
      record.timer.objective.value,
      ..list.map(dungeon_event.goals(record), fn(goal) { goal.objective.value })
    ])
  Count(
    event_id: record.event_id.value,
    rows: list.length(own),
    unrun: list.count(own, fn(row) {
      row.count != -1 && !set.contains(run, row.id)
    }),
  )
}

/// The measure's section of the counts.
pub fn report(counts counts: List(Count)) -> String {
  string.join(
    [
      "Dungeon events, objective rows not run, so the tracker shows none of them, which is a guess of what a player should see:",
      ..list.map(counts, fn(count) {
        "- PublicEvent "
        <> int.to_string(count.event_id)
        <> ": "
        <> int.to_string(count.unrun)
        <> " of "
        <> int.to_string(count.rows)
        <> " rows"
      })
    ],
    "\n",
  )
}
