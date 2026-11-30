//// What the unit sends the host, by who takes it (the Design of #1483, 4.2 and 4.2a): each
//// message names the unit that sent it, and the host drops one from a unit it is not attached
//// to. While the unit is part of the connection's own process the host takes each message at
//// once, in the order the unit made it. Types only (`code_rule/import_rule`, row
//// `MessageModule`).
////
//// ```
//// unit ─ Entered(from, frames) ─▶ link   the burst: the unit is attached, the character's held frames follow
//// unit ─ Wrote(from, frames)   ─▶ link   frames of the unit's own, in the order it made them
//// unit ─ Gone(from)            ─▶ link   the unit has ended: the next `Entered` is another unit's
//// unit ─ Told(message)         ─▶ character (genesis_prime/character/message)
//// ```

import genesis_prime/connection/frame.{type Frame}
import genesis_prime/world_map/unit_address.{type UnitAddress}

/// What the link takes from a unit.
pub type LinkMail {
  /// The unit has written its burst and the client holds the player: the link attaches it and
  /// writes `frames` first, then what the character wrote before it.
  Entered(from: UnitAddress, frames: List(Frame))
  /// Frames the attached unit writes.
  Wrote(from: UnitAddress, frames: List(Frame))
  /// The unit has ended: the link holds the character's frames until the next unit enters.
  Gone(from: UnitAddress)
}
