//// What the unit takes from the link and the character: its inbox. While the unit is part of the
//// connection's own process, the host delivers each message at once, in the order the sender's
//// step made it, and takes the unit's answer before the next input. Types only
//// (`code_rule/import_rule`, row `MessageModule`).
////
//// ```
//// link ─ Client(seq, intent) ─▶ unit ─ Forwarded(seq, intent, facts) ─▶ character
//// character ─ Copy(revision, change, before) ─▶ unit ─ Applied(from, kind, revision) ─▶ character
//// character ─ ReportNow(request) ─▶ unit ─ Reported(from, request, report) ─▶ character
//// character ─ Release(unit_id) ─▶ unit ─ tells its map
//// character ─ Leave ─▶ unit (its viewers, casts and timers end), then Leave(unit) ─▶ map
//// ```
////
//// - **A copy is the character's value of something the unit reads** (genesis_prime/shared/unit/copy).
////   The unit applies it only above the revision it holds, writes `before` first and then its
////   own frames of the change, and answers `Applied` (genesis_prime/unit/player/copies).
//// - **The character's frames of the change ride in `before`** where the order is the unit's
////   burst after them (the answer of the ability builder before the spells its AMPs start; the
////   gain 0x1ac before 0x938); any frame the character writes after the unit's burst rides in
////   `Settled` (genesis_prime/link/message).
//// - **`UnitStart` names the character** the unit is for (`CharacterAddress`), the one it takes
////   messages from, and each of the character's messages names it. `Applied` names the unit
////   (genesis_prime/character/message), which is the pair the stale-sender rows need.
//// - **A message is typed by its sender**: `LinkMessage` is the link's and `CharacterMessage`
////   the character's; `Input` (genesis_prime/unit/input) is everything the unit's rule takes.
////   The character's outputs hold a `CharacterMessage`, so it cannot build a map notice.

import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/chat/chat_tell.{type Said}
import genesis_prime/shared/player/character_address.{type CharacterAddress}
import genesis_prime/shared/unit/copy.{type Change, type Quests}
import genesis_prime/unit/intent/unit as intent_unit

/// What the link sends the unit.
pub type LinkMessage {
  /// A client intent the character decides after the unit has read the facts it needs
  /// (`CharacterAfterUnit` in genesis_prime/link/routing): the link numbered it `seq` and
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
  /// The player sits in the chair `chair_unit_id` (the character's `claiming`): the unit tells
  /// its map `ClaimChair`, after the tells it made before. The map's answer comes back as a
  /// notice, which the unit hands the character as `ChairClaimed` or `ChairRefused`.
  ClaimChair(from: CharacterAddress, chair_unit_id: Int)
  /// The player stands up, or died, or the claim is not wanted: the unit tells its map
  /// `ReleaseChair` for `chair_unit_id`.
  ReleaseChair(from: CharacterAddress, chair_unit_id: Int)
  /// A tell for the unit's map that the character decided, built with the unit's address
  /// (`told`): the unit sends it as it is, after the tells it made before, when `from` is the
  /// character it is attached to. The map's answer comes back as a notice.
  TellMap(from: CharacterAddress, told: map_message.Told)
  /// The unit leaves its stay: its viewers, casts, strikes, resource and life timers end (the
  /// chat groups and the stay's four timers are the character's, `connection/leave`), then the
  /// character asks the map to take the player out. A camp writes no frame of its own
  /// here: 0x0594 is the link's (`link_message.ToSelect`).
  Leave(from: CharacterAddress)
  /// A line of local chat the character accepted: the unit tells its map, which relays it to
  /// each player that sees the unit (genesis_prime/shared/chat/chat_tell `Said`).
  Say(from: CharacterAddress, said: Said)
  /// A trigger of the character's that reads the unit's facts fired (`Fired`): the unit answers
  /// `Faced` with the facts at the moment it takes this, numbered `probe`.
  Probe(from: CharacterAddress, probe: Int)
  /// The character bounced `move`, which it took while paused: the unit keeps it whole and
  /// sends it again after 100 ms (`departures`), the player dead or alive for an `Ordered` move,
  /// alive only for a `Landing`. A second one replaces the first.
  DepartureHeld(from: CharacterAddress, move: character_message.Move)
  /// The character saved a bind point: the unit holds one from now on, so a press of the Recall
  /// Ability item casts (`UnitStart.bind_held` says it at the start).
  BindHeld(from: CharacterAddress)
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

/// What the host tells the unit of its own player: the connection's rule makes the one tell
/// (`exchange.TellUnit`) and the shell delivers it as the unit's mail
/// (genesis_prime/unit/mail `FromHost`).
pub type HostTold {
  /// The link's: a client intent the character decides after the unit read the facts it needs.
  FromLinkTold(message: LinkMessage)
  /// The host's decoding of a client message the unit decides itself (`Input`'s `Intended`).
  IntentTold(intent: intent_unit.Intent)
  /// The character's, naming the character: the unit takes it only from the one it is attached to.
  FromCharacterTold(message: CharacterMessage)
}
