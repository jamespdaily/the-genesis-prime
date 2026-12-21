//// Which row an error-level log line flags: the row whose press's window it was written in, and
//// no other. The sweep reads the node's log (`crash`) between its frames, so a line written while
//// a press waits for its answer is that press's, and a line written before the sweep began
//// belongs to no row.

import bots/socket_read
import bots/spell_sweep
import bots/spell_sweep/crash
import bots/spell_sweep/expect.{type Expected, Expected}
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_started.{SpellStarted}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/unit/cast/frame as cast_frame
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/string
import support/tutorial_bot_support.{type Peer}
import tools/owned_test
import unitest

const creature_unit = 77

const creature_row = 73_492

/// A Caster-kind ability in bag slot `slot`.
fn ability(slot slot: Int) -> Expected {
  Expected(
    class_id: 1,
    level: 50,
    spell4_base_id: 5000 + slot,
    spell4_id: 6000 + slot,
    name: "scripted " <> int.to_string(slot),
    cast_time_ms: 0,
    cooldown_ms: 20_000,
    channel_ms: 0,
    threshold_ms: 0,
    kind: target_mechanic.Caster,
    effect_types: [],
    caster_prerequisite_id: 0,
    target_prerequisite_id: 0,
    resource_gated: False,
    surges: False,
    cast_method: 0,
    second_press: Some(cast_result.SpellCooldown),
  )
}

fn abilities() -> List(Expected) {
  [ability(slot: 0), ability(slot: 1), ability(slot: 2)]
}

fn entry_of() -> List(Frame) {
  list.append(
    tutorial_bot_support.entry_with(
      quest_id: 1,
      bag: list.index_map(abilities(), fn(row, index) {
        #(index, row.spell4_base_id)
      }),
    ),
    [
      tutorial_bot_support.created_creature(
        unit_id: creature_unit,
        creature_id: creature_row,
      ),
    ],
  )
}

/// The server's read: it confirms each press, and when the press is for the bag slot 1 it first
/// writes the lines `planted` give to the log, as a server that crashes while it answers.
fn answering(
  peer peer: Peer,
  planted planted: fn() -> Nil,
) -> fn(BitArray) -> #(List(Frame), BitArray) {
  fn(have) {
    let answers =
      list.filter_map(tutorial_bot_support.take_sent(peer:), fn(sent) {
        case sent.message_id {
          0x009A ->
            cast_ability.decode(sent.body)
            |> result.replace_error(Nil)
            |> result.map(fn(press) {
              case press.bag_index == 1 {
                True -> planted()
                False -> Nil
              }
              cast_frame.confirmed_frame(
                client_cast_id: press.client_cast_id,
                start: SpellStarted(
                  cast_id: 900 + press.client_cast_id,
                  spell4_id: 6000,
                  root_spell4_id: 6000,
                  parent_spell4_id: 0,
                  caster_unit_id: 1,
                  caster_item_level: 0,
                  primary_target_unit_id: 0,
                  position: SpellPosition(x: 0, y: 0, z: 0),
                  yaw: 0,
                  initial_positions: [],
                  telegraph_positions: [],
                  own_cast: 1,
                  creature_activate: 0,
                ),
              )
            })
          _ -> Error(Nil)
        }
      })
    #(answers, have)
  }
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
        entry: entry_of(),
        creature: creature_unit,
        // The scripted sweep has no tier pass, so the character is never played again.
        character_id: 0,
        read: answering(peer:, planted:),
        advance: fn(_) { Nil },
        crashes: fn() { crash.lines(watch:) },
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
