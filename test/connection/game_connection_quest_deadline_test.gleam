//// The game connection's quest deadline timer while the connection waits to claim again
//// (`genesis_prime/connection/connection`): the host cancels the character's deadline timer in the
//// wait, which no timer may fire in, and starts it again when the claim is made. The deadline
//// rules themselves are rows of `character_rows_c4_test`. Expected values come from these places.
//// - `Quest2.maxTimeAllowedMS` (milliseconds; the client's table has 14 timed quests and the
////   fixture none, so quest 1872 is given a limit of 60,000 ms): a quest with a limit is timed.
//// - `opcode.0x35c`: 15 bits of quest id, 32 of state, 32 of objective id, 79 bits in 10
////   bytes. For quest 1872 (0x750) in state 4 the bits are 0x50, 0x07 and, state 4 being
////   bit 2 of the 32, bit 17 of the body, 0x02.
//// - The tests' connection is at 1000 ms when it enters (`connection_rule_support`'s
////   `now_ms`); the other times are the tests' choice. Every deadline is the time of the
////   entry plus the milliseconds left, so 1872 with a full timer entered at 1000 ms is due at
////   61,000 ms.

import genesis_prime/connection/connection as game_connection
import genesis_prime/platform/account_session.{Claimed}
import genesis_prime/platform/socket/exchange.{FromSessions} as _
import genesis_prime/platform/step/step.{
  type ConnectionStep, CancelTimer, OwnEffect, OwnEvent, StartTimer, TimerFired,
  TimerId, WatchEnded, WatchId,
}
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{Some}
import support/connection_rule_support as support
import support/game_connection_support
import support/quest_support
import tools/owned_test

const deadline_timer = TimerId(11)

const limits = [#(1872, 60_000)]

/// 0x35C {quest 1872, state 4, objective 0}.
const botched_1872 = <<0x50, 0x07, 0x02, 0, 0, 0, 0, 0, 0, 0>>

fn fire(
  state state: game_connection.State,
  timer timer: step.TimerId,
  at ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  game_connection_support.step(
    state,
    support.input_at_ms(ms:, event: OwnEvent(TimerFired(timer))),
  )
}

/// The timer effects of the step, in order.
fn timer_effects(
  taken taken: ConnectionStep(Request),
) -> List(step.Effect(step.ConnectionEffect(Request))) {
  list.filter(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(StartTimer(timer:, ..)) | OwnEffect(CancelTimer(timer:)) ->
        timer == deadline_timer
      OwnEffect(_)
      | step.Watch(..)
      | step.Unwatch(..)
      | step.Log(..)
      | step.Stop -> False
    }
  })
}

/// The step of Sessions' answer `Claimed` to the claim `taken` asked, at this monotonic
/// time.
fn claimed_at(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
  at ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Some(ask) = support.asked(taken) as "the step ends in the claim"
  game_connection_support.step(
    state,
    support.input_at_ms(
      ms:,
      event: OwnEvent(step.Answered(
        ask: ask.ask,
        outcome: step.Answer(FromSessions(Claimed)),
      )),
    ),
  )
}

/// Kept: the connection waits to claim again by its own status, which the host runs
/// (the cancel and the restart of the character's timer); the deadline rules are rows of
/// `character_rows_c4_test`.
pub fn the_deadline_timer_is_cancelled_while_the_connection_waits_to_claim_and_started_again_when_claimed_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- quest_support.with_time_limits(limits:)
  let #(entered, _) =
    game_connection_support.entered_with_quests_on(tables:, quests: [
      quest_support.timed(1872, progress: [], quest_ms_left: 0),
    ])
  // Sessions ends at 5000 ms (watch 1 is the rule's watch on it): the wait to claim
  // again is its own status, in which a deadline firing is a bug, so the timer is
  // cancelled and the shell drops a firing already waiting (`step.CancelTimer`).
  let #(waiting, taken) =
    game_connection_support.step(
      entered,
      support.input_at_ms(ms: 5000, event: WatchEnded(WatchId(1), step.Crashed)),
    )
  assert timer_effects(taken:) == [OwnEffect(CancelTimer(deadline_timer))]
    as "the wait to claim cancels the deadline timer"
  let #(claiming, claim) = fire(state: waiting, timer: TimerId(1), at: 5100)
  // Claimed at 5200 ms: 1872 is due at 61,000 ms, so 55,800 ms are left.
  let #(_, taken) = claimed_at(state: claiming, taken: claim, at: 5200)
  assert timer_effects(taken:)
    == [OwnEffect(StartTimer(deadline_timer, 55_800))]
    as "the claim starts the timer again for the 61,000 ms deadline"
  // Claimed after the deadline passed during the wait: the timer starts at once.
  let #(back, taken) = claimed_at(state: claiming, taken: claim, at: 70_000)
  assert timer_effects(taken:) == [OwnEffect(StartTimer(deadline_timer, 0))]
    as "a deadline that passed meanwhile fires at once"
  let #(_, taken) = fire(state: back, timer: deadline_timer, at: 70_000)
  assert game_connection_support.quest_states(taken:) == [botched_1872]
    as "the quest is botched as soon as the connection is back in the world"
}
