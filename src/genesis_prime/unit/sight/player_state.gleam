//// What a press at another player judges of that player, as the caster's client was told
//// of it: the picture a connection keeps of each player in sight.
////
//// ```
//// the player's 0x262 (health stat, position, race, faction, PvP flags, group) ─▶ of_appeared
//// its Health, Died, CameBack, CombatState, crowd-control news ─▶ the connection's picture changes
//// the press ─▶ genesis_prime/unit/cast/press_target `judge` ─▶ a refusal or none
//// ```
////
//// - **The state is the viewer's copy.** It changes only by news the viewer takes, so a
////   press is judged by what the caster's own client shows (`opcode.0x9d.target_checks`).
//// - **The health** is the health stat of the 0x262 (stat 0) and its Base Health (property 7,
////   the value `Unit:GetMaxHealth` reads, `0x1404584b0`), kept by the owner's `Health` and
////   `PropertiesChanged` news. A gear change tells each viewer that news too
////   (genesis_prime/unit/sight/properties `rebased`), so the copy is one news behind at
////   worst.
//// - **The place** is the last position command's x, y and z (none before one), in the
////   viewer's world and zone: the client measures the range by the unit's movement height
////   less its own lift (`0x1403b2240`, `unit.ground_lift`).
//// - **The hit radius** is the Race row's: a player's 0x262 has display id 0 and a
////   disguise changes item visuals, not the display (`hit_radius.of_playing`).
//// - **The disposition** is the viewer's faction's toward the player's (`GetUnitDispositionTo`
////   `0x14045a950`, with no threat entry between players); the opponent of a started duel is
////   Hostile and no ally, whatever its group (`disposition_toward`, `is_friendly`).
//// - **The PvP flag** is bit 0 of the 0x262's flags (`IsUnitPvpFlagged`, `0x1403b48b0`) and the
////   group id the 0x262's, then each `GroupChanged` news. The PvP flag is the 0x262's, then each
////   `PvpFlags` news.

import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_property.{type UnitProperty}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/unit/faction_level.{type Disposition}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/sight/held_state.{type HeldState}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/result

/// A player in sight, as its viewer's client holds it.
pub type PlayerState {
  PlayerState(
    alive: Bool,
    /// The health stat the viewer's client holds (stat 0).
    health: Int,
    /// The maximum health the viewer's client holds (property 7, BaseHealth).
    maximum_health: Int,
    in_combat: Bool,
    held: List(HeldState),
    place: Option(Place),
    hit_radius: Float,
    disposition: Disposition,
    pvp_flagged: Bool,
    group_id: Int,
    /// The viewer's player is in a duel with this one.
    dueling: Bool,
    /// The Faction2 id of its character.
    faction_id: Int,
  )
}

/// The health a player's copy misses: its maximum less its health, 0 for a player at full
/// health and for a copy whose health the news left above a maximum it has not yet heard of.
pub fn missing_health(state state: PlayerState) -> Int {
  int.max(state.maximum_health - state.health, 0)
}

/// The Base Health (property 7) value of the properties a 0x262 or a 0x93a carries, rounded,
/// or `Error(Nil)` when none holds it or its bits are not a finite float.
pub fn base_health_of(
  properties properties: List(UnitProperty),
) -> Result(Int, Nil) {
  use property <- result.try(
    list.find(properties, fn(property) {
      property.property_id == unit_properties.base_health.value
    }),
  )
  float32.of_column(number: property.value) |> result.map(float.round)
}

/// Whether a unit with these PvP flags is flagged: bit 0 (`IsUnitPvpFlagged`, `0x1403b48b0`).
pub fn flagged(pvp_flags pvp_flags: Int) -> Bool {
  int.bitwise_and(pvp_flags, 1) == 1
}

/// Whether the player is in the group `group_id`, 0 for no group: both ids are non-zero and
/// equal (`UnitsShareGroup` `0x140561e60`).
pub fn shares_group(group_id group_id: Int, state state: PlayerState) -> Bool {
  group_id != 0 && group_id == state.group_id
}

/// Whether the player is Friendly to a caster in the group `group_id` (0 for none): a member of
/// that group, whatever its faction, or a player of a Friendly faction. The client asks for the
/// group after a duel, a threat and the caster's PvP flag, and before the faction's level
/// (`GetUnitDispositionTo` `0x14045a950`). The viewer's duel opponent is never Friendly,
/// whatever its group and faction: the client asks for the duel first.
pub fn is_friendly(group_id group_id: Int, state state: PlayerState) -> Bool {
  !state.dueling
  && {
    shares_group(group_id:, state:)
    || state.disposition == faction_level.Friendly
  }
}

/// The player's disposition toward the viewer beyond its group: Hostile for the viewer's duel
/// opponent (`0x14045a950`), else its faction's.
pub fn disposition_toward(state state: PlayerState) -> Disposition {
  case state.dueling {
    True -> faction_level.Hostile
    False -> state.disposition
  }
}

/// Whether a cast may put no row on the unit `unit_id`, for a caster in the group `group_id`
/// (0 for none): its duel opponent, on which only the blows land, and every player who is not
/// its ally (`is_friendly`), whom an attack may not strike outside a duel. `player` is what the
/// caster's picture holds of the unit, `Error(Nil)` for a unit that is no player in its sight.
/// A server rule: the client takes a press at a flagged player and leaves its rows to the
/// server.
pub fn takes_no_row(
  unit_id unit_id: Int,
  player player: Result(PlayerState, Nil),
  group_id group_id: Int,
  duel_opponent duel_opponent: Option(Int),
) -> Bool {
  duel_opponent == Some(unit_id)
  || result.map(player, is_friendly(group_id:, state: _)) == Ok(False)
}

/// Whether a spell with these valid targets takes the player by its group, for a caster in the
/// group `group_id`: bit 16 takes only a player who shares it (`0x1403b0880`).
pub fn allows_group(
  valid_targets valid_targets: Int,
  group_id group_id: Int,
  state state: PlayerState,
) -> Bool {
  !spell_effect.has_flag(
    flags: valid_targets,
    bit: target_mechanic.valid_same_group_only,
  )
  || shares_group(group_id:, state:)
}
