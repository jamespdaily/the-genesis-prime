//// Which row an error-level log line flags: the row whose press's window it was written in, and
//// no other. The sweep reads the node's log (`crash`) between its frames, so a line written while
//// a press waits for its answer is that press's, and a line written before the sweep began
//// belongs to no row.

import bots/socket_read
import bots/spell_sweep
import bots/spell_sweep/crash
import bots/spell_sweep/expect.{type Expected}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import genesis_prime/shared/spell/target_mechanic
import gleam/list
import gleam/option.{None}
import gleam/string
import support/scripted_sweep_support
import support/tutorial_bot_support
import tools/owned_test
import unitest

fn abilities() -> List(Expected) {
  list.map([0, 1, 2], fn(slot) {
    scripted_sweep_support.ability(
      slot:,
      kind: target_mechanic.Caster,
      held: False,
    )
  })
}

/// The sweep of three abilities on a scripted server whose answer to a press of slot 1 writes
/// `planted`, after `before` ran, with the node's log watched.
fn swept(
  before before: fn() -> Nil,
  planted planted: fn() -> Nil,
) -> List(spell_sweep.Row) {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let watch = crash.start()
  before()
  let swept =
    spell_sweep.sweep(
      seat: spell_sweep.Seat(
        game: peer.game,
        entry: scripted_sweep_support.entry_of(abilities: abilities()),
        creature: scripted_sweep_support.creature_unit,
        // The scripted sweep has no tier pass, so the character is never played again.
        character_id: 0,
        // The press of the bag slot 1 writes the lines `planted` gives, as a server that crashes
        // while it answers.
        read: scripted_sweep_support.confirming(peer:, answering: fn(slot) {
          case slot == 1 {
            True -> planted()
            False -> Nil
          }
        }),
        advance: fn(_) { Nil },
        crashes: fn() { crash.lines(watch:) },
        mate: None,
      ),
      have: <<>>,
      abilities: abilities(),
      passes: [],
    )
  crash.stop(watch:)
  swept.rows
}

fn the_crash_of(rows rows: List(spell_sweep.Row), slot slot: Int) -> String {
  let assert Ok(row) =
    list.find(rows, fn(row) { row.expected.spell4_base_id == 5000 + slot })
    as "the sweep has a row for the slot"
  string.join(row.crash, "\n")
}

/// An error logged while the press of slot 1 waits for its answer is that row's crash and no
/// other row's; a warning logged at the same time is no crash.
pub fn an_error_logged_in_a_presss_window_flags_that_row_a_crash_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("scripted_peer")
  // The node's log is one for all tests, so no other test may log while this one watches.
  use <- unitest.tag("serial")
  let rows =
    swept(before: fn() { Nil }, planted: fn() {
      runtime.log(step.LogError, "planted error in the window", step.no_one)
      runtime.log(step.LogWarning, "planted warning in the window", step.no_one)
    })
  assert string.contains(
    the_crash_of(rows:, slot: 1),
    "planted error in the window",
  )
    as "the error is the crash of the row whose window it was written in"
  assert !string.contains(
    the_crash_of(rows:, slot: 1),
    "planted warning in the window",
  )
    as "a warning is no crash"
  assert the_crash_of(rows:, slot: 0) == ""
    as "the row pressed before has no crash"
  assert the_crash_of(rows:, slot: 2) == ""
    as "the row pressed after has no crash"
}

/// An error logged before the sweep began flags no row, though the watch took it: only what is
/// written from the first press on counts, so a start-up line is no row's crash.
pub fn a_log_line_from_before_the_press_flags_no_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("scripted_peer")
  use <- unitest.tag("serial")
  let rows =
    swept(
      before: fn() {
        runtime.log(
          step.LogError,
          "planted error before the press",
          step.no_one,
        )
      },
      planted: fn() {
        runtime.log(step.LogError, "planted error in the window", step.no_one)
      },
    )
  assert list.all(rows, fn(row) {
    !list.any(row.crash, string.contains(_, "planted error before the press"))
  })
    as "the line from before the sweep is no row's crash"
  assert string.contains(
    the_crash_of(rows:, slot: 1),
    "planted error in the window",
  )
    as "the line written in the window is the crash of its row"
}
