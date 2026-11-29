//// What the unit takes from the link and the character: its inbox (the Design of #1483, 4.2 and
//// 4.3). While the unit is part of the connection's own process, the host delivers each message
//// at once, in the order the sender's step made it, and takes the unit's answer before the next
//// input. Types only (`code_rule/import_rule`, row `MessageModule`).
////
//// ```
//// link ─ Client(seq, intent) ─▶ unit ─ Forwarded(seq, intent, facts) ─▶ character
//// character ─ Copy(revision, change, before) ─▶ unit ─ Applied(from, kind, revision) ─▶ character
//// character ─ ReportNow(request) ─▶ unit ─ Reported(from, request, report) ─▶ character
//// character ─ Release(unit_id) ─▶ unit ─ tells its map
//// character ─ Leave ─▶ unit (its viewers, casts and timers end), then Leave(unit) ─▶ map
//// ```
////
//// - **A copy is the character's value of something the unit reads** (genesis_prime/shared/copy).
////   The unit applies it only above the revision it holds, writes `before` first and then its
////   own frames of the change, and answers `Applied` (genesis_prime/game/copies).
//// - **The character's frames of the change ride in `before`** where the order is the unit's
////   burst after them (the answer of the ability builder before the spells its AMPs start; the
////   gain 0x1ac before 0x938); any frame the character writes after the unit's burst rides in
////   `Settled` (genesis_prime/link/message).
//// - **`UnitStart` names the character** the unit is for (`CharacterAddress`), the one it takes
////   messages from; the character's messages here carry no `from` yet. `Applied` names the unit
////   (genesis_prime/character/message), which is the pair the stale-sender rows need.
//// - **`Message` is what the link and the character send the unit**; `Input` is everything the
////   unit's rule takes: a `Message`, the client's own intents (`Intended`), what the map, the
////   peers and the other players send (`Sent`), its timers and the two watches' ends. The
////   character's outputs hold a `Message`, so it cannot build a map notice.

import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/copies.{type Copies}
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/game/start_place.{type Place}
import genesis_prime/link/exchange.{type StaySent}
import genesis_prime/shared/character_address.{type CharacterAddress}
import genesis_prime/shared/chat_tell.{type Said}
import genesis_prime/shared/copy.{type Change}
import genesis_prime/step.{type TimerId}
import genesis_prime/unit/state.{type Identity}
import gleam/option.{type Option}

/// A message the unit takes.
pub type Message {
  /// A client intent the character decides after the unit has read the facts it needs
  /// (`CharacterAfterUnit` in genesis_prime/game/routing): the link numbered it `seq` and
  /// holds the client's next frame until the character settles that number. The unit reads
  /// the facts at the moment it takes it and forwards it (`Forwarded`).
  Client(seq: Int, intent: intent_character.Intent)
  /// The character's copy of one kind: applied only when `revision` is above the held one of
  /// that kind, after `before`, the character's frames that go first.
  Copy(revision: Int, change: Change, before: List(Frame))
  /// Report the place and health now: the character saves the player and numbered the save
  /// `request` (genesis_prime/character/message `Reported`).
  ReportNow(request: Int)
  /// The unit `unit_id` an objective counted is taken out of sight for everyone for the release
  /// time (`objective.ReleaseUnit`): the unit tells its map, after the frames before it.
  Release(unit_id: Int)
  /// The unit leaves its stay: its viewers, casts, strikes, resource and life timers end (the
  /// chat groups and the stay's four timers are the character's, `connection/leave`), then the
  /// character asks the map to take the player out. A camp writes no frame of its own
  /// here: 0x0594 is the link's (`link_message.ToSelect`).
  Leave
  /// A line of local chat the character accepted: the unit tells its map, which relays it to
  /// each player that sees the unit (genesis_prime/shared/chat_tell `Said`).
  Say(said: Said)
}

/// One input of the unit's rule.
pub type Input {
  /// What the link or the character sent.
  Received(message: Message)
  /// A message of the client the unit decides itself: movement, camp, the casts, the
  /// activations, an item use, the choice at death, a replayed level, the innate and a dash
  /// (`intent_unit.Intent`).
  Intended(intent: intent_unit.Intent)
  /// What the map or another unit sent it: the map's notices, the peers' news and moves, a
  /// relayed line, a creature's fight and a strike's answer, another player's tell and a kill's
  /// credit (`StaySent`).
  Sent(sent: StaySent)
  /// One of the unit's timers fired.
  TimerFired(timer: Timer)
  /// The watch on the unit's map ended: the map's run is over.
  MapEnded
  /// The watch on the unit's character ended.
  CharacterEnded
}

/// A timer of the unit, by the family that owns its id (`cast_state.owns`, `strike.owns`,
/// `class_resource.owns`, `player_life.owns`, `departures.owns`), decoded once where the timer
/// is taken.
pub type Timer {
  CastTimer(timer: TimerId)
  StrikeTimer
  ResourceTimer(timer: TimerId)
  RegenerationTimer(timer: TimerId)
  DeparturesTimer
}

/// What the map starts a player's unit with, in the same step as its answer to the join: the
/// unit is born whole, so the first message it takes finds its state. Its life, properties,
/// look and picture are worked out from these and the tables.
pub type UnitStart {
  UnitStart(
    /// The character the unit is for, and the only one it takes a message from.
    character: CharacterAddress,
    identity: Identity,
    /// The level the character has at the join: the unit's stat 10 afterwards, which the
    /// character's `Level` copy moves.
    level: Int,
    /// The place the unit enters at, and the health it enters with (`None` is a full one).
    place: Place,
    saved_health: Option(Int),
    /// The character's values the unit reads, each at the revision the character holds: a copy
    /// the character sent an earlier unit leaves no barrier waiting.
    copies: Copies,
  )
}
