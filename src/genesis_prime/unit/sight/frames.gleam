//// The frames the game connection's rule writes about units
//// (genesis_prime/connection/connection): the player's own unit, its death and its
//// ghost, the combat log, a unit's shield, class resource, combat state, stealth, move,
//// path, creation and removal, and the leave of the world.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/combat_log.{CombatLog}
import genesis_prime/data/message/combat_log_death.{CombatLogDeath}
import genesis_prime/data/message/combat_log_entry
import genesis_prime/data/message/combat_log_resurrect.{CombatLogResurrect}
import genesis_prime/data/message/combat_log_stealth.{CombatLogStealth}
import genesis_prime/data/message/float32
import genesis_prime/data/message/guild_unit_ids.{GuildUnitIds}
import genesis_prime/data/message/guild_unit_name.{GuildUnitName}
import genesis_prime/data/message/half_float
import genesis_prime/data/message/item_visual.{type ItemVisual}
import genesis_prime/data/message/movement_face_point.{MovementFacePoint}
import genesis_prime/data/message/movement_face_unit.{MovementFaceUnit}
import genesis_prime/data/message/movement_float_vector.{MovementFloatVector}
import genesis_prime/data/message/movement_kind_10.{MovementKind10}
import genesis_prime/data/message/movement_kind_13.{MovementKind13}
import genesis_prime/data/message/movement_kind_20.{MovementKind20}
import genesis_prime/data/message/movement_kind_21.{MovementKind21}
import genesis_prime/data/message/movement_kind_26.{MovementKind26}
import genesis_prime/data/message/movement_kind_5.{MovementKind5}
import genesis_prime/data/message/movement_mode.{MovementMode}
import genesis_prime/data/message/movement_move_asked.{MovementMoveAsked}
import genesis_prime/data/message/movement_path.{MovementPath}
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/movement_state_flags.{MovementStateFlags}
import genesis_prime/data/message/movement_time.{MovementTime}
import genesis_prime/data/message/movement_timed_path.{MovementTimedPath}
import genesis_prime/data/message/player_health.{PlayerHealth}
import genesis_prime/data/message/relayed_movement.{type RelayedMovement}
import genesis_prime/data/message/resurrection_window.{ResurrectionWindow}
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_bones_changed.{UnitBonesChanged}
import genesis_prime/data/message/unit_combat_state.{UnitCombatState}
import genesis_prime/data/message/unit_create_bind_point
import genesis_prime/data/message/unit_create_creature.{type UnitCreateCreature}
import genesis_prime/data/message/unit_create_door
import genesis_prime/data/message/unit_create_ghost.{UnitCreateGhost}
import genesis_prime/data/message/unit_create_mailbox
import genesis_prime/data/message/unit_create_player.{
  type UnitCreatePlayer, UnitCreatePlayer,
}
import genesis_prime/data/message/unit_create_portal
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/message/unit_create_tail.{UnitCreateTail}
import genesis_prime/data/message/unit_death_state.{UnitDeathState}
import genesis_prime/data/message/unit_float_stat_changed.{UnitFloatStatChanged}
import genesis_prime/data/message/unit_group_changed.{UnitGroupChanged}
import genesis_prime/data/message/unit_item_visuals_changed.{
  UnitItemVisualsChanged,
}
import genesis_prime/data/message/unit_movement.{UnitMovement}
import genesis_prime/data/message/unit_properties_changed.{UnitPropertiesChanged}
import genesis_prime/data/message/unit_property.{type UnitProperty}
import genesis_prime/data/message/unit_pvp_flags.{UnitPvpFlags}
import genesis_prime/data/message/unit_stat_absorption.{UnitStatAbsorption}
import genesis_prime/data/message/unit_stat_change
import genesis_prime/data/message/unit_stat_changed.{UnitStatChanged}
import genesis_prime/data/message/unit_stat_interrupt_armor.{
  UnitStatInterruptArmor,
}
import genesis_prime/data/message/unit_stat_level.{UnitStatLevel}
import genesis_prime/data/message/unit_stat_sheathed.{UnitStatSheathed}
import genesis_prime/data/message/unit_stat_shield.{UnitStatShield}
import genesis_prime/data/message/unit_stealth.{UnitStealth}
import genesis_prime/data/message/unit_title.{UnitTitle}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Facing, type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_route_phase
import genesis_prime/shared/creature/creature_turn.{type Face}
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/creature/creature_unit_type.{type CreatureUnitType}
import genesis_prime/shared/creature/static_object.{
  type Created, CreatedBindPoint, CreatedCreature, CreatedDoor, CreatedMailbox,
  CreatedPortal, CreatedWithChecklist,
}
import genesis_prime/shared/item/look
import genesis_prime/shared/server_clock
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_frame
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/life/player_life
import genesis_prime/unit/life/resurrection
import genesis_prime/unit/movement/movement
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam_community/maths

/// A yes or no as the 1-bit value a message holds it in: 1 for yes.
pub fn bit(yes: Bool) -> Int {
  use <- bool.guard(when: yes, return: 1)
  0
}

/// 0x88c {unit, dead, 0, 0}: the unit died or came back (`opcode.0x88c`); the
/// 5-bit value is not read and the 32-bit one is used only for a unit under
/// client control that comes back, so both are 0.
pub fn death_state_frame(unit_id unit_id: Int, dead dead: Bool) -> Frame {
  let body =
    bit_stream.must(
      UnitDeathState(unit_id:, dead: bit(dead), unread_3: 0, health: 0),
      unit_death_state.encode,
    )
  Frame(message_id: unit_death_state.message_id, body:)
}

