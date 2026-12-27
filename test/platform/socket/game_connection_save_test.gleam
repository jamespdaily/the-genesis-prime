//// The game connection's rule (`genesis_prime/connection/connection`), run as the
//// pure function it is: inputs in, new state and effects out, with the
//// client's messages built by `game_client`. These tests cover the player
//// moving and the saves of its place.

import genesis_prime/connection/state.{Settings}
import genesis_prime/data/message/disconnect_reason.{
  AccountDisconnected, LostUserServer,
}
import genesis_prime/platform/socket/exchange as _
import genesis_prime/platform/socket/frame
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type Event, CancelTimer, LogError, LogInfo, LogWarning,
  NoAnswerInTime, OtherSocketFailure, OwnEffect, OwnEvent, StartTimer,
  TimerFired, TimerId, WatchEnded, WatchId,
}
import genesis_prime/unit/exchange.{type Answer, type Message}
import gleam/list
import gleam/option.{None, Some}
import support/connection_rule_support as support
import support/game_connection_support
import tools/owned_test

// ---- the player moves, and the place is saved ----
//
// Expected values come from the Client trace of the move step and the facts it
// names: opcode.0x637 (the message, its kinds, no echo), opcode.0x639 and
// opcode.0x638 (the server writes neither while the player moves),
// movement_command.position_bound, movement_command.kind_24 and kind_27,
// 0x140c45dd0 (the move speed setting), 0x140715350 (kind 14 is yaw, pitch and
// roll), 0x1404586e0 (0x262's kind 2 places the unit and a bit clear places it
// at once), opcode.0xad (the world and position it loads at), and 0x1400168a0
// (0x036A's reasons). The 60 s period, the order of the saves and what a drop
// writes are the step's own design: the Design artifact of the move step and
// its failure table.

// ---- every 60 s ----

// Kept: the timer's id and its 60 s period are the host's
// effect of world entry.
pub fn the_save_timer_starts_when_the_player_enters_the_world_test() -> Nil {
  use <- owned_test.run(10_000)
  assert list.contains(
    support.effects_of(game_connection_support.entered().1),
    OwnEffect(StartTimer(TimerId(2), 60_000)),
  )
    as "a save every 60 s from the moment the player is in the world"
}

// Kept: the timer's restart, the report deadline's start and
// the ask's deadline are the host's effects around the character's pull and
// save.
pub fn every_60_seconds_the_last_known_position_is_saved_also_when_no_move_came_since_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      OwnEvent(TimerFired(TimerId(2))),
    )
  let report_deadline = state.report_deadline_timer(request: 1)
  assert support.effects_of(taken)
    == [
      OwnEffect(StartTimer(TimerId(2), 60_000)),
      OwnEffect(StartTimer(report_deadline, 4000)),
      OwnEffect(CancelTimer(report_deadline)),
    ]
    as "the timer starts again at its firing, and the deadline for the unit's report is started and cancelled when the report comes"
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked(
      1,
      game_connection_support.entry_place(),
    )
    as "opcode.0x637: a player standing still sends no 0x637, so the save writes the last place known, the one it entered at"
  let assert Some(ask) = support.asked(taken)
  assert ask.deadline_ms == support.now_ms + 4000
    as "the settings' ask deadline from the time of the input"
  assert support.writes(taken) == []
  let #(state, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert support.effects_of(taken) == [] && support.asked(taken) == None
    as "a saved place needs nothing more: the player goes on playing"
  let #(state, taken) =
    game_connection_support.feed(state, OwnEvent(TimerFired(TimerId(2))))
  assert support.asked(taken) == None
    as "the place is the one the store holds and its write is young: nothing is asked"
  let #(state, taken) =
    game_connection_support.feed(
      game_connection_support.moved_to(state:, x: 1.5, y: 2.5, z: 3.5),
      OwnEvent(TimerFired(TimerId(2))),
    )
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked(
      2,
      game_connection_support.standing_at(x: 1.5, y: 2.5, z: 3.5),
    )
    as "a move since the last save is in the next, numbered 2: the save that was not asked used no number"
  let #(state, _) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  let #(_, taken) =
    game_connection_support.feed(state, OwnEvent(TimerFired(TimerId(2))))
  assert support.asked(taken) == None
    as "the place that move saved is the one held: the next equal save is not asked"
}

