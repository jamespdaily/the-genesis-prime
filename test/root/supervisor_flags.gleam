//// Reads a running supervisor's own settings, so a test checks what the
//// supervisor holds and not what the code that built it says.

import gleam/erlang/process.{type Pid}
import gleam/otp/static_supervisor.{type Strategy}

/// A supervisor's restart strategy, its restart intensity (the restarts it
/// allows) and its period (the seconds those restarts must fall in).
pub type Flags {
  Flags(strategy: Strategy, intensity: Int, period: Int)
}

/// The flags of the running supervisor with this pid. It reads the state of
/// OTP 29.1.3's `supervisor` module, whose record `state` holds the strategy,
/// intensity and period in fields 3, 6 and 7; any other shape stops the
/// caller with a message.
@external(erlang, "supervisor_flags_ffi", "read")
pub fn read(supervisor: Pid) -> Flags

/// The restart intensity and the period of the running `simple_one_for_one` supervisor with
/// this pid (a factory supervisor, as pgo's connection supervisor is), whose strategy `Flags`
/// has no variant for; any supervisor of another strategy stops the caller with a message.
@external(erlang, "supervisor_flags_ffi", "read_factory")
pub fn read_factory(supervisor: Pid) -> #(Int, Int)
