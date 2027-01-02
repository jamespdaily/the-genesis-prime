//// What a unit starts from: who the character is, which way it
//// arrives, what the map's answer gives and what the character gives the unit it asks the map to
//// start. Types only (`code_rule/import_rule`, row `MessageModule`): the unit's start, the map's
//// join and the world entry all name them, so they sit below each of the three.

import genesis_prime/data/message/achievement_entry.{type AchievementEntry}
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/data/message/unit_create_plug.{type UnitCreatePlug}
import genesis_prime/data/table/id.{type ClassId, type RaceId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/recording/writer.{type Writer}
import genesis_prime/platform/step/step.{type ConnectionId, type Now}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/combat/ability_charges.{type Book}
import genesis_prime/shared/item/gear.{type Gear}
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/player/character_address.{type CharacterAddress}
import genesis_prime/shared/quest/visibility.{type SightKey}
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/unit/copy.{type Bars, type Quests, type Revisions}
import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}

/// What the character is, as the unit's rules read it: its race, class and faction (the
/// client's formulas, the prerequisites and the cast's targets read them) and its gender (the
/// prerequisites). It is the same for the unit's life; the path is not here, because a path
/// window change moves it (`UnitStart.path`, then the unit's `Copies.path`).
pub type Identity {
  Identity(race_id: RaceId, class_id: ClassId, faction_id: Int, gender: Int)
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
    /// The 0x262 of each plug of the plot the unit enters (`map_message.Joined.buildings`):
    /// the unit holds their ids, so it writes the 0x355 of the `ObjectsUnseen` that names one
    /// when another plug replaces it.
    buildings: List(UnitCreatePlug),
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
    /// The return place the character keeps: in a dungeon, the one of the transport the
    /// player used, which genesis_prime/data/world/dungeon `return_place` judges when the
    /// player leaves.
    return_place: Option(Place),
    /// The health the player's last save kept, which a play enters at (`player_life.entering`),
    /// and none at a join from inside the world, which enters at full health.
    saved_health: Option(Int),
    /// Whether the client's moves had the player moving when the stay it comes from ended, which
    /// a join from inside the world keeps so that a held "started moving" proc does not fire on
    /// the first move of the new stay (`movement.started_moving`); false at a play.
    moving: Bool,
    /// The visibility prerequisites of the world that fail for the character as it enters.
    hidden: Set(SightKey),
    /// Whether the character holds a bind point, which the unit's casts read for the Recall
    /// frame's button (`lua.RecallFrame.RefreshDefaultCommand`); a bind in the stay reaches the
    /// unit as `BindHeld`.
    bind_held: Bool,
    /// The character's values the unit reads, at the revisions the character holds: a copy the
    /// character sent an earlier unit leaves no barrier waiting. The unit starts with none
    /// unconfirmed (genesis_prime/unit/player/copies `entering`).
    bars: Bars,
    quests: Quests,
    items: List(HeldItem),
    schematics: Set(Int),
    /// The GenericUnlockEntry ids the account holds as the character holds them at the start: the
    /// unit's own copy of them follows each items copy (`ItemsChanged`).
    generic_unlocks: Set(Int),
    /// The Item2 ids of the looks the account has unlocked as the character holds them at the
    /// start: the unit's own copy of them follows each items copy (`ItemsChanged`).
    looks: Set(Int),
    /// The mounts the character holds at the start: the unit's own copy of them follows each
    /// items copy.
    collected: List(ability_book.Collected),
    gear: Gear,
    /// The character's path (0 to 3) as the store holds it at the start: the unit's own copy of it
    /// follows a change in the path window (`PathKind`).
    path: Int,
    /// The tier of each active tradeskill by tradeskill id as the character holds them at the
    /// start: the unit's own copy of them follows each tradeskills copy.
    tradeskill_tiers: Dict(Int, Int),
    /// The achievement entries the client holds at the start, by Achievement id: the unit's
    /// own copy of them follows each achievements copy (`AchievementsChanged`).
    achievements: Dict(Int, AchievementEntry),
    /// The group the character is in at the start (0 for none).
    group_id: Int,
    revisions: Revisions,
    /// The counters of the connection's life the unit goes on from: the move sequence
    /// number, the number of its last report, the movement kinds already logged as not
    /// relayed and the move speed setting the client last chose.
    move_seq: Int,
    report_seq: Int,
    unrelayed_logged: Set(Int),
    sprint_setting: Int,
    /// The charges the player holds of its abilities: those the last stay left at a join from
    /// inside the world, the most of each at a play (`ability_charges.settled`).
    charges: Book,
    /// Whether the last stay left a camp running, at a join from inside the world; false at a
    /// play, whose client starts with none (`camp.entering`).
    camping: Bool,
    /// The seed of the unit's random stream.
    seed: BitArray,
    /// The connection's count of unit starts, this one included, 1 for its first: the unit's
    /// stream is the base seed's sub-seed for it (`unit/state` `stream_label`).
    stay: Int,
  )
}

/// What the unit supervisor starts one unit process from:
/// the character's start, the map's placement, the connection the unit sends its writes and
/// its messages for the character to, and the accept ordinal of that connection, by which the
/// unit's shell finds the script of its player (`platform/socket/script` `Players`): its clock, its
/// timers and the hooks a replay counts its work with. The unit's draws come from
/// `start.seed` and never from the script's seed.
pub type UnitLaunch {
  UnitLaunch(
    start: UnitStart,
    placement: Placement,
    /// The player's connection, which the unit sends to and watches: its end ends the unit.
    link: ConnectionId,
    ordinal: Int,
    /// The time of the input of the host's shell that asked for the join: the unit's first
    /// input, its start, takes it from the player's script (`caused`), so it consumes no
    /// recorded line of its own.
    stamp: Now,
    /// The writer of the player's recording when its connection is recorded: the unit writes the
    /// unstamped inputs it takes through it, named by its rule (`genesis_prime/unit/supervisor`
    /// `started_by`).
    writer: Option(Writer),
  )
}