// A save the rule does not ask ends as a saved one does: the timer started again, the report's
// deadline started and cancelled, no ask, no write, and the player goes on playing.
pub fn a_skipped_periodic_save_keeps_the_connection_in_the_world_and_the_save_timer_running_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      OwnEvent(TimerFired(TimerId(2))),
    )
  let #(state, _) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  let #(state, taken) =
    game_connection_support.feed(state, OwnEvent(TimerFired(TimerId(2))))
  let report_deadline = state.report_deadline_timer(request: 2)
  assert support.effects_of(taken)
    == [
      OwnEffect(StartTimer(TimerId(2), 60_000)),
      OwnEffect(StartTimer(report_deadline, 4000)),
      OwnEffect(CancelTimer(report_deadline)),
    ]
    as "the timer starts again at its firing and the report's deadline starts and is cancelled when it comes: nothing else"
  assert support.asked(taken) == None && support.writes(taken) == []
    as "no ask is out and nothing is written"
  let #(state, held) = game_connection_support.read(state, support.ping(4))
  assert support.writes(held) == [support.pong(4)]
    as "no ask is out, so the frame is taken at once: the connection is still in the world"
  let #(_, taken) =
    game_connection_support.feed(state, OwnEvent(TimerFired(TimerId(2))))
  assert list.contains(
    support.effects_of(taken),
    OwnEffect(StartTimer(TimerId(2), 60_000)),
  )
    as "the timer fires again: the next period is skipped too, and the timer goes on"
}

// Kept: the host takes no frame while its ask is out; the
// link's own holds are rows of link_rule_test.
pub fn a_frame_that_arrives_while_the_save_is_out_waits_and_is_taken_after_the_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      OwnEvent(TimerFired(TimerId(2))),
    )
  let #(state, held) = game_connection_support.read(state, support.ping(4))
  assert support.writes(held) == [] as "the ask is out: the frame waits"
  let #(_, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert support.writes(taken) == [support.pong(4)]
    as "taken once the answer comes, in the order it arrived"
}

// Kept: the host's end saves the place once more, numbered
// after the timer's save (`state.end_with`); the numbering is pinned by
// player_movement_test.
pub fn a_drop_taken_after_a_60_s_save_saves_again_with_the_next_number_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      OwnEvent(TimerFired(TimerId(2))),
    )
  let #(state, _) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  let #(_, taken) =
    game_connection_support.feed(state, OwnEvent(step.PeerClosed))
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked(
      2,
      game_connection_support.entry_place(),
    )
    as "the shell took the client's close after the save's answer: the drop saves, numbered after the timer's save"
}

// ---- every drop saves ----

/// The socket's ends the shell gives the rule, with the log lines each makes
/// before the save.
fn socket_ends() -> List(#(Event(ConnectionEvent(Message, Answer)), Int)) {
  [
    #(OwnEvent(step.PeerClosed), 0),
    #(OwnEvent(step.ReadFailed(OtherSocketFailure(reason: "broken"))), 1),
    #(OwnEvent(step.WriteFailed(OtherSocketFailure(reason: "broken"))), 1),
  ]
}

// Kept: the host's end (`state.end_with`) saves the place,
// then writes the notice; the link's causes are rows of link_rule_test
// the_end_with_a_player_rows.
pub fn a_client_close_or_a_failed_read_or_write_saves_the_last_place_then_ends_with_nothing_written_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(socket_ends(), fn(socket_end) {
    let #(event, warnings) = socket_end
    let state =
      game_connection_support.moved_to(
        state: game_connection_support.in_world(),
        x: 7.5,
        y: 8.5,
        z: 9.5,
      )
    let #(state, taken) = game_connection_support.feed(state, event)
    assert game_connection_support.ask_request(taken)
      == game_connection_support.save_asked(
        1,
        game_connection_support.standing_at(x: 7.5, y: 8.5, z: 9.5),
      )
      as "the place the player last stood at is saved when the connection drops"
    assert !support.stops(taken) && support.writes(taken) == []
    assert list.length(support.logs_of(step: taken, level: LogWarning))
      == warnings
      as "a failed socket is a warning, a client's own close is not"
    let #(_, taken) =
      game_connection_support.answer(
        state:,
        taken:,
        outcome: game_connection_support.place_saved(),
      )
    assert support.effects_of(taken) == [step.Stop]
      as "nothing is written to a client that is gone, and no more is logged"
  })
}