/// 0x247 of type 22 when `died`, else 23, for the unit (`opcode.0x247.death`).
pub fn combat_log_frame(unit_id unit_id: Int, died died: Bool) -> Frame {
  let body =
    bit_stream.must(
      CombatLog(entry: case died {
        True -> combat_log_entry.Death(CombatLogDeath(unit_id:))
        False -> combat_log_entry.Resurrect(CombatLogResurrect(unit_id:))
      }),
      combat_log.encode,
    )
  Frame(message_id: combat_log.message_id, body:)
}

/// The ghost's 0x262 of type 23 at `place`: the character's id, realm, name,
/// race, class, gender, title and bone values as the player's own 0x262 has
/// them (the client draws the ghost's face from the bones when the race and
/// gender have them), the group id, guild name, guild type and guild ids 0 or
/// empty, and the player's tail with the ghost's position and rotation and the
/// sheathed stat alone, since the create reader is shared by every unit type
/// (`0x140096970`, `0x140096970.ghost_fields`, `opcode.0x262.ghost`,
/// `unit.weapon_sheathed`).
fn ghost_created_frame(
  entered entered: unit_state.State,
  place place: Place,
  now now: Now,
) -> Frame {
  let player = appearance_at(entered:, place:, now:)
  let body =
    bit_stream.must(
      UnitCreateGhost(
        unit_id: unit_id_range.ghost_unit_id(unit_id: entered.unit_id),
        character_id: player.character_id,
        realm_id: player.realm_id,
        name: player.name,
        race_id: player.race_id,
        class_id: player.class_id,
        gender: player.gender,
        group_id: 0,
        guild_name: "",
        guild_type: 0,
        guild_ids: [],
        bone_values: player.bone_values,
        title_id: player.title_id,
        tail: UnitCreateTail(..player.tail, stats: [unit_fields.sheathed()]),
      ),
      unit_create_ghost.encode,
    )
  Frame(message_id: unit_create_ghost.message_id, body:)
}

/// 0x1b3 with the ghost's id, dead or not, the choices `offered`
/// (`resurrection.offered`, `opcode.0x1b3`) and no cost, penalty, cooldown or forced
/// release.
fn resurrection_window_frame(
  ghost_unit_id ghost_unit_id: Int,
  dead dead: Bool,
  offered offered: List(resurrection.Choice),
) -> Frame {
  let body =
    bit_stream.must(
      ResurrectionWindow(
        ghost_unit_id:,
        wake_here_cost: player_life.window_zero,
        death_penalty_ms: player_life.window_zero,
        dead: bit(dead),
        choices: resurrection.flags(choices: offered),
        caster_asked: 0,
        wake_here_cooldown_ms: player_life.window_zero,
        forced_release_ms: player_life.window_zero,
      ),
      resurrection_window.encode,
    )
  Frame(message_id: resurrection_window.message_id, body:)
}

/// The frame of a message about the player's own unit to its own client: 0x89a,
/// 0x938 of stat 20, 0x92f with no reason bit (`opcode.0x92f`: the bits name a
/// fall or a breath), and the death's: 0x88c, 0x247, the ghost's 0x262 at the
/// body's place, 0x1b3, the ghost's 0x355 and 0x636 for the ghost or the body.
pub fn own_unit_frame(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  now now: Now,
  written written: player_life.Written,
) -> Frame {
  let unit_id = entered.unit_id
  let ghost_unit_id = unit_id_range.ghost_unit_id(unit_id:)
  case written {
    player_life.OwnCombatState(in_combat:) ->
      combat_state_frame(unit_id:, in_combat:)
    player_life.OwnShield(shield:) -> shield_frame(unit_id:, shield:)
    player_life.OwnInterruptArmor(armor:) ->
      interrupt_armor_frame(unit_id:, armor:)
    player_life.OwnAbsorption(absorption:) ->
      absorption_frame(unit_id:, absorption:)
    player_life.OwnHealth(health:) -> {
      let body =
        bit_stream.must(
          PlayerHealth(unit_id:, health:, reason_mask: 0),
          player_health.encode,
        )
      Frame(message_id: player_health.message_id, body:)
    }
    player_life.OwnDeathState(dead:) -> death_state_frame(unit_id:, dead:)
    player_life.OwnDeathLogged -> combat_log_frame(unit_id:, died: True)
    player_life.OwnStateBlocked(
      caster_unit_id:,
      spell4_id:,
      state:,
      points:,
      result:,
    ) ->
      cast_frame.control_logged_frame(
        caster_unit_id:,
        unit_id:,
        spell4_id:,
        state:,
        removed: False,
        armor_hit: points,
        result:,
      )
    player_life.OwnCameBackLogged -> combat_log_frame(unit_id:, died: False)
    player_life.GhostCreated(place:) ->
      ghost_created_frame(entered:, place:, now:)
    player_life.OwnResurrectionWindow(dead:) ->
      resurrection_window_frame(
        ghost_unit_id:,
        dead:,
        offered: resurrection.offered(
          tables:,
          body: movement.place(entered.movement),
        ),
      )
    player_life.GhostRemoved ->
      unit_frame.unit_removed_frame(unit_id: ghost_unit_id)
    player_life.ControlGiven(to: player_life.ControlGhost) ->
      unit_frame.control_granted_frame(unit_id: ghost_unit_id)
    player_life.ControlGiven(to: player_life.ControlBody) ->
      unit_frame.control_granted_frame(unit_id:)
  }
}

