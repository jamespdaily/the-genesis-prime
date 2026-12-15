//// The game connection's quest reset timer (`genesis_prime/connection/connection`,
//// `genesis_prime/character/quest/quest_log`): the periodic reset, 0x0362, the server sends
//// when a daily or weekly reset passes while the player is in the world.
//// Expected values come from these places.
//// - `opcode.0x362`, 0x140611e30 and 0x140489aa0: the message is the reset time and
////   the periods that reset, a bit for each (1 daily, 2 weekly, 4 monthly, 8
////   yearly, the client's `Quest2.questRepeatPeriodEnum` 1 to 4); the client does
////   nothing for a time equal to the one it holds, and re-rolls its offers for a
////   new one, so one message goes out for each reset that passed, not one for each
////   period.
//// - The reset instants are the server's choice: daily at 10:00
////   UTC, weekly on Tuesday at 10:00 UTC, monthly and yearly at the first daily
////   reset of the month and year. They are calendar dates, in Unix seconds with
////   their FILETIME (100 ns since 1601: Unix seconds times 10,000,000 plus
////   116,444,736,000,000,000): the tests' connection enters at Thursday 2025-04-24
////   20:26:40 UTC (`world_entry_support.filetime`), when the latest reset is the
////   daily one at 10:00 that day, so the next one is Friday 2025-04-25 10:00, which is
////   48,800,000 ms (13 h 33 min 20 s) later.
//// - 2025-04-29 and 2025-04-30 are not the first of a month or of a year, so the
////   monthly and yearly bits stay clear. Thursday 2025-05-01 10:00 is the first daily
////   reset of May, so the monthly bit joins it (4 + 1, and no weekly one: the
////   weekly reset was Tuesday 2025-04-29), and Thursday 2026-01-01 10:00 is the
////   first of the year, so the yearly bit joins the monthly and the daily (8 + 4 +
////   1; the weekly reset was Tuesday 2025-12-30). The times were read off a
////   calendar, not computed by the rule: 2025-05-01 10:00 UTC is 1746093600 Unix
////   seconds, 2025-12-31 10:00 is 1767175200 and 2026-01-01 10:00 is 1767261600.

import genesis_prime/data/message/quest_periodic_reset.{
  type QuestPeriodicReset, QuestPeriodicReset,
}
import genesis_prime/platform/account_session.{Claimed}
import genesis_prime/platform/socket/exchange.{FromSessions} as _
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionStep, CancelTimer, OwnEffect, OwnEvent, TimerFired, TimerId,
  WatchEnded, WatchId,
}
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{Some}
import support/connection_rule_support as support
import support/game_connection_support
import tools/owned_test

/// A FILETIME of 2025-04-25 11:00:00 UTC, the Friday an hour after the daily reset.
const friday_11 = 133_900_524_000_000_000

/// The reset timer's id.
const timer = TimerId(10)

/// The timers the step starts with their waits, in order.
fn started(taken taken: ConnectionStep(Request)) -> List(#(step.TimerId, Int)) {
  game_connection_support.timers_started(taken:)
}

/// The 0x362 messages the step writes, decoded.
fn resets_sent(
  taken taken: ConnectionStep(Request),
) -> List(QuestPeriodicReset) {
  game_connection_support.written(taken:)
  |> list.filter(fn(frame: Frame) {
    frame.message_id == quest_periodic_reset.message_id
  })
  |> list.map(fn(frame: Frame) {
    let assert Ok(message) = quest_periodic_reset.decode(frame.body)
      as "0x362 decodes"
    message
  })
}

/// The reset timer's starts among a step's, with their waits.
fn reset_timers(
  taken taken: ConnectionStep(Request),
) -> List(#(step.TimerId, Int)) {
  list.filter(started(taken:), fn(start) { start.0 == timer })
}

/// Kept: the host cancels the character's reset timer while the connection waits to
/// claim again and carries out the reset the character decides once it is claimed; the
/// reset decisions are rows of `character_rows_c4_test`.
pub fn the_reset_timer_is_cancelled_while_the_connection_waits_to_claim_and_a_reset_that_passed_is_sent_when_claimed_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, _) = game_connection_support.entered_with_quests(quests: [])
  // Sessions ends (the rule's watch 1): the wait to claim again is its own status,
  // in which the reset timer must not fire, so it is cancelled.
  let #(waiting, taken) =
    game_connection_support.feed(
      state: entered,
      event: WatchEnded(WatchId(1), step.Crashed),
    )
  assert list.contains(support.effects_of(taken), OwnEffect(CancelTimer(timer)))
    as "the wait to claim cancels the reset timer"
  let #(claiming, claim) =
    game_connection_support.feed(
      state: waiting,
      event: OwnEvent(TimerFired(TimerId(1))),
    )
  let assert Some(ask) = support.asked(claim) as "the wait ends in the claim"
  // Claimed an hour after the daily reset of Friday 2025-04-25 10:00 UTC, which
  // passed during the wait.
  let #(_, taken) =
    game_connection_support.feed_at(
      state: claiming,
      filetime: friday_11,
      event: OwnEvent(step.Answered(
        ask: ask.ask,
        outcome: step.Answer(FromSessions(Claimed)),
      )),
    )
  assert resets_sent(taken:)
    == [QuestPeriodicReset(reset_time: 1_745_575_200, periods: 1)]
    as "opcode.0x362: the client is told the daily reset that passed during the wait, with the daily bit"
  assert reset_timers(taken:) == [#(timer, 82_800_000)]
    as "the claim starts the timer for Saturday 2025-04-26 10:00 UTC, 23 hours after"
}
