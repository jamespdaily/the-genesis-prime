//// The coverage measure's count of the rows each dungeon event does not run
//// (`tools/coverage/dungeon_unrun`). Infestation's event (PublicEvent 95) has 12 objective
//// rows, none with a count of -1; Kel Voreth's (161) has 24, one of which, 1695, does, and
//// Stormtalon's Lair's (145), the Sanctuary's (166) and Skullcano's (148) each have one too.

import genesis_prime/data/table/id.{PublicEventId}
import gleam/list
import support/dungeon_content
import support/fixture_tables
import tools/coverage/dungeon_unrun.{Count}
import tools/owned_test

pub fn the_measure_counts_the_event_rows_no_goal_runs_test() -> Nil {
  use <- owned_test.run(5000)
  let events = dungeon_content.records().events
  let of = fn(event_id) {
    let assert Ok(record) =
      list.find(events, fn(record) {
        record.event_id == PublicEventId(event_id)
      })
    record
  }
  // Infestation runs seven goals and a timer; Kel Voreth eleven goals and a timer.
  assert dungeon_unrun.counts(
      events: [of(95), of(161)],
      tables: fixture_tables.shared(),
    )
    == [Count(event_id: 95, rows: 12, unrun: 4), Count(161, 24, 11)]
    as "a row no goal or timer runs is counted, and a row of count -1 is not"
  // Stormtalon's Lair, the Sanctuary and Skullcano, by the rows of their events.
  assert dungeon_unrun.counts(
      events: [of(145), of(166), of(148)],
      tables: fixture_tables.shared(),
    )
    |> list.map(fn(count) { #(count.event_id, count.unrun) })
    == [#(145, 15), #(166, 24), #(148, 19)]
}