/// 0x89a: the unit is in a fight or out of one (`opcode.0x89a`).
pub fn combat_state_frame(
  unit_id unit_id: Int,
  in_combat in_combat: Bool,
) -> Frame {
  let body =
    bit_stream.must(
      UnitCombatState(unit_id:, in_combat: bit(in_combat)),
      unit_combat_state.encode,
    )
  Frame(message_id: unit_combat_state.message_id, body:)
}

/// 0x938 of stat 20: the unit's shield (`opcode.0x938`), the one stat the server
/// sends by it (`opcode.0x938.resource_stats`).
pub fn shield_frame(unit_id unit_id: Int, shield shield: Int) -> Frame {
  stat_frame(
    unit_id:,
    change: unit_stat_change.Shield(UnitStatShield(value: shield)),
  )
}

/// 0x938 of stat 10: the unit's level, which the client raises to the value
/// (`opcode.0x938`, `0x140029820`).
pub fn level_frame(unit_id unit_id: Int, level level: Int) -> Frame {
  stat_frame(
    unit_id:,
    change: unit_stat_change.Level(UnitStatLevel(value: level)),
  )
}

/// 0x938 of stat 15: the unit's weapon is sheathed (1) or drawn (0), which the client applies
/// with `SetUnitSheathed` (`unit.weapon_sheathed`, `0x140470650`).
pub fn sheathed_frame(unit_id unit_id: Int, sheathed sheathed: Bool) -> Frame {
  stat_frame(
    unit_id:,
    change: unit_stat_change.Sheathed(UnitStatSheathed(value: bit(sheathed))),
  )
}

/// 0x938 of stat 21: the unit's current Interrupt Armor, which the client clamps to 0 and
/// the unit's maximum (`opcode.0x938.interrupt_armor`).
pub fn interrupt_armor_frame(unit_id unit_id: Int, armor armor: Int) -> Frame {
  stat_frame(
    unit_id:,
    change: unit_stat_change.InterruptArmor(UnitStatInterruptArmor(value: armor)),
  )
}

/// 0x938 of stat 22: the unit's absorption, the sum of its absorb pools, which the client
/// stores as sent (`opcode.0x938`, `0x14064fb40`).
pub fn absorption_frame(
  unit_id unit_id: Int,
  absorption absorption: Int,
) -> Frame {
  stat_frame(
    unit_id:,
    change: unit_stat_change.Absorption(UnitStatAbsorption(value: absorption)),
  )
}

/// 0x93a: the unit's `properties` changed, each with its base and its value, which the
/// client stores as sent (`opcode.0x93a`).
pub fn properties_changed_frame(
  unit_id unit_id: Int,
  properties properties: List(UnitProperty),
) -> Frame {
  let body =
    bit_stream.must(
      UnitPropertiesChanged(unit_id:, properties:),
      unit_properties_changed.encode,
    )
  Frame(message_id: unit_properties_changed.message_id, body:)
}

fn stat_frame(
  unit_id unit_id: Int,
  change change: unit_stat_change.UnitStatChange,
) -> Frame {
  let body =
    bit_stream.must(
      UnitStatChanged(unit_id:, change:),
      unit_stat_changed.encode,
    )
  Frame(message_id: unit_stat_changed.message_id, body:)
}

/// 0x935 of the stat of resource slot `slot`: the unit's slot now holds `value`,
/// the only message after a unit's creation that sets a resource slot
/// (`opcode.0x935`, `opcode.0x938.resource_stats`); slot -1 is Focus, stat 1.
pub fn resource_frame(
  unit_id unit_id: Int,
  slot slot: Int,
  value value: Float,
) -> Frame {
  let body =
    bit_stream.must(
      UnitFloatStatChanged(
        unit_id:,
        stat_id: unit_fields.resource_stat_id(slot:),
        value: float32.to_bits(value),
      ),
      unit_float_stat_changed.encode,
    )
  Frame(message_id: unit_float_stat_changed.message_id, body:)
}

/// 0x8f5 {unit, stealthed}: the unit entered or left stealth (`opcode.0x8f5`).
pub fn unit_stealth_frame(
  unit_id unit_id: Int,
  stealthed stealthed: Bool,
) -> Frame {
  let body =
    bit_stream.must(
      UnitStealth(unit_id:, stealthed: bit(stealthed)),
      unit_stealth.encode,
    )
  Frame(message_id: unit_stealth.message_id, body:)
}

/// 0x933 {unit, item visuals}: the unit's item visuals change, a display 0 emptying its
/// slot (`opcode.0x933`, `opcode.0x933.empty_display`).
pub fn item_visuals_frame(
  unit_id unit_id: Int,
  item_visuals item_visuals: List(ItemVisual),
) -> Frame {
  let body =
    bit_stream.must(
      UnitItemVisualsChanged(unit_id:, item_visuals:),
      unit_item_visuals_changed.encode,
    )
  Frame(message_id: unit_item_visuals_changed.message_id, body:)
}