// Kept: the host maps a socket that failed as closed to the
// peer's close, and its end saves the place (`state.end_with`).
pub fn a_socket_that_fails_as_closed_ends_as_a_peer_close_saves_and_logs_no_warning_test() -> Nil {
  use <- owned_test.run(10_000)
  // A write to a socket the peer has closed fails as closed, and so does
  // arming the read of one (`inet:setopts` answers einval, which the shell's
  // Erlang file reports as closed): the client's own close may be waiting in
  // the mailbox behind the step that finds it out.
  list.each([step.WriteFailed, step.ReadFailed], fn(failed) {
    let state =
      game_connection_support.moved_to(
        state: game_connection_support.in_world(),
        x: 7.5,
        y: 8.5,
        z: 9.5,
      )
    let #(state, taken) =
      game_connection_support.feed(state, OwnEvent(failed(step.Closed)))
    assert game_connection_support.ask_request(taken)
      == game_connection_support.save_asked(
        1,
        game_connection_support.standing_at(x: 7.5, y: 8.5, z: 9.5),
      )
      as "the place the player last stood at is saved, as for a peer close"
    assert support.logs_of(step: taken, level: LogWarning) == []
      as "a socket the peer closed is no warning, whichever call found it out"
    let #(_, taken) =
      game_connection_support.answer(
        state:,
        taken:,
        outcome: game_connection_support.place_saved(),
      )
    assert support.effects_of(taken) == [step.Stop]
    let #(_, taken) =
      game_connection_support.feed(
        game_connection_support.connected(),
        OwnEvent(failed(step.Closed)),
      )
    assert support.effects_of(taken) == [step.Stop]
      as "before the world the same close ends the connection with nothing logged"
  })
}

// Kept: the host's end saves the place before the notice
// (`state.end_with`); the takeover's reason 19 is a row of link_rule_test
// the_sessions_rows_while_playing.
pub fn a_takeover_in_the_world_saves_the_place_then_writes_0x036a_reason_19_and_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    game_connection_support.moved_to(
      state: game_connection_support.in_world(),
      x: 7.5,
      y: 8.5,
      z: 9.5,
    )
  let #(state, taken) =
    game_connection_support.feed(state, game_connection_support.taken_over())
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked(
      1,
      game_connection_support.standing_at(x: 7.5, y: 8.5, z: 9.5),
    )
    as "a newer login took the account: the older connection saves at its own epoch, which changes nothing once the newer login has loaded the character"
  assert support.writes(taken) == [] && !support.stops(taken)
    as "the notice is written after the save"
  let assert [line] = support.logs_of(step: taken, level: LogInfo)
  assert line.about.account_id == Some(7)
  let #(_, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert game_connection_support.disconnect(
      taken,
      game_connection_support.keyed(),
    )
    == AccountDisconnected
    as "0x1400168a0: 19 is 'This account has been disconnected'"
  assert support.logs(taken) == []
}

// The host ends a connection past its limits through the one end of the connection
// (`state.end_with`): the player's place is saved first, as for a broken frame, and nothing is
// written to a client that is no client. The rate's end is a warning, the held bytes' an error
// (`client_connection.charge` and `hold`).
pub fn the_rate_limit_end_in_the_world_saves_the_place_before_it_stops_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    game_connection_support.entered_from(
      game_connection_support.in_select_from(
        game_connection_support.accepted(
          Settings(
            ..game_connection_support.settings(),
            rate: support.bucket(burst: 10, per_second: 1),
          ),
        ).0,
      ),
      game_connection_support.world_character(),
    ).0
  let #(state, taken) =
    game_connection_support.read(state, support.pings(count: 8))
  assert !support.stops(taken)
  let #(state, taken) = game_connection_support.read(state, support.ping(8))
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked(
      1,
      game_connection_support.entry_place(),
    )
    as "a frame past the rate ends the connection, and the place is saved first"
  assert support.writes(taken) == [] && !support.stops(taken)
    as "nothing is written and the connection stays until the save is answered"
  let assert [line] = support.logs_of(step: taken, level: LogWarning)
  assert line.text == "the client sent faster than the rate allows"
    as "and one warning says what the client did"
  let #(_, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert support.effects_of(taken) == [step.Stop]
    as "once saved, the connection stops and writes nothing to a client that is no client"
}

