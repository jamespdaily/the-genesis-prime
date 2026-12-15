//// The store deadline's two makers. Expected values come from these places.
//// - The ask's deadline is the moment its time allowed reaches from the input's time
////   (`genesis_prime/platform/step/asking` `real_deadline`, once `taken_ms + ask.deadline_ms -
////   at.monotonic_ms`), so a duration from a start is the start plus the duration.
//// A duration passed where a deadline is needed does not compile: the directory and
//// `worker.ask` take a `Deadline`, which no Int is. That refusal is the type's, not a test's.

import genesis_prime/platform/step/deadline
import tools/owned_test

pub fn a_duration_cannot_be_passed_as_a_deadline_test() -> Nil {
  use <- owned_test.run(10_000)
  assert deadline.ending_within(within_ms: 2000, now_ms: 5000)
    == deadline.ending_at(ends_at_ms: 7000)
    as "a deadline 2000 ms after the moment 5000 is the moment 7000"
  assert deadline.ending_within(within_ms: -1000, now_ms: 5000)
    == deadline.ending_at(ends_at_ms: 4000)
    as "a time already past is a moment before the start, not refused"
  assert deadline.ends_at_ms(deadline.ending_within(
      within_ms: 2000,
      now_ms: 5000,
    ))
    == 7000
    as "the moment of the deadline is the start plus the duration"
}
