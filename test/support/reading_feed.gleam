//// The readings a sampler test feeds the sampler: the test puts the reading its next tick will
//// take, and the sampler's `sample` closure takes it, so no test reads the runtime's scheduler
//// time or a clock where it asserts a share.

import genesis_prime/platform/health/report.{type Reading}

/// A feed that holds at most one reading.
pub type Feed

@external(erlang, "reading_feed_ffi", "new")
pub fn new() -> Feed

/// Puts the reading the next tick takes.
@external(erlang, "reading_feed_ffi", "put")
pub fn put(feed: Feed, reading: Reading) -> Nil

/// Takes the reading out; a tick that finds none crashes.
@external(erlang, "reading_feed_ffi", "take")
pub fn take(feed: Feed) -> Reading
