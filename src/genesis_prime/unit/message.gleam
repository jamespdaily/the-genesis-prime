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
////   messages from, and each of the character's messages names it. `Applied` names the unit
////   (genesis_prime/character/message), which is the pair the stale-sender rows need.
//// - **A message is typed by its sender**: `LinkMessage` is the link's, `CharacterMessage` the
////   character's, and `Input` is everything the unit's rule takes, with what the map, the
////   peers and the other players send (`Sent`), its timers and the two watches' ends. The
////   character's outputs hold a `CharacterMessage`, so it cannot build a map notice.

import genesis_prime/character/message as character_message
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/game/start_place.{type Place}
import genesis_prime/shared/character_address.{type CharacterAddress}
import genesis_prime/shared/chat_tell.{type Said}
import genesis_prime/shared/copy.{type Change, type Quests}
import genesis_prime/step.{type TimerId}
import genesis_prime/unit/exchange.{type StaySent}
import genesis_prime/world_map/unit_address.{type UnitAddress}

/// What the link sends the unit.
pub type LinkMessage {
  /// A client intent the character decides after the unit has read the facts it needs
  /// (`CharacterAfterUnit` in genesis_prime/game/routing): the link numbered it `seq` and
  /// holds the client's next frame until the character settles that number. The unit reads
  /// the facts at the moment it takes it and forwards it (`Forwarded`).
  Client(seq: Int, intent: intent_character.Intent)
}

/// What the character sends the unit, each naming the character (`from`): the unit takes it
/// only from the character it is attached to (`unit/state.State.character`).
pub type CharacterMessage {
  /// The character's copy of one kind: applied only when `revision` is above the held one of
  /// that kind, after `before`, the character's frames that go first.
  Copy(
    from: CharacterAddress,
    revision: Int,
    change: Change,
    before: List(Frame),
  )
  /// Report the place and health now: the character saves the player and numbered the save
  /// `request` (genesis_prime/character/message `Reported`).
  ReportNow(from: CharacterAddress, request: Int)
  /// The unit `unit_id` an objective counted is taken out of sight for everyone for the release
  /// time (`objective.ReleaseUnit`): the unit tells its map, after the frames before it.
  Release(from: CharacterAddress, unit_id: Int)
  /// The unit leaves its stay: its viewers, casts, strikes, resource and life timers end (the
  /// chat groups and the stay's four timers are the character's, `connection/leave`), then the
  /// character asks the map to take the player out. A camp writes no frame of its own
  /// here: 0x0594 is the link's (`link_message.ToSelect`).
  Leave(from: CharacterAddress)
  /// A line of local chat the character accepted: the unit tells its map, which relays it to
  /// each player that sees the unit (genesis_prime/shared/chat_tell `Said`).
  Say(from: CharacterAddress, said: Said)
  /// A trigger of the character's that reads the unit's facts fired (`Fired`): the unit answers
  /// `Faced` with the facts at the moment it takes this, numbered `probe`.
  Probe(from: CharacterAddress, probe: Int)
  /// The character bounced `move`, which it took while paused: the unit keeps it whole and
  /// sends it again after 100 ms (`departures`), the player dead or alive for an `Ordered` move,
  /// alive only for a `Landing`. A second one replaces the first.
  DepartureHeld(from: CharacterAddress, move: character_message.Move)
  /// A development command placed the player at `place` in its world: the unit's current cast
  /// stops as the client's 0x83c stops it, then the unit is placed (the placement's frames and
  /// tells).
  Place(from: CharacterAddress, place: Place)
  /// The map started the unit and the character built what the client is sent between the
  /// unit's first frames and its last: the unit takes `quests`, the quest copy the login
  /// settled, as its own value with no frame (the frames are in `block`), writes its burst with
  /// `block` as it is, then the writes it held while it was `Entering`
  /// (genesis_prime/unit/entry `begin`). Taken once, from the attached character; after a
  /// `Leave`, a `Left` or the character's end it is dropped.
  Begin(from: CharacterAddress, block: List(Frame), quests: Quests)
}

/// One input of the unit's rule, by what sent it: the unit's taker (genesis_prime/unit/take)
/// takes every one. A `Sent` input names the address it was sent to, and the unit drops one
/// for an earlier unit of the connection.
pub type Input {
  FromLink(message: LinkMessage)
  /// A message of the client the unit decides itself: movement, camp, the casts, the
  /// activations, an item use, the choice at death, a replayed level, the innate and a dash
  /// (`intent_unit.Intent`), which the host reads from the client's frame.
  Intended(intent: intent_unit.Intent)
  FromCharacter(message: CharacterMessage)
  /// What the map or another unit sent it: the map's notices, the peers' news and moves, a
  /// relayed line, a creature's fight and a strike's answer, another player's tell and a kill's
  /// credit (`StaySent`).
  Sent(address: UnitAddress, sent: StaySent)
  /// One of the unit's timers fired.
  TimerFired(timer: Timer)
  /// The watch on the unit's map ended: the map's run is over.
  MapEnded
  /// The watch on the unit's character ended.
  CharacterEnded
  /// The map answered the character's leave: the unit has been taken out and takes nothing more
  /// of the client; it tells the character it ended (`unit/stage` `Ended`).
  Left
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
