//// The moment an ask ends, on the node's monotonic clock, as a type of its own. The time an
//// ask allows is a duration (a setting's `ask_deadline_ms`, a helper's `within_ms`); the
//// deadline is the moment that duration reaches from a start. Both are Int milliseconds, so
//// a duration given where a moment is needed compiles and is read as a moment near the
//// clock's zero, long past. The directory takes a `Deadline`, which only a moment
//// (`ending_at`) or a duration with its start (`ending_within`) makes.

/// A moment on the node's monotonic clock, in milliseconds, at which an ask ends.
pub opaque type Deadline {
  Deadline(ends_at_ms: Int)
}

/// The deadline at the moment `ends_at_ms` of the node's monotonic clock.
pub fn ending_at(ends_at_ms ends_at_ms: Int) -> Deadline {
  Deadline(ends_at_ms:)
}

/// The deadline `within_ms` after the moment `now_ms` of the node's monotonic clock.
pub fn ending_within(
  within_ms _within_ms: Int,
  now_ms _now_ms: Int,
) -> Deadline {
  todo as "the stub: a duration from a moment"
}

/// The moment of the deadline on the node's monotonic clock.
pub fn ends_at_ms(deadline: Deadline) -> Int {
  deadline.ends_at_ms
}
