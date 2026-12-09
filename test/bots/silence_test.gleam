//// What the bot does with an absence (`silence.next`): the rule alone, with no process and no
//// clock. The cases are this project's own design, not the client's: the server answers a
//// refused 0x15a with a log line and no frame (`life.life_message`), so on a real socket a
//// refusal and an answer not yet come look the same, and only the wait's bound tells the
//// tool's timeout from the plan's verdict.
////
//// - `Final`: every absence is the plan's to decide, whatever time has passed.
//// - `Open`: an absence is pending until `wait_ms` has passed, then it is the timeout.
//// - `Open` with the news deciding (the bot's own unit marked dead, 0x88c) is the plan's:
////   the death flow, never a timeout.

import bots/silence.{type Silence, Final, Open, Pending, PlanDecides, TimedOut}
import gleam/list
import tools/owned_test

/// The wait the `Open` rows use, in milliseconds: a test value.
const wait_ms = 30_000

/// An `Open` silence of `wait_ms` over a clock that is never read: the rule takes the elapsed
/// time as given.
fn open() -> Silence {
  Open(wait_ms:, now: fn() { 0 })
}

pub fn an_absence_is_the_plans_to_decide_under_final_and_pending_under_open_until_wait_ms_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the silence, the milliseconds since the action was sent, whether the news
  // already read decides, and the verdict.
  let rows = [
    #("Final at once", Final, 0, False, PlanDecides),
    #("Final a millisecond on", Final, 1, False, PlanDecides),
    #("Final a day on", Final, 86_400_000, False, PlanDecides),
    #("Final, the news deciding", Final, 0, True, PlanDecides),
    #("Open at once", open(), 0, False, Pending),
    #("Open one millisecond short", open(), wait_ms - 1, False, Pending),
    #("Open at the wait", open(), wait_ms, False, TimedOut(wait_ms:)),
    #(
      "Open one millisecond over",
      open(),
      wait_ms + 1,
      False,
      TimedOut(wait_ms:),
    ),
    #("Open the news deciding, at once", open(), 0, True, PlanDecides),
    #(
      "Open the news deciding, over the wait",
      open(),
      wait_ms + 1,
      True,
      PlanDecides,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, silence, elapsed_ms, news_decides, verdict) = row
    assert silence.next(silence:, elapsed_ms:, news_decides:) == verdict
      as { name }
  })
}
