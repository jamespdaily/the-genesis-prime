//// What the character takes from the link: its inbox (the Design of #1483, 4.2).
//// While the character is part of the connection's own process, the host
//// delivers each message at once, in the order the link's step made it, with
//// the link's effects before it. The constructors are those the host uses;
//// `Client` follows with part 8.

import genesis_prime/hand_off.{type Holder}
import genesis_prime/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/message/play_character.{type PlayCharacter}
import genesis_prime/step.{type LogLevel}
import gleam/option.{type Option}

/// A message the link sends the character.
pub type Message {
  /// The link took the client's request to play: the character starts world
  /// entry for `holder`'s account, and the link is `Playing` from this message
  /// until the character sends `ToSelect` or `Refused`.
  Start(holder: Holder, request: PlayCharacter)
  /// The connection ends: the character saves the player's place if it holds one,
  /// within `within_ms`, and answers `Ended`. The link takes no frame meanwhile.
  Stop(ending: Ending, within_ms: Int)
  /// Sessions ended: the character holds what it does for the stay (its timers, its map
  /// messages) until `Resume`.
  Pause
  /// The link claimed the account again: the character goes on where it was.
  Resume
}

/// What an end writes and logs, besides the save of the player's place: a log
/// line and the notice 0x036A with a reason, each when there is one.
pub type Ending {
  Ending(log: Option(#(LogLevel, String)), notice: Option(DisconnectReason))
}
