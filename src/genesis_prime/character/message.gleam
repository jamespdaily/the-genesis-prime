//// What the character takes from the link: its inbox (the Design of #1483, 4.2).
//// While the character is part of the connection's own process, the host
//// delivers each message at once, in the order the link's step made it, with
//// the link's effects before it. The constructors are those the host uses;
//// `Stop`, `Pause`, `Resume` and `Client` follow with the ending with a player.

import genesis_prime/hand_off.{type Holder}
import genesis_prime/message/play_character.{type PlayCharacter}

/// A message the link sends the character.
pub type Message {
  /// The link took the client's request to play: the character starts world
  /// entry for `holder`'s account, and the link is `Playing` from this message
  /// until the character sends `ToSelect` or `Refused`.
  Start(holder: Holder, request: PlayCharacter)
}
