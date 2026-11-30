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

import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/intent/character as intent_character
import genesis_prime/game/intent/unit as intent_unit
import genesis_prime/game/start_place.{type Place}
import genesis_prime/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/shared/character_address.{type CharacterAddress}
import genesis_prime/shared/chat_tell.{type Said}
import genesis_prime/shared/copy.{
  type Bars, type Change, type Quests, type Revisions,
}
import genesis_prime/shared/gear.{type Gear}
import genesis_prime/shared/loadout.{type Loadout}
import genesis_prime/step.{type TimerId}
import genesis_prime/store.{type HeldItem}
import genesis_prime/table/id.{type ClassId, type PrerequisiteId, type RaceId}
import genesis_prime/unit/exchange.{type StaySent}
import genesis_prime/world_map/map_id.{type MapId}
import genesis_prime/world_map/unit_address.{type UnitAddress}
import gleam/option.{type Option}
import gleam/set.{type Set}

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
  /// The map started the unit and the character built what the client is sent between the
  /// unit's first frames and its last: the unit writes its burst with `block` as it is, then
  /// the writes it held while it was `Entering` (genesis_prime/unit/entry `begin`). Taken once,
  /// from the attached character; after a `Leave`, a `Left` or the character's end it is
  /// dropped.
  Begin(from: CharacterAddress, block: List(Frame))
}

/// One input of the unit's rule, by what sent it. A `Sent` input names no sender: the registry
/// delivers it to the unit of its address and the host drops one for an earlier stay. No rule
/// takes an `Input` as a whole: the nested host reads each kind from its own frame or message
/// and steps the unit by the leaf for it, and the unit's own taker of its inputs, which decides
/// each kind the host's arms decide today, is missing.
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
  Sent(sent: StaySent)
  /// One of the unit's timers fired.
  TimerFired(timer: Timer)
  /// The watch on the unit's map ended: the map's run is over.
  MapEnded
  /// The watch on the unit's character ended.
  CharacterEnded
  /// The map answered the character's leave: the unit has been taken out and takes nothing more
  /// (`unit/stage` `Ended`). No rule takes it: the nested host ends the unit at its leave
  /// (`unit_host.left`) and tells the character itself, and the unit's own taker of its inputs
  /// is missing.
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

/// What the character is, as the unit's rules read it: its race, class and faction (the
/// client's formulas, the prerequisites and the cast's targets read them), its gender and
/// path (the prerequisites). It is the same for the unit's life.
pub type Identity {
  Identity(
    race_id: RaceId,
    class_id: ClassId,
    faction_id: Int,
    gender: Int,
    path: Int,
  )
}

/// Which way the player comes into a world: a play from character select, or a join from
/// inside the world (the Holocrypt, a departures landing, a `!go`), which leaves the client's
/// ghost moving until the join's 0xAD reaches it (`readiness`).
pub type Arrival {
  ArrivesFromPlay
  ArrivesFromWorld
}

/// What the map's answer to the join gives the unit, with the map's id, which the answer
/// (`map_message.Joined`) does not hold and the character knows: the unit's record with its
/// unit id, the loadout, the address and incarnation the map issued and the map's clock origin.
/// It is the one value the character's start effect carries from the answer to the host and
/// `unit/entry` `start`, so that the six reach it together.
pub type Placement {
  Placement(
    map: MapId,
    address: UnitAddress,
    incarnation: Int,
    unit: UnitCreatePlayer,
    loadout: Loadout,
    clock_origin_ms: Int,
  )
}

/// What the character gives the unit it asks the map to start. The map adds its own answer
/// (`Placement`), and the unit works out its life, properties, look, resources and movement
/// from these and the tables (genesis_prime/unit/entry `start`). The link's address is not
/// here: a unit has one link for its life and no stale link can reach it.
pub type UnitStart {
  UnitStart(
    /// The character the unit is for, and the only one it takes a message from.
    character: CharacterAddress,
    identity: Identity,
    arrival: Arrival,
    /// The place the unit enters at.
    place: Place,
    /// The health the player's last save kept, which a play enters at (`player_life.entering`),
    /// and none at a join from inside the world, which enters at full health.
    saved_health: Option(Int),
    /// Whether the client's moves had the player moving when the stay it comes from ended, which
    /// a join from inside the world keeps so that a held "started moving" proc does not fire on
    /// the first move of the new stay (`movement.started_moving`); false at a play.
    moving: Bool,
    /// The visibility prerequisites of the world that fail for the character as it enters.
    hidden: Set(PrerequisiteId),
    /// The character's values the unit reads, at the revisions the character holds: a copy the
    /// character sent an earlier unit leaves no barrier waiting. The unit starts with none
    /// unconfirmed (genesis_prime/game/copies `entering`).
    bars: Bars,
    quests: Quests,
    items: List(HeldItem),
    gear: Gear,
    revisions: Revisions,
    /// The counters of the connection's life the unit goes on from: the move sequence
    /// number, the number of its last report and the movement kinds already logged as not
    /// relayed.
    move_seq: Int,
    report_seq: Int,
    unrelayed_logged: Set(Int),
    /// The seed of the unit's random stream (the Design of #1483, 6.5).
    seed: BitArray,
  )
}
