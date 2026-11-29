//// What the character takes from the link: its inbox (the Design of #1483, 4.2).
//// While the character is part of the connection's own process, the host
//// delivers each message at once, in the order the link's step made it, with
//// the link's effects before it. The constructors are those the host uses;
//// `Client` follows with part 8.
////
//// The unit's messages carry the unit's address, and the character takes one only from the
//// unit it is attached to (4.2a). The character has no address of its own until part 8, so
//// no message to the unit names it.

import genesis_prime/game/chat
import genesis_prime/game/experience.{type Credited}
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/shown
import genesis_prime/hand_off.{type Holder}
import genesis_prime/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/message/play_character.{type PlayCharacter}
import genesis_prime/shared/chat_tell.{type Tell}
import genesis_prime/shared/copy
import genesis_prime/shared/kill_credit.{type Credit}
import genesis_prime/step.{type LogLevel}
import genesis_prime/world_map/unit_address.{type UnitAddress}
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
  /// A client intent the unit forwarded with the facts it read when it took it (the
  /// unit's `Client`): the character decides it, and the link's next frame waits for the
  /// `Settled` that names `seq`. Only the intents of the features the character owns
  /// outright (7a1: the ability builder's save) come this way.
  Forwarded(seq: Int, intent: intent_character.Intent, facts: shown.Facts)
  /// Something that happened to the player's unit, from the unit `from`.
  Event(from: UnitAddress, event: Event)
  /// A gain of experience from a source the connection still decides (a development
  /// command, a turn-in until 7a2): the character takes it as it takes a kill's.
  Credited(credited: Credited)
  /// The unit `from` applied the copy of `kind` at `revision`.
  Applied(from: UnitAddress, kind: copy.Kind, revision: Int)
  /// The map made the unit `address` the player's, made with the character's revisions: a
  /// copy sent to the unit before it leaves no barrier waiting.
  Attached(address: UnitAddress, revisions: copy.Revisions)
  /// The client's chat line (0x01C3) or whisper (0x01D4), read: the character answers it,
  /// tells it and joins no other process's work to it.
  Chatted(asked: chat.Asked)
  /// What another connection told this one: a zone line to the zone channel the player is in,
  /// or a whisper and its replies to the name group (genesis_prime/shared/chat_tell). Both
  /// arrive as one mailbox message, so the character tells them apart by the tell.
  Told(tell: Tell)
}

/// What the unit tells the character happened, in the order the unit made it.
pub type Event {
  /// A creature the player's blow killed gave `credit` (a kill's experience).
  Killed(credit: Credit)
  /// The client reported the WorldZone the player stands in (0x00F2 after the first, or
  /// 0x063A): the zone channel follows it.
  ZoneChanged(world_zone_id: Int)
  /// The client reported its terrain loaded (the first 0x00F2 of a stay) in WorldZone
  /// `world_zone_id`: the zone channel follows it, and the first report of the stay writes
  /// the zone channel's 0x01BC again.
  TerrainReady(world_zone_id: Int)
}

/// What an end writes and logs, besides the save of the player's place: a log
/// line and the notice 0x036A with a reason, each when there is one.
pub type Ending {
  Ending(log: Option(#(LogLevel, String)), notice: Option(DisconnectReason))
}