pub fn the_held_bytes_limit_end_in_the_world_saves_the_place_before_it_stops_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    game_connection_support.read(game_connection_support.in_world(), <<
      0:size(
        { support.held_limit + 1 }
        * 8
      ),
    >>)
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked(
      1,
      game_connection_support.entry_place(),
    )
    as "bytes past the held limit end the connection, and the place is saved first"
  assert support.writes(taken) == [] && !support.stops(taken)
  let assert [line] = support.logs_of(step: taken, level: LogError)
  assert line.text == "the client sent more bytes than the server holds for it"
    as "and one error line says what the client did"
  let #(_, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert support.effects_of(taken) == [step.Stop]
    as "once saved, the connection stops and writes nothing"
}

/// A 0x0244 whose body is no frame under the session key.
fn bad_wrapper() -> BitArray {
  let assert Ok(bytes) = frame.encode(0x0244, <<1, 2, 3>>)
    as "a wrapper's frame encodes"
  bytes
}

// Kept: the host maps each protocol break to its end and
// saves first (`state.end_with`).
pub fn every_other_end_with_the_player_in_the_world_saves_first_test() -> Nil {
  use <- owned_test.run(10_000)
  let breaks = [
    #(
      game_connection_support.read(
        game_connection_support.in_world(),
        game_connection_support.keyed_message(0x058F, <<>>),
      ),
      "0x058F sent a second time",
    ),
    #(
      game_connection_support.read(
        game_connection_support.in_world(),
        game_connection_support.keyed_message(0x038C, <<>>),
      ),
      "a world message with no kind byte",
    ),
    #(
      game_connection_support.read(
        game_connection_support.in_world(),
        bad_wrapper(),
      ),
      "a wrapped frame that is no frame",
    ),
    #(
      game_connection_support.read(game_connection_support.in_world(), <<
        0xFF,
        0xFF,
        0x01,
        0x00,
      >>),
      "a frame of a length no frame has",
    ),
    #(
      game_connection_support.feed(
        game_connection_support.in_world(),
        WatchEnded(WatchId(9), step.Crashed),
      ),
      "a watch the rule did not open",
    ),
    #(
      game_connection_support.feed(
        game_connection_support.in_world(),
        // No family of the unit and no timer of the connection has this id.
        OwnEvent(TimerFired(TimerId(99))),
      ),
      "a timer the rule did not start",
    ),
    #(
      game_connection_support.feed(
        game_connection_support.in_world(),
        OwnEvent(step.Answered(ask: step.AskId(99), outcome: NoAnswerInTime)),
      ),
      "an answer when no ask was out",
    ),
  ]
  list.each(breaks, fn(broken) {
    let #(#(state, taken), what) = broken
    assert game_connection_support.ask_request(taken)
      == game_connection_support.save_asked(
        1,
        game_connection_support.entry_place(),
      )
      as {
        what <> ": the connection holds a player, so its place is saved first"
      }
    assert support.writes(taken) == [] && !support.stops(taken)
    assert list.length(support.logs_of(step: taken, level: LogError)) == 1
      as "and one error line says what the client did"
    let #(_, taken) =
      game_connection_support.answer(
        state:,
        taken:,
        outcome: game_connection_support.place_saved(),
      )
    assert support.effects_of(taken) == [step.Stop]
      as { what <> ": nothing is written to a client that is no client" }
  })
}

// ---- the stop ----

// Kept: the host's end bounds its save's deadline by the
// stop's (`state.end_with`); the budget is a row of link_rule_test
// the_stop_budget_rows.
pub fn the_server_stopping_in_the_world_saves_within_the_stops_deadline_then_tells_the_client_and_ends_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      step.Stopping(deadline_ms: 9000),
    )
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked(
      1,
      game_connection_support.entry_place(),
    )
  let assert Some(ask) = support.asked(taken)
  assert ask.deadline_ms == support.now_ms + 4000
    as "the ask's own deadline is the shorter: 4000 ms against the 8000 ms the stop leaves"
  assert support.writes(taken) == [] && !support.stops(taken)
  let #(_, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert game_connection_support.disconnect(
      taken,
      game_connection_support.keyed(),
    )
    == LostUserServer
    as "the save answered, the client is told 0x036A reason 8, as before"
  assert support.logs(taken) == [] as "a stop is no failure"
  let #(_, taken) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      step.Stopping(deadline_ms: 3000),
    )
  let assert Some(ask) = support.asked(taken)
  assert ask.deadline_ms == 3000
    as "a stop that leaves less than the ask's deadline bounds the save: it must be done by the stop's own deadline"
}

