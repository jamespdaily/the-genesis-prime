//// The time a character that is offline was last in the world, as the client reads it: below
//// 0.0 days, since 0.0 or more shows it online (`opcode.0x599.last_online`). The one second an
//// age is never below is the server's guess.

import genesis_prime/platform/last_online
import tools/owned_test

const day = 86_400_000

pub fn an_offline_time_is_never_0_or_above_test() -> Nil {
  use <- owned_test.run(10_000)
  assert last_online.offline_days(last_saved_ms: 0, now_ms: day) == -1.0
  assert last_online.offline_days(last_saved_ms: 0, now_ms: day / 2) == -0.5
  // Saved this moment, and a saved time ahead of now: a second ago.
  let a_second = -1000.0 /. 86_400_000.0
  assert last_online.offline_days(last_saved_ms: day, now_ms: day) == a_second
  assert last_online.offline_days(last_saved_ms: day + 5000, now_ms: day)
    == a_second
  assert a_second <. 0.0
}
