//// What the rules of the character read of the unit, as it stands at one time: the units
//// of the player's picture as a click on each reads it (`Fact`, `Talkable`), the player's
//// own life and the place it stands at. The unit builds one (genesis_prime/unit/sight/shown
//// `facts`) and sends it with each message that asks the character to decide.

import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/creature/creature_combat.{type Hostile}
import gleam/dict.{type Dict}
import gleam/option.{type Option}

/// A unit a player may talk to, as the client's click reads it: what its 0x262 gave it
/// and the body its reach and its disposition are judged on.
pub type Talkable {
  Talkable(
    /// The Creature2 row of its 0x262.
    creature_id: Creature2Id,
    /// The Faction2 id its 0x262 gave it.
    faction_id: Int,
    /// The checklist index its 0x262 gave it.
    checklist_index: Int,
    /// Where the unit stands at the time asked.
    place: Place,
    /// Creature2DisplayInfo.hitRadius of its display.
    hit_radius: Float,
    /// False for a creature that died; a static object is never created dead, so an
    /// object is always alive (`opcode.0x262.simple`).
    alive: Bool,
    /// Which player factions the unit is Hostile to.
    hostile_to: Hostile,
    /// Each crowd control state the unit is held in; a static object holds none.
    held: List(CrowdControlState),
    /// Whether an open talk goal of a public event the player is in offers a talk with the
    /// unit, or a talk with it starts a Soldier event whose goal is open.
    event_talk: Bool,
  )
}

/// What a unit is to the rules of the character, which talk to units and read nothing
/// else of the picture.
pub type Fact {
  /// A shown creature, as a click on it reads it.
  Creature(talkable: Talkable)
  /// A shown static object, as a click on it reads it.
  Object(talkable: Talkable)
  /// Another player's unit: a unit that is no creature or object. `address` is its unit's
  /// address, which a trade tells, `None` while no viewer of this player shows it; `place` is
  /// `None` until its first position command. `faction_id` is its character's Faction2 id.
  AnotherPlayer(
    address: Option(UnitAddress),
    place: Option(Place),
    hit_radius: Float,
    faction_id: Int,
  )
}

/// What the rules of the character read of the player's own life: whether it is dead,
/// whether it is in a fight, and the health a save would write.
pub type OwnLife {
  OwnLife(dead: Bool, in_combat: Bool, saved_health: Int)
}

/// What the rules of the character read of what controls the player's own unit: whether the
/// client moves it itself, and the crowd control states the unit holds.
pub type OwnControl {
  OwnControl(
    /// The server's reading of the client's `unit.0xd50`: true once the client has finished
    /// loading the world, which is when it controls the unit (`opcode.0x14e`). Open: the client's
    /// word is set by the control message of the unit, whose rule is not read.
    client_moves: Bool,
    /// Each crowd control state the unit is held in.
    held_states: List(CrowdControlState),
  )
}

/// What the rules of the character read of the unit, as it stands at one time: the
/// units of its picture by unit id, and the player's own life and place (which holds the
/// way it faces, `start_place.facing`), what controls it, and the player's own unit id, which
/// the client names as the looter of an item it took.
pub type Facts {
  Facts(
    units: Dict(Int, Fact),
    life: OwnLife,
    control: OwnControl,
    place: Place,
    own_unit_id: Int,
  )
}