// Kept: the host skips the save and warns when no time is
// left (`state.end_with`); the budget is a row of link_rule_test
// the_stop_budget_rows.
pub fn a_stop_whose_deadline_has_passed_skips_the_save_tells_the_client_and_ends_with_a_warning_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([support.now_ms, support.now_ms - 500], fn(deadline_ms) {
    let #(_, taken) =
      game_connection_support.feed(
        game_connection_support.in_world(),
        step.Stopping(deadline_ms:),
      )
    assert support.asked(taken) == None
      as "no time is left to ask: an ask with a deadline that has passed would only be waited for"
    assert game_connection_support.disconnect(
        taken,
        game_connection_support.keyed(),
      )
      == LostUserServer
    assert list.length(support.logs_of(step: taken, level: LogWarning)) == 1
      as "the place is not saved by this stop, and the warning says so"
  })
}

// ---- the save timer and the claim ----

// Kept: the four timers cancelled and started around a claim
// made again are the host's effects; the pause and resume are rows of
// link_rule_test the_sessions_rows_while_playing.
pub fn the_save_timer_is_cancelled_while_the_connection_claims_again_and_started_on_the_claim_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      WatchEnded(WatchId(1), step.Crashed),
    )
  assert support.effects_of(taken)
    == [
      OwnEffect(StartTimer(TimerId(1), 100)),
      OwnEffect(CancelTimer(TimerId(2))),
      OwnEffect(CancelTimer(TimerId(10))),
      OwnEffect(CancelTimer(TimerId(11))),
      OwnEffect(CancelTimer(TimerId(13))),
      OwnEffect(CancelTimer(TimerId(17))),
      OwnEffect(CancelTimer(TimerId(21))),
      OwnEffect(CancelTimer(TimerId(18))),
      OwnEffect(CancelTimer(TimerId(23))),
      OwnEffect(CancelTimer(TimerId(25))),
      OwnEffect(CancelTimer(TimerId(27))),
      OwnEffect(CancelTimer(TimerId(28))),
      OwnEffect(CancelTimer(TimerId(30))),
    ]
    as "the save timer is cancelled with the claim's wait, so no save fires while the claim is out; a firing already queued is dropped by the shell; the save retry's timer is not a stay timer, so the character's rule cancels it (a periodic wait) or keeps it (an end's wait), and none runs here"
  let #(state, taken) =
    game_connection_support.feed(state, OwnEvent(TimerFired(TimerId(1))))
  let #(state, taken) = game_connection_support.claimed(state:, taken:)
  assert support.effects_of(taken)
    == [
      OwnEffect(StartTimer(TimerId(23), 60_000)),
      OwnEffect(StartTimer(TimerId(2), 60_000)),
      OwnEffect(StartTimer(TimerId(10), 48_800_000)),
      OwnEffect(StartTimer(TimerId(18), 12_800_000)),
      OwnEffect(StartTimer(TimerId(25), 60_000)),
    ]
    as "the claim answered, the player is in the world and the who list's resend timer, the save timer, the reset timer (Friday 2025-04-25 10:00 UTC, 48,800,000 ms after), the daily login timer and the mail timer run again"
  let state =
    game_connection_support.moved_to(state: state, x: 4.5, y: 5.5, z: 6.5)
  let #(_, taken) =
    game_connection_support.feed(state, OwnEvent(step.PeerClosed))
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked(
      1,
      game_connection_support.standing_at(x: 4.5, y: 5.5, z: 6.5),
    )
    as "the claim kept where the player stands"
}

// Kept: the host takes a save timer that fires during a claim
// as a bug and saves the place first.
pub fn a_save_timer_that_fires_while_the_connection_claims_again_is_a_bug_that_saves_and_ends_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(waiting, _) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      WatchEnded(WatchId(1), step.Crashed),
    )
  let #(claiming, _) =
    game_connection_support.feed(waiting, OwnEvent(TimerFired(TimerId(1))))
  list.each([waiting, claiming], fn(state) {
    let #(state, taken) =
      game_connection_support.feed(state, OwnEvent(TimerFired(TimerId(2))))
    assert list.length(support.logs_of(step: taken, level: LogError)) == 1
    assert game_connection_support.ask_request(taken)
      == game_connection_support.save_asked(
        1,
        game_connection_support.entry_place(),
      )
      as "the player is in the world, so even this end saves"
    let #(_, taken) =
      game_connection_support.answer(
        state:,
        taken:,
        outcome: game_connection_support.place_saved(),
      )
    assert support.effects_of(taken) == [step.Stop]
  })
}
