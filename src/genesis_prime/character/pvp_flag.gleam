//// The player's PvP flag as the client is told it.

import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/deadline_timer.{type DeadlineTimer}
import gleam/option.{type Option, None}

/// Where the player's flag stands.
pub type Flag {
  /// Not flagged.
  Off
  /// Flagged.
  On
  /// Flagged until the monotonic time `until_ms`.
  GoingOff(until_ms: Int)
}

/// What a decision leaves: the flag, the frames for the player's client and the moves of its
/// timer.
pub type Decided {
  Decided(flag: Flag, frames: List(Frame), moves: List(DeadlineTimer))
}

pub fn wished(
  flag _flag: Flag,
  on _on: Bool,
  now_ms _now_ms: Int,
  off_ms _off_ms: Int,
) -> Option(Decided) {
  None
}

pub fn due(flag flag: Flag, now_ms _now_ms: Int) -> Decided {
  Decided(flag:, frames: [], moves: [])
}

/// The flags of 0x8bd and 0x262 for the flag.
pub fn bits(flag _flag: Flag) -> Int {
  0
}

pub fn next_deadline(flag _flag: Flag) -> Option(Int) {
  None
}

/// What a join from inside the world tells the client of a running time.
pub fn join_frames(flag _flag: Flag, now_ms _now_ms: Int) -> List(Frame) {
  []
}

/// 0x013E: the time until the flag goes off.
pub fn timer_frame(time_left_ms _time_left_ms: Int) -> Frame {
  Frame(message_id: 0, body: <<>>)
}

/// 0x013D: the flag no longer goes off.
pub fn timer_ended_frame() -> Frame {
  Frame(message_id: 0, body: <<>>)
}
