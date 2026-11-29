//// What a player's unit holds while it is in the world: the state the unit's rule takes and
//// returns (the Design of #1483, 4.1 and 4.5). Types only.
////
//// ```
//// character.State (the character's)     unit.State (this)
//// items, currencies, quests, chat, ...  position, life, picture of other units, casts, ...
////      ─ Copy(revision, change) ─▶ copies ─ Applied(revision) ─▶
//// ```
////
//// - The unit's own record is the 25 fields the held `Entered` has beside the character's:
////   where it stands, its life, its properties and look, its picture of the units its client
////   shows, the casts it holds and starts, the changes other casts hold on it, and what it
////   tells its map.
//// - `copies` is what the unit applies of the character's values and holds with the revision
////   it applied each at (genesis_prime/game/copies): the unit alone writes it, so it is the
////   unit's field, not the character's.
//// - `identity` is what the character is, which the unit reads and never changes in a stay.
////   The level is the unit's stat 10 and moves with the character's `Level` copy.
//// - The chat speaker is not kept: the line the unit writes for a speaker it sees
////   (genesis_prime/game/chat `said`) reads the speaker's own fields, and from the player only
////   its map, its incarnation and its faction, which `address` and `identity` hold.

import genesis_prime/game/camp
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/client_casts
import genesis_prime/game/copies
import genesis_prime/game/held_changes
import genesis_prime/game/move_stamp
import genesis_prime/game/movement
import genesis_prime/game/player_address
import genesis_prime/game/player_life
import genesis_prime/game/shown
import genesis_prime/game/start_place.{type Place}
import genesis_prime/game/strike
import genesis_prime/game/world_entry.{type Readiness}
import genesis_prime/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/shared/class_resource
import genesis_prime/shared/loadout.{type Loadout}
import genesis_prime/shared/look
import genesis_prime/shared/unit_properties
import genesis_prime/table/id.{type ClassId, type PrerequisiteId, type RaceId}
import genesis_prime/world_map/map_id.{type MapId}
import genesis_prime/world_map/unit_address.{type UnitAddress}
import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}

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

/// A player's unit in the world: the one process's state, which is one stay.
pub type State {
  State(
    identity: Identity,
    /// What the unit holds of the character's values it reads, each with the revision it was
    /// applied at (genesis_prime/game/copies).
    copies: copies.Copies,
    entered_at: Place,
    address: UnitAddress,
    map: MapId,
    incarnation: Int,
    unit_id: Int,
    unit: UnitCreatePlayer,
    loadout: Loadout,
    clock_origin_ms: Int,
    /// The units whose clients see this one, each with its player's unit id as the map named
    /// them: the unit sends everything about its own unit to them.
    viewers: Dict(UnitAddress, player_address.Viewer),
    /// The units its own client shows (genesis_prime/game/shown).
    shown: shown.Picture,
    /// The casts the client holds that the unit must end (genesis_prime/game/client_casts).
    client_casts: client_casts.Casts,
    /// The units the map reported gone.
    gone: Set(Int),
    /// What the unit holds of the moves of the units it is sent: the sight of each and the
    /// chunks held for the map's notice of their generation (genesis_prime/game/move_stamp).
    viewing: move_stamp.Viewing,
    movement: movement.State,
    readiness: Readiness,
    life: player_life.Life,
    properties: unit_properties.Properties,
    look: look.Look,
    /// The changes other players' casts hold on the unit, by caster
    /// (genesis_prime/game/held_changes).
    held: held_changes.Held,
    resources: class_resource.Resources,
    camp: camp.Camp,
    cast: cast_state.State,
    strike: strike.State,
    /// The visibility prerequisites of the world that fail for the player, as the join named
    /// them and the unit's end-of-step check last told its map
    /// (genesis_prime/game/connection/visibility_check).
    hidden: Set(PrerequisiteId),
    /// The place the player's departures terminal lands it at, from the end of its cast until
    /// the move begins (genesis_prime/game/departures); none otherwise.
    departing: Option(Place),
  )
}
