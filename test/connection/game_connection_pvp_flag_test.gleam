//// The time until the PvP flag goes off over a map change (`connection/world`,
//// `character/world_entry`). Expected values come from these places.
//// - `opcode.0x173`, `opcode.0x13e`: a 1-bit wish; the time left in milliseconds.
//// - A join from inside the world keeps the client's game object, so it is sent no 0x25E; the
////   rest of the time goes as 0x13e, which the client counts from then.
//// - The clock: the tests' connection enters at monotonic 1000 ms; each step is `after_ms` after
////   that (`item_expiry_support.clock`). The length of the time is 300,000 ms
////   (`game_number.pvp_flag_off_ms`, a marked guess).

import character/world_entry_support
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/client_request
import genesis_prime/data/message/pvp_flag_asked
import genesis_prime/data/message/pvp_flag_set.{PvpFlagSet}
import genesis_prime/data/message/pvp_flag_timer
import genesis_prime/data/message/unit_pvp_flags
import genesis_prime/map/message.{Left} as _
import genesis_prime/platform/socket/exchange.{FromGame} as _
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionStep, CancelTimer, Crashed, OwnEffect, OwnEvent, StartTimer,
  TimerFired, TimerId, WatchEnded, WatchId, Woken,
}
import genesis_prime/unit/exchange.{type Request, FromMap, SentToCharacter} as _
import gleam/list
import gleam/option.{None, Some}
import shared/item/item_expiry_support
import support/connection_rule_support as rule_support
import support/facts_support
import support/game_connection_support as support
import support/message_support
import support/place_support
import tools/owned_test

/// The client's 0x173 `after_ms` after the entry.
fn wished(
  state state: game_connection.State,
  on on: Int,
  after_ms after_ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  item_expiry_support.read_at(
    state:,
    bytes: support.keyed_world_message(
      message_id: 0x0173,
      body: message_support.packed([#(1, on)]),
    ),
    after_ms:,
  )
}

/// The moves of the flag's timer in the step: ("start", the milliseconds) and ("cancel", 0).
fn timer_moves(taken taken: ConnectionStep(Request)) -> List(#(String, Int)) {
  list.filter_map(rule_support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(StartTimer(timer:, after_ms:))
        if timer == connection_state.pvp_flag_timer
      -> Ok(#("start", after_ms))
      OwnEffect(CancelTimer(timer:))
        if timer == connection_state.pvp_flag_timer
      -> Ok(#("cancel", 0))
      _ -> Error(Nil)
    }
  })
}

fn times_told(taken taken: ConnectionStep(Request)) -> List(Int) {
  list.filter_map(support.heard(taken, support.keyed()), fn(frame: Frame) {
    case frame.message_id == pvp_flag_timer.message_id {
      True -> {
        let assert Ok(timer) = pvp_flag_timer.decode(frame.body)
        Ok(timer.time_left_ms)
      }
      False -> Error(Nil)
    }
  })
}

fn flags_told(taken taken: ConnectionStep(Request)) -> List(Int) {
  list.filter_map(support.heard(taken, support.keyed()), fn(frame: Frame) {
    case frame.message_id == unit_pvp_flags.message_id {
      True -> {
        let assert Ok(told) = unit_pvp_flags.decode(frame.body)
        Ok(told.pvp_flags)
      }
      False -> Error(Nil)
    }
  })
}

/// The player in the world turns the flag on, turns it off 1000 ms after the entry, and is
/// moved to another map at 5000 ms: the state with the join asked, and the steps that turned it
/// off and left the map.
fn leaving_while_going_off() -> #(
  #(game_connection.State, ConnectionStep(Request)),
  ConnectionStep(Request),
  ConnectionStep(Request),
) {
  let #(state, _) = wished(state: support.in_world(), on: 1, after_ms: 0)
  let #(state, off) = wished(state:, on: 0, after_ms: 1000)
  let #(state, left) =
    item_expiry_support.at(
      state:,
      after_ms: 5000,
      event: OwnEvent(
        Woken(SentToCharacter(
          stamp: world_entry_support.now(),
          from: support.own_address(),
          message: character_message.MapChange(
            from: support.own_address(),
            move: character_message.Move(
              place: place_support.in_kel_voreth(),
              health: Some(100),
              told: None,
              kind: character_message.Ordered,
            ),
          ),
        )),
      ),
    )
  let joining =
    item_expiry_support.answered_at(
      state:,
      taken: left,
      outcome: step.Answer(FromGame(FromMap(Left))),
      after_ms: 5000,
    )
  #(joining, off, left)
}

/// The map's answer to the join asked, taken `after_ms` after the entry.
fn arrived(
  joining joining: #(game_connection.State, ConnectionStep(Request)),
  after_ms after_ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(_, joined) =
    support.mapped(map_state: support.map_after_a_stay(), taken: joining.1)
  item_expiry_support.answered_at(
    state: joining.0,
    taken: joining.1,
    outcome: step.Answer(FromGame(FromMap(joined))),
    after_ms:,
  )
}

pub fn the_flag_time_runs_on_through_a_map_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(joining, off, left) = leaving_while_going_off()
  assert times_told(taken: off) == [300_000]
  assert timer_moves(taken: off) == [#("start", 300_000)]
  assert timer_moves(taken: left) == [#("cancel", 0)]
    as "the leave cancels the stay's timers"
  // Arrived 10,000 ms after the flag was turned off.
  let #(_, entered) = arrived(joining:, after_ms: 11_000)
  assert times_told(taken: entered) == [290_000] as "0x13e has the rest"
  assert timer_moves(taken: entered) == [#("start", 290_000)]
    as "and the timer is set for it"
}

pub fn a_flag_time_that_ended_on_the_way_ends_at_the_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(joining, _, _) = leaving_while_going_off()
  let #(state, entered) = arrived(joining:, after_ms: 400_000)
  assert times_told(taken: entered) == [] as "no time is left to show"
  assert timer_moves(taken: entered) == [#("start", 0)]
  let #(_, fired) =
    item_expiry_support.fired_at(
      state:,
      timer: connection_state.pvp_flag_timer,
      after_ms: 400_000,
    )
  assert flags_told(taken: fired) == [0] as "0x8bd with 0 at the entry"
}

/// A wish can be on its way through the unit as the login service goes away. The pause
/// cancels the stay's timers and the resume starts each from its deadline, so no timer of the
/// stay starts in between: a start of one that runs ends the connection
/// (`platform/socket/shell`).
pub fn a_wish_taken_while_paused_starts_no_timer_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = wished(state: support.in_world(), on: 1, after_ms: 0)
  let #(state, _) = support.feed(state:, event: WatchEnded(WatchId(1), Crashed))
  let #(state, off) =
    support.feed(
      state:,
      event: OwnEvent(
        Woken(SentToCharacter(
          stamp: world_entry_support.now(),
          from: support.own_address(),
          message: character_message.Forwarded(
            seq: 9,
            intent: intent_character.AfterUnit(
              client_request.PvpFlag(
                asked: pvp_flag_asked.PvpFlagSet(message: PvpFlagSet(on: 0)),
              ),
            ),
            facts: facts_support.none(),
          ),
        )),
      ),
    )
  assert timer_moves(taken: off) == [] as "and starts no timer while paused"
  let #(state, claiming) =
    support.feed(state:, event: OwnEvent(TimerFired(TimerId(1))))
  let #(_, resumed) = support.claimed(state:, taken: claiming)
  assert list.map(timer_moves(taken: resumed), fn(move) { move.0 }) == ["start"]
    as "the resume starts it, once, so the wish was taken"
}
