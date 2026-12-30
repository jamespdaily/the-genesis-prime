//// The player's PvP flag: whether it is on, and the time until a flag turned off goes. The
//// character decides it (genesis_prime/character/pvp_flag_step).
////
//// ```
//// Off ──0x173 on──▶ On ──0x173 off──▶ GoingOff(until) ──the time──▶ Off
////                   ▲                        │
////                   └────────0x173 on────────┘
//// ```
////
//// - **The client's wish** is 1 bit. It sends 0 only while it shows the flag with no time
////   running, and 1 while the time runs, which keeps the flag (`opcode.0x173`).
//// - **On is at once,** and a flag turned off stays on for the game number
////   `pvp_flag_off_ms`, each time in full: both are the server's choice, 5 minutes a marked
////   guess.
//// - **The time shown** is the client's countdown of 0x13e, ended by 0x13d. It does not clear
////   the flag, so the server sends 0x8bd at the end (`opcode.0x13e`, `opcode.0x13d`).
//// - **In combat** the client sends no wish (`opcode.0x173`), and the character drops one that
////   comes. A duel's two are in combat from its start, so their button sends nothing.
//// - **A wish that changes nothing** can still come: the client counts the time down on its
////   own, so a 0 sent as the time ends can arrive after the flag went off here.

import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/pvp_flag_timer.{PvpFlagTimer}
import genesis_prime/data/message/pvp_flag_timer_ended.{PvpFlagTimerEnded}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/deadline_timer.{type DeadlineTimer}
import gleam/list
import gleam/option.{type Option, None, Some}

/// Where the player's flag stands.
pub type Flag {
  /// Not flagged.
  Off
  /// Flagged.
  On
  /// Turned off, and flagged until the monotonic time `until_ms`.
  GoingOff(until_ms: Int)
}

/// What a decision leaves: the flag, the frames for the player's client and the moves of its
/// timer.
pub type Decided {
  Decided(flag: Flag, frames: List(Frame), moves: List(DeadlineTimer))
}

/// What the flag does not do.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "the flag is lost at a logout, and nothing forces it: no zone and no quest turns it on",
      "flagged players cannot attack each other outside a duel: the press at a flagged player of the other faction is taken and puts nothing on that player, no blow and no row",
      "no condition reads the flag: prerequisite type 217 (is PvP flagged, `Prerequisite.prerequisiteTypeId.217`) is not evaluated, so what stands behind one is not decided by it",
      "the client shows a flagged player's items at item level 90 outside a match, and the server gives no scaled stats",
    ],
    fn(missing) { gap.Entry(area: "PvP flag", missing:) },
  )
}

/// The client's wish for the flag `on` or off, at `now_ms`; `None` for a wish that changes
/// nothing.
pub fn wished(
  flag flag: Flag,
  on on: Bool,
  now_ms now_ms: Int,
  off_ms off_ms: Int,
) -> Option(Decided) {
  case flag, on {
    Off, True -> Some(moved_to(flag:, after: On, frames: [], now_ms:))
    On, False -> {
      let after = GoingOff(until_ms: now_ms + off_ms)
      let frames = [timer_frame(time_left_ms: off_ms)]
      Some(moved_to(flag:, after:, frames:, now_ms:))
    }
    GoingOff(..), True ->
      Some(moved_to(flag:, after: On, frames: [timer_ended_frame()], now_ms:))
    Off, False | On, True | GoingOff(..), False -> None
  }
}

fn moved_to(
  flag flag: Flag,
  after after: Flag,
  frames frames: List(Frame),
  now_ms now_ms: Int,
) -> Decided {
  Decided(
    flag: after,
    frames:,
    moves: deadline_timer.moved(
      before: next_deadline(flag:),
      after: next_deadline(flag: after),
      now_ms:,
    ),
  )
}

/// The flag's timer fired at `now_ms`: the flag goes once its time has passed, and a firing
/// before it starts the timer again for what is left.
pub fn due(flag flag: Flag, now_ms now_ms: Int) -> Decided {
  let after = case flag {
    GoingOff(until_ms:) if until_ms <= now_ms -> Off
    GoingOff(..) | Off | On -> flag
  }
  Decided(
    flag: after,
    frames: [],
    // The timer that fired is not running.
    moves: deadline_timer.moved(
      before: None,
      after: next_deadline(flag: after),
      now_ms:,
    ),
  )
}

/// The PvP flags of 0x8bd and 0x262 for the flag: bit 0, flagged (`opcode.0x8bd`).
pub fn bits(flag flag: Flag) -> Int {
  case flag {
    Off -> 0
    On | GoingOff(..) -> 1
  }
}

/// The moment the flag goes by itself, when its time runs.
pub fn next_deadline(flag flag: Flag) -> Option(Int) {
  case flag {
    GoingOff(until_ms:) -> Some(until_ms)
    Off | On -> None
  }
}

/// What a join from inside the world tells the client at `now_ms`: the rest of a running time.
/// The client keeps its game object and is sent no 0x25E, which carries the time at a play.
pub fn join_frames(flag flag: Flag, now_ms now_ms: Int) -> List(Frame) {
  case flag {
    GoingOff(until_ms:) if until_ms > now_ms -> [
      timer_frame(time_left_ms: until_ms - now_ms),
    ]
    GoingOff(..) | Off | On -> []
  }
}

/// 0x013E: the time until the flag goes off.
pub fn timer_frame(time_left_ms time_left_ms: Int) -> Frame {
  Frame(
    message_id: pvp_flag_timer.message_id,
    body: bit_stream.must(PvpFlagTimer(time_left_ms:), pvp_flag_timer.encode),
  )
}

/// 0x013D: the flag no longer goes off.
pub fn timer_ended_frame() -> Frame {
  Frame(
    message_id: pvp_flag_timer_ended.message_id,
    body: bit_stream.must(PvpFlagTimerEnded, pvp_flag_timer_ended.encode),
  )
}
