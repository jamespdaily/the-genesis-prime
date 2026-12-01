//// What the link takes from the character: its inbox (the Design of #1483, 4.2).
//// While the character is part of the connection's own process, the host
//// delivers each message at once, in the order the character's step made it,
//// before the next input is taken. The constructors are those the host uses.

import genesis_prime/data/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/option.{type Option}

/// A message the character sends the link.
pub type Message {
  /// The play is over and the client is in character select again: the link
  /// writes `frames` (0x0594 after a camp), then waits for the client's 0x07E0
  /// in a new character select.
  ToSelect(frames: List(Frame))
  /// World entry refused the play of the character `character_id`: the link
  /// logs `warning`, writes 0x0162 and asks the store for the list again.
  Refused(character_id: Int, warning: String)
  /// The connection is over for the character: the link writes `notice` when there is
  /// one and stops.
  Ended(notice: Option(DisconnectReason))
  /// The character has decided the client intent numbered `seq` and the unit has applied
  /// each copy it changed: the link writes `frames`, which come after the unit's burst
  /// for the intent, and takes the client's next frame. A `seq` that is not the link's
  /// unsettled one is dropped.
  Settled(seq: Int, frames: List(Frame))
  /// Frames the character writes with no client intent behind them (a gain of
  /// experience with no rise).
  Frames(frames: List(Frame))
  /// The character attached to the unit `unit`: the link takes the first `Entered` of that
  /// address as the unit's entry and holds the character's frames until it comes
  /// (genesis_prime/unit/mail).
  UnitNamed(unit: UnitAddress)
}
