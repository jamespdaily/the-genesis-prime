//// The time since a character was last in the world as the client reads it (layer: platform; no
//// process): a float of days below 0.0. A float of 0.0 or more shows the character online
//// (`opcode.0x599.last_online`), so a character that is offline is never sent one. The friends
//// list and the guild roster both send it.

import gleam/int

const ms_a_day = 86_400_000

/// The least age an offline character is sent, in milliseconds: one that left this moment counts
/// as a second ago, since an age of 0 ms would be 0.0 and show it online. The client draws
/// anything under a minute as 1 minute. A second is this server's guess.
const least_age_ms = 1000

/// The days since a character that is offline was last saved, at `now_ms`: below 0.0, also for
/// a saved time equal to now or ahead of it.
pub fn offline_days(
  last_saved_ms last_saved_ms: Int,
  now_ms now_ms: Int,
) -> Float {
  days_ago(int.max(now_ms - last_saved_ms, least_age_ms))
}

/// A time `age_ms` in the past as the client reads it: in days, below 0.0.
pub fn days_ago(age_ms: Int) -> Float {
  0.0 -. int.to_float(age_ms) /. int.to_float(ms_a_day)
}
