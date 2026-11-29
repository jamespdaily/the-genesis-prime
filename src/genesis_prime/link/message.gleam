//// What the link takes from the character: its inbox (the Design of #1483, 4.2).
//// While the character is part of the connection's own process, the host
//// delivers each message at once, in the order the character's step made it,
//// before the next input is taken. The constructors are those the host uses.

import genesis_prime/connection/frame.{type Frame}
import genesis_prime/message/disconnect_reason.{type DisconnectReason}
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
}