/// 0x931 {unit, bones}: the bone values that take the place of the ones the client holds for
/// the unit (`opcode.0x931`).
pub fn unit_bones_frame(unit_id unit_id: Int, bones bones: List(Int)) -> Frame {
  let body =
    bit_stream.must(
      UnitBonesChanged(unit_id:, bone_values: bones),
      unit_bones_changed.encode,
    )
  Frame(message_id: unit_bones_changed.message_id, body:)
}

/// 0x4ae {unit, name, type} and 0x4d4 {unit, ids}: the guild a unit in view shows on its
/// nameplate, `None` when the client holds it already, and the guilds it is in (`opcode.0x4ae`,
/// `opcode.0x4d4`); an empty name and no ids for none.
pub fn unit_guild_frames(
  unit_id unit_id: Int,
  named named: Option(#(String, Int)),
  guild_ids guild_ids: List(Int),
) -> List(Frame) {
  let ids =
    Frame(
      message_id: guild_unit_ids.message_id,
      body: bit_stream.must(
        GuildUnitIds(unit_id:, guild_ids:),
        guild_unit_ids.encode,
      ),
    )
  case named {
    None -> [ids]
    Some(#(guild_name, guild_type)) -> [
      Frame(
        message_id: guild_unit_name.message_id,
        body: bit_stream.must(
          GuildUnitName(unit_id:, guild_name:, guild_type:),
          guild_unit_name.encode,
        ),
      ),
      ids,
    ]
  }
}

/// 0x189 {unit, title}: the title shown on the unit, 0 for none (`opcode.0x189`): the client
/// sets the unit's title, a unit it does not know is ignored.
pub fn unit_title_frame(unit_id unit_id: Int, title_id title_id: Int) -> Frame {
  let body = bit_stream.must(UnitTitle(unit_id:, title_id:), unit_title.encode)
  Frame(message_id: unit_title.message_id, body:)
}

/// 0x936 {unit, group}: the group the unit is in, 0 for none (`opcode.0x936`): the client sets
/// the unit's group id, a unit it does not know is ignored. 0x262 carries the id only at the
/// unit's creation, so a change reaches a client that has the unit, its own included, by this
/// frame.
pub fn unit_group_frame(unit_id unit_id: Int, group_id group_id: Int) -> Frame {
  let body =
    bit_stream.must(
      UnitGroupChanged(unit_id:, group_id:),
      unit_group_changed.encode,
    )
  Frame(message_id: unit_group_changed.message_id, body:)
}

/// 0x8BD: the unit's PvP flags, bit 0 flagged (`opcode.0x8bd`).
pub fn unit_pvp_flags_frame(
  unit_id unit_id: Int,
  pvp_flags pvp_flags: Int,
) -> Frame {
  let body =
    bit_stream.must(UnitPvpFlags(unit_id:, pvp_flags:), unit_pvp_flags.encode)
  Frame(message_id: unit_pvp_flags.message_id, body:)
}

/// 0x247 of type 24 for the unit: it entered stealth, or is leaving it
/// (`opcode.0x247.type24`).
pub fn stealth_logged_frame(
  unit_id unit_id: Int,
  exiting exiting: Bool,
) -> Frame {
  let body =
    bit_stream.must(
      CombatLog(
        entry: combat_log_entry.Stealth(CombatLogStealth(
          unit_id:,
          exiting: bit(exiting),
        )),
      ),
      combat_log.encode,
    )
  Frame(message_id: combat_log.message_id, body:)
}

/// The create flag that marks a unit stealthed: its stealth state is 2 from its
/// creation (`opcode.0x262.unit_fields`, flag 16).
const stealthed_create_flag = 16

/// The player's own record at `place`, stamped from the map's clock, from the
/// origin `Joined` carried (`map.server_time`), with the current base and value of each
/// property a live modifier changes (`unit_properties.overlay`), the item visuals a live
/// disguise shows (`look.visuals`), and the create flag 16 while the player is stealthed,
/// which a viewer that first sees the unit needs (`cast_state.stealthed`).
pub fn appearance_at(
  entered entered: unit_state.State,
  place place: Place,
  now now: Now,
) -> UnitCreatePlayer {
  let #(position, rotation) = player_unit.standing(place:)
  UnitCreatePlayer(
    ..entered.unit,
    tail: UnitCreateTail(
      ..entered.unit.tail,
      create_flags: case cast_state.stealthed(cast: entered.cast) {
        True ->
          int.bitwise_or(entered.unit.tail.create_flags, stealthed_create_flag)
        False -> entered.unit.tail.create_flags
      },
      properties: unit_properties.overlay(
        listed: entered.unit.tail.properties,
        properties: entered.properties,
      ),
      item_visuals: look.visuals(look: entered.look),
      movement_commands: [
        start_movement.Position(position),
        start_movement.Rotation(rotation),
      ],
      server_time_estimate_start: server_clock.server_time(
        origin_ms: entered.clock_origin_ms,
        monotonic_ms: now.monotonic_ms,
      ),
    ),
  )
}

/// 0x638 for a move of another player's unit, with the reset bit 0 (the unit's
/// movement is not rebuilt) and the kept bit 0 (opcode.0x638).
pub fn unit_moved_frame(
  unit_id unit_id: Int,
  server_time_ms server_time_ms: Int,
  commands commands: List(RelayedMovement),
) -> Frame {
  moved_frame(unit_id:, server_time_ms:, reset: 0, kept: 0, commands:)
}

/// 0x638 the client takes at once, with the reset bit 1 and the kept bit 0: each one the server
/// moves a player's own unit with (genesis_prime/unit/movement/in_world_move
/// `movement_frame`), and another player's unit put on a mount or taken off it.
pub fn unit_placed_at_once_frame(
  unit_id unit_id: Int,
  server_time_ms server_time_ms: Int,
  commands commands: List(RelayedMovement),
) -> Frame {
  moved_frame(unit_id:, server_time_ms:, reset: 1, kept: 0, commands:)
}

/// 0x638 for a creature the server moves: the reset bit 0 and the kept bit 1, which
/// the client stores as the unit's ground-follow flag and which turns its ground lift on
/// (`unit.ground_lift.server_commands`).
///
/// `replaces_route` is the reset bit: set when the viewer's copy of the creature walks a route and this frame
/// replaces that walk by anything else, which clears the client's whole movement of the unit, the route walk
/// included (the first frame after a `Routed` path; `opcode.0x638`, the reset bit, read by the client's handler
/// and not run live: a live check settles it). Every other creature frame keeps it clear.
fn creature_moved_frame(
  unit_id unit_id: Int,
  server_time_ms server_time_ms: Int,
  replaces_route replaces_route: Bool,
  commands commands: List(RelayedMovement),
) -> Frame {
  moved_frame(
    unit_id:,
    server_time_ms:,
    reset: bit(replaces_route),
    kept: 1,
    commands:,
  )
}

fn moved_frame(
  unit_id unit_id: Int,
  server_time_ms server_time_ms: Int,
  reset reset: Int,
  kept kept: Int,
  commands commands: List(RelayedMovement),
) -> Frame {
  let body =
    bit_stream.must(
      UnitMovement(
        unit_id:,
        server_time: server_time_ms,
        reset_movement: reset,
        kept:,
        commands:,
      ),
      unit_movement.encode,
    )
  Frame(message_id: unit_movement.message_id, body:)
}

/// 0x638 for a creature that runs a path: kind 0, the map's time the path starts at
/// (`movement_command.kind_0`), and kind 4, its points (a kind 4 holds 1023 at most) at its
/// speed as a half float, type 0 (straight lines) and mode 0 (`movement_command.kind_4`). A thrown
/// creature's timed path is kind 0 and kind 3, each point with its own map time
/// (`movement_command.kind_3`), or kind 2 for a path of one point, and a kind 14 when
/// the throw turns it. A run ends with kinds 10, 13, 21 and 26, each with its blend bit 1, kind 21
/// being kind 18 for the unit a chase faces (`path_defaults`), so the client takes the velocity, the requested move, the facing and the
/// state from the path itself and plays the walk or run animation by the pace that move gives
/// (`movement_command.defaults_with_kind_4_path`, `unit.pace`); every
/// creature frame keeps the second bit 1, which turns the client's ground lift on
/// (`creature_moved_frame`); a flight ends
/// with the stop with state 0, so a creature thrown mid-run stops running and its arc is not
/// pulled down by the lift (`unit.ground_lift.server_commands`). None for a creature
/// that stands, a speed no half float holds, or a path of more points than a kind 4 holds.
pub fn path_frame(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  path path: creature_path.Path,
  face face: Option(Face),
  now_ms now_ms: Int,
  replaces_route replaces_route: Bool,
) -> Option(Frame) {
  case path {
    creature_path.Standing(..) -> None
    creature_path.Routed(key:, base_ms:, cycles:, ..) ->
      Some(route_frame(entered:, unit_id:, key:, base_ms:, cycles:, now_ms:))
    creature_path.Timed(first:, rest:, turned_to:) -> {
      let server_time = fn(monotonic_ms) {
        server_clock.server_time(
          origin_ms: entered.clock_origin_ms,
          monotonic_ms:,
        )
      }
      let move = case rest {
        [] -> relayed_movement.Position(player_unit.standing(place: first.1).0)
        [_, ..] ->
          relayed_movement.TimedPath(MovementTimedPath(
            times: [first, ..rest]
              |> list.map(fn(point) { server_time(point.0) }),
            points: [first, ..rest]
              |> list.map(fn(point) { vector_of(point.1) }),
          ))
      }
      let turn = case turned_to {
        None -> []
        Some(facing) -> [turned_at_once(facing:)]
      }
      Some(creature_moved_frame(
        unit_id:,
        server_time_ms: server_time(first.0),
        replaces_route:,
        commands: list.flatten([
          [relayed_movement.Time(MovementTime(time: server_time(first.0)))],
          [move],
          turn,
          stopped(state_flags: 0),
        ]),
      ))
    }
    creature_path.Running(from:, via:, to:, started_ms:, speed:) -> {
      let points = [from, ..list.append(via, [to])]
      use <- bool.guard(
        when: list.length(points) > creature_path.most_points,
        return: None,
      )
      case half_float.to_bits(value: speed) {
        Error(Nil) -> None
        Ok(speed) -> {
          let time =
            server_clock.server_time(
              origin_ms: entered.clock_origin_ms,
              monotonic_ms: started_ms,
            )
          Some(
            creature_moved_frame(
              unit_id:,
              server_time_ms: time,
              replaces_route:,
              commands: [
                relayed_movement.Time(MovementTime(time:)),
                relayed_movement.Path(MovementPath(
                  points: list.map(points, vector_of),
                  speed:,
                  path_type: 0,
                  mode: 0,
                )),
                ..path_defaults(face:)
              ],
            ),
          )
        }
      }
    }
  }
}

/// The 0x638 of each unit the picture shows that moves on a path, in unit id order: a creature or pet written again
/// from where it is at `now_ms` (`creature_path.rest_of`), and a platform that rides (`platform_frame`). A player's
/// client takes them at its first terrain-ready report, so each walk starts where the server holds the unit then and
/// not where the held frames of the entry started it. No frame for a creature that stands, has landed or has
/// arrived, nor for a player or another object.
pub fn moving_paths_framed(
  entered entered: unit_state.State,
  now_ms now_ms: Int,
) -> List(Frame) {
  shown.in_unit_order(picture: entered.shown)
  |> list.filter_map(fn(entry) {
    let #(unit_id, picture) = entry
    case picture {
      shown.ShownCreature(path:, face:, ..) ->
        path_frame(
          entered:,
          unit_id:,
          path: creature_path.rest_of(path:, now_ms:),
          face:,
          now_ms:,
          replaces_route: False,
        )
        |> option.to_result(Nil)
      shown.ShownPet(path:) ->
        path_frame(
          entered:,
          unit_id:,
          path: creature_path.rest_of(path:, now_ms:),
          face: None,
          now_ms:,
          replaces_route: False,
        )
        |> option.to_result(Nil)
      shown.ShownObject(..) ->
        dict.get(entered.platforms, unit_id)
        |> result.map(platform_frame(entered:, unit_id:, platform: _, now_ms:))
      shown.ShownPlayer(..) -> Error(Nil)
    }
  })
}

/// 0x638 for a platform that rides its path: kind 0, the map's time now, kind 24, state 0, kind 14, the way its
/// path faces, taken at once, and kind 5, the path from where the platform is now. Where that is comes from the
/// map's clock alone (`creature_route_phase.created`), so every player is sent one height. A client draws the
/// platform late by the time the unit's first message waited before the client handled it, since the client fixes the
/// unit's clock then (`movement_command.kind_0`, FitServerTime `0x14079ab90`). The frame written again at the first
/// terrain-ready report corrects a platform shown at the entry. One that comes into sight during a later move inside
/// the same map (a pad) is not corrected. Both bits are 0: with the second set the client would lift a platform below
/// the ground onto it (`unit_moved_frame`).
pub fn platform_frame(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  platform platform: creature_route_book.Platform,
  now_ms now_ms: Int,
) -> Frame {
  let creature_route_book.Platform(route:, row:, start_elapsed_ms:, facing:) =
    platform
  let #(base_ms, cycles) =
    creature_route_phase.created(
      route:,
      start_elapsed_ms:,
      clock_origin_ms: entered.clock_origin_ms,
      now_ms:,
    )
  let time =
    server_clock.server_time(
      origin_ms: entered.clock_origin_ms,
      monotonic_ms: now_ms,
    )
  unit_moved_frame(unit_id:, server_time_ms: time, commands: [
    relayed_movement.Time(MovementTime(time:)),
    relayed_movement.StateFlags(MovementStateFlags(flags: 0)),
    turned_at_once(facing:),
    spline_walk(route:, row:, base_ms:, cycles:, now_ms:),
  ])
}

/// 0x638 for a creature that walks its route (`creature_path.Routed`): kind 0, the connection's own time `now_ms`
/// (the time offset below is the route's elapsed time at that same moment, so the elapsed time is counted once; with
/// the walk's start time as the command time instead, a start before the clock's oldest kept sample would place
/// the unit far from where it was meant, `movement_command.kind_0`), the walk mode 0, the state, move and rotation
/// defaults, each with its blend bit 1, so the client takes the pace and the facing from the route
/// (`movement_command.kind_5.pace_and_facing`), and kind 5 (`spline_walk`).
fn route_frame(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  key key: creature_route_book.RouteKey,
  base_ms base_ms: Int,
  cycles cycles: Int,
  now_ms now_ms: Int,
) -> Frame {
  let #(route, row) = creature_route_book.found(key:)
  let time =
    server_clock.server_time(
      origin_ms: entered.clock_origin_ms,
      monotonic_ms: now_ms,
    )
  creature_moved_frame(
    unit_id:,
    server_time_ms: time,
    replaces_route: False,
    commands: [
      relayed_movement.Time(MovementTime(time:)),
      relayed_movement.Mode(MovementMode(mode: 0)),
      relayed_movement.StateDefault(MovementKind26(blends: 1)),
      relayed_movement.MoveDefault(MovementKind13(blends: 1)),
      relayed_movement.RotationDefault(MovementKind21(blends: 1)),
      spline_walk(route:, row:, base_ms:, cycles:, now_ms:),
    ],
  )
}

/// Kind 5 for a unit on a route: the spline, the data's speed as a 32-bit float (-1.0 is the spline's own
/// timing), start position 0, the offset as the half floats it was rounded to, the mode the route is walked in
/// (`creature_route_book.walked_mode`, not the row's data mode) and `creature_route_phase.time_offset`, with blend
/// 0 and the two unread bits 0 (`movement_command.kind_5.fields`).
fn spline_walk(
  route route: creature_route.Route,
  row row: creature_route_book.SpawnRoute,
  base_ms base_ms: Int,
  cycles cycles: Int,
  now_ms now_ms: Int,
) -> RelayedMovement {
  let #(offset_x, offset_y, offset_z) = creature_route.offset_bits(route:)
  relayed_movement.SplineWalk(MovementKind5(
    spline_id: row.spline_id,
    speed: float32.to_bits(row.speed),
    start_position: 0,
    offset_x:,
    offset_y:,
    offset_z:,
    mode: creature_route.mode_of(route:).number,
    time_offset: creature_route_phase.time_offset(
      route:,
      base_ms:,
      cycles:,
      now_ms:,
    ),
    blends: 0,
    unread_11: 0,
    unread_12: 0,
  ))
}

/// Kind 14 with its bit clear: the client takes the yaw, pitch and roll at once.
fn turned_at_once(facing facing: Facing) -> RelayedMovement {
  relayed_movement.Rotation(MovementRotation(
    yaw: float32.to_bits(facing.yaw),
    pitch: float32.to_bits(facing.pitch),
    roll: float32.to_bits(facing.roll),
    blends: 0,
  ))
}

/// 0x638 for a creature that stands at `place` from monotonic time `at_ms`, though
/// the client may still run a path it was sent: kind 0, the map's time, and kind 2
/// at the place with its blend bit 0. A kind 2 with its bit clear starts a new
/// segment in the list the kind 4 path is linked into (`0x1407138f0`
/// ApplyMoveCommandSetPosition, `movement_command.kind_4`), and the client starts
/// due segments in order, so the unit is placed at once and the path no longer
/// runs (`0x140714120` StartDuePositionSegments). The command is the one that
/// puts a unit at a place in its 0x262 (`0x1400ad350` reads it). It ends with the stop with
/// the ground bit 0x100 (`stopped`), which ends the walk animation of a unit that ran.
pub fn placed_frame(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  place place: Place,
  at_ms at_ms: Int,
  replaces_route replaces_route: Bool,
) -> Frame {
  let time =
    server_clock.server_time(
      origin_ms: entered.clock_origin_ms,
      monotonic_ms: at_ms,
    )
  creature_moved_frame(
    unit_id:,
    server_time_ms: time,
    replaces_route:,
    commands: [
      relayed_movement.Time(MovementTime(time:)),
      relayed_movement.Position(player_unit.standing(place:).0),
      ..stopped(state_flags: on_the_ground_flag)
    ],
  )
}

/// Bit 0x100, on the ground, is what lets the client's ground lift pull a unit above the
/// ground down by up to 2 (`unit.ground_lift.server_commands`), so a creature's state
/// always holds it when the creature stands. A stop sets the unit's requested move and state
/// explicitly, since the client reads its walk animation from the state's bit 0x2 and the
/// requested move's length (`unit.pace`), and neither expires.
const on_the_ground_flag = 0x100

/// Kinds 10, 13, 21 and 26, each with its blend bit 1: the velocity, the requested move, the
/// rotation and the state of a unit that runs a kind 4 path are the client's own defaults for
/// it. The move default is the current leg's velocity and zero after the path's end, the
/// state default derives the moving bit from it and holds 0x100 in mode 0, and the rotation
/// default faces each leg and keeps the last at the end
/// (`movement_command.defaults_with_kind_4_path`, `movement_command.kind_13`,
/// `movement_command.kind_21`). A creature that faces a unit (a chase) takes kind 18 for that
/// unit in place of kind 21, so it goes on facing the unit along the path and after the end
/// (`movement_command.kind_18`); a walk home, which faces a point, and any other run keep kind 21.
fn path_defaults(face face: Option(Face)) -> List(RelayedMovement) {
  let rotation = case face {
    Some(creature_turn.Unit(unit_id:)) ->
      relayed_movement.FaceUnit(MovementFaceUnit(unit_id:, blends: 1))
    Some(creature_turn.Point(..))
    | Some(creature_turn.Fixed(..))
    | Some(creature_turn.Home(..))
    | Some(creature_turn.Spinning(..))
    | None -> relayed_movement.RotationDefault(MovementKind21(blends: 1))
  }
  [
    relayed_movement.VelocityDefault(MovementKind10(blends: 1)),
    relayed_movement.MoveDefault(MovementKind13(blends: 1)),
    rotation,
    relayed_movement.StateDefault(MovementKind26(blends: 1)),
  ]
}

/// Kind 11 zero and kind 24 holding `state_flags`: the unit stands, with the ground bit when
/// it is on the ground and without it in a flight, whose arc the lift must not pull down.
fn stopped(state_flags state_flags: Int) -> List(RelayedMovement) {
  [
    relayed_movement.MoveAsked(MovementMoveAsked(x: 0, y: 0, z: 0, blends: 1)),
    relayed_movement.StateFlags(MovementStateFlags(flags: state_flags)),
  ]
}

/// 0x638 that turns a creature standing at `standing_at`, in the map's time of `at_ms`: kind
/// 0, then the rotation the face is. A unit is faced by kind 18 and a point by kind 19, each
/// with the blend bit set, so the client turns the creature over half a second and keeps it
/// facing the unit or the point (`movement_command.kind_18`, `movement_command.kind_19`,
/// `0x140715c00`). A `Fixed` facing is kind 14 with the bit clear, which takes it at once
/// (`0x140715350`), so a creature killed or held stays as it was. A creature turning on itself
/// is kind 20 with the time already gone as its offset, its blend bit clear as the client's own
/// writer leaves it (`movement_command.kind_20.blend_and_writer`). A `Home` facing, the creature
/// arriving at its spawn, is written as kind 19 toward the point 1 m from `standing_at` along
/// the facing, so the client blends the turn instead of showing a snap (kind 14's own blend
/// timing is not read, `0x140785050`; the choice to blend it is the server's). That kind 19 holds only
/// while the creature stands: it keeps facing the point as the creature moves. It carries yaw
/// and pitch only, so a roll is dropped, and a facing within about 0.004 rad of straight up or
/// down shows yaw 0, which is what the client's direction-to-angles gives there
/// (`0x1401b3170`). No kind 2 or 3 is in the frame: the creature's position is left as it is.
pub fn face_frame(
  entered entered: unit_state.State,
  unit_id unit_id: Int,
  standing_at standing_at: Place,
  face face: Face,
  at_ms at_ms: Int,
) -> Frame {
  let time =
    server_clock.server_time(
      origin_ms: entered.clock_origin_ms,
      monotonic_ms: at_ms,
    )
  let turn = case face {
    creature_turn.Unit(unit_id: faced) ->
      relayed_movement.FaceUnit(MovementFaceUnit(unit_id: faced, blends: 1))
    creature_turn.Point(place:) ->
      face_point(
        x: start_place.x(place),
        y: start_place.y(place),
        z: start_place.z(place),
      )
    creature_turn.Spinning(from:, turns:, duration_ms:, started_ms:) ->
      relayed_movement.Spin(MovementKind20(
        yaw: float32.to_bits(from.yaw),
        pitch: float32.to_bits(from.pitch),
        roll: float32.to_bits(from.roll),
        duration_ms:,
        turn_rate: half_float.client_bits(
          value: turns *. maths.tau() /. { int.to_float(duration_ms) /. 1000.0 },
        ),
        time_offset: int.max(0, at_ms - started_ms),
        blends: 0,
      ))
    creature_turn.Fixed(facing:) ->
      relayed_movement.Rotation(MovementRotation(
        yaw: float32.to_bits(facing.yaw),
        pitch: float32.to_bits(facing.pitch),
        roll: float32.to_bits(facing.roll),
        blends: 0,
      ))
    creature_turn.Home(facing:) -> {
      // 1 m from the unit along the facing: the client's yaw and pitch of a direction are the
      // atan2 of its negated x and z and the arcsine of its y (`0x1401b3170`), so the
      // direction is (-sin yaw cos pitch, sin pitch, -cos yaw cos pitch).
      let level = maths.cos(facing.pitch)
      face_point(
        x: start_place.x(standing_at) -. maths.sin(facing.yaw) *. level,
        y: start_place.y(standing_at) +. maths.sin(facing.pitch),
        z: start_place.z(standing_at) -. maths.cos(facing.yaw) *. level,
      )
    }
  }
  creature_moved_frame(
    unit_id:,
    server_time_ms: time,
    replaces_route: False,
    commands: [relayed_movement.Time(MovementTime(time:)), turn],
  )
}

fn face_point(x x: Float, y y: Float, z z: Float) -> RelayedMovement {
  relayed_movement.FacePoint(MovementFacePoint(
    x: float32.to_bits(x),
    y: float32.to_bits(y),
    z: float32.to_bits(z),
    blends: 1,
  ))
}

fn vector_of(place: Place) -> movement_float_vector.MovementFloatVector {
  MovementFloatVector(
    x: float32.to_bits(start_place.x(place)),
    y: float32.to_bits(start_place.y(place)),
    z: float32.to_bits(start_place.z(place)),
  )
}

/// 0x262 for a creature, as its process built it, of the creature's unit type
/// (genesis_prime/shared/creature/creature_unit `body`).
pub fn creature_created_frame(
  unit unit: UnitCreateCreature,
  unit_type unit_type: CreatureUnitType,
) -> Frame {
  let body =
    bit_stream.must(unit, fn(unit) { creature_unit.body(unit:, unit_type:) })
  Frame(message_id: unit_create_creature.message_id, body:)
}

/// 0x262 for a static object, as the map built it.
pub fn object_created_frame(unit unit: Created) -> Frame {
  case unit {
    CreatedCreature(message) ->
      Frame(
        message_id: unit_create_creature.message_id,
        body: bit_stream.must(message, unit_create_creature.encode),
      )
    CreatedWithChecklist(message) ->
      Frame(
        message_id: unit_create_static.message_id,
        body: bit_stream.must(message, unit_create_static.encode),
      )
    CreatedDoor(message) ->
      Frame(
        message_id: unit_create_door.message_id,
        body: bit_stream.must(message, unit_create_door.encode),
      )
    CreatedMailbox(message) ->
      Frame(
        message_id: unit_create_mailbox.message_id,
        body: bit_stream.must(message, unit_create_mailbox.encode),
      )
    CreatedBindPoint(message) ->
      Frame(
        message_id: unit_create_bind_point.message_id,
        body: bit_stream.must(message, unit_create_bind_point.encode),
      )
    CreatedPortal(message) ->
      Frame(
        message_id: unit_create_portal.message_id,
        body: bit_stream.must(message, unit_create_portal.encode),
      )
  }
}
