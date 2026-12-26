//// The unit's entry into a world: the unit starts
//// from the character's `UnitStart` and the map's answer, and `begin` writes the burst the
//// client orders, with the character's block between its first and last frames. The character
//// builds the block and everything it keeps (genesis_prime/character/world_entry `joined`); nothing
//// here reads the session.
////
//// ```
//// map ─ Joined(record, loadout, address, incarnation, clock origin) ─▶ character (`joined`)
//// character ─ UnitStart ─▶ start ─▶ unit in Entering (state whole, nothing written)
//// character ─ Begin(from, block) ─▶ begin ─▶ Write 0xAD, 0x262, 0x19B, the block,
////                                           0x636 (or the ghost's frames), the life's outs,
////                                           0xF1, 0x61, then `GroupChanged` to the map for a
////                                           player in a group; the writes held while Entering
////                                           are `held`, which the shell sends after the burst
//// ```
////
//// - **The order** is the client's (0x1403b5ad0, 0x14057a630, 0x1403c74d0; the header of
////   genesis_prime/character/world_entry): 0xAD first, 0x262 before 0x19B, the block after 0x19B,
////   0x636, 0xF1 and 0x61 after the block. The held writes follow the burst and the character's
////   frames of the entry (the chat burst), as they did when the map's news reached a player
////   inline: the client has a player only after the burst, and whether the map's notice or `Begin`
////   came first at the unit changes no order. The standing spells (the innate's passive and the worn items' equip
////   spells, which the client never casts) start right after `begin`, in the same step, by the
////   cast rule's `standing_changed`, and before any frame of the character's.
//// - **A `Begin` is taken once, from the attached character, while `Entering`**; one that
////   comes after a `Leave`, a `Left`, the end of its map or its character, or an earlier
////   `Begin`, is dropped with a debug log and writes nothing. A unit that is left before `Begin`
////   writes no burst.
//// - **While `Entering` the unit holds its writes** (`holding`): an input changes its state as
////   when entered, and what it writes goes after the burst. The unit's process takes inputs
////   between its start and `Begin`.
//// - **The character's other frames of the entry** (the chat burst, the system line, a
////   released barrier's frames) are the character's: the link writes them after the unit's
////   first frames.
//// - **0xF1 and 0x61.** 0xF1 carries Normal difficulty, prime level 0, flags 0 and the send
////   interval 125 ms, the client's own until 0xF1 arrives (opcode.0xf1.fields); a value below 25
////   is raised to 25. 0x61 has an empty body and 0xF1 sets the flag loading's last stage waits on
////   (0x1403b67e0).
//// - **0x636** carries the player's unit id, the value 0 and the reset bit 1
////   (vector.opcode.0x636.body); a player that enters dead is given control of its ghost by its
////   life's outs instead (`player_life.entering`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/enter_world.{EnterWorld}
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_send_interval.{MovementSendInterval}
import genesis_prime/data/message/player_entered_world.{PlayerEnteredWorld}
import genesis_prime/data/message/unit_create_player.{
  type UnitCreatePlayer, UnitCreatePlayer,
}
import genesis_prime/data/message/unit_is_player.{UnitIsPlayer}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type Now, LogDebug}
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/look
import genesis_prime/shared/player/character_address.{type CharacterAddress}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_frame
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/life/life_effect as connection_life_effect
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/copies
import genesis_prime/unit/stage.{Ended, Entered, Entering, Stopped}
import genesis_prime/unit/start.{type Placement, type UnitStart}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set

/// The movement send interval 0xF1 carries, in milliseconds: 125, the client's own until 0xF1
/// arrives (opcode.0xf1, 0x140c3a004).
const movement_send_interval_ms = 125

/// Why a unit cannot start; the connection ends and the text is logged as an error. The
/// character's own check of the same rows comes first (`world_entry` `joined`, with its
/// character's level, which the record's stat 10 equals), so the connection meets this fault
/// only if the tables change between the two.
pub type Fault {
  /// The tables have no Base Health row for the character's level, or the base combat row, so
  /// the gear's bases and the maximum health are unknown (`gear.bases`, `gear.describe`).
  NoBaseHealth(text: String)
}

/// The unit, whole and `Entering`: the record the map gave with the worn gear's visuals,
/// bases and properties and the class resource and dash (`player_unit`), the unit's
/// properties, resources and look, the movement at the place it enters (with the moving flag a
/// join from inside the world keeps) and the life it enters with (`player_life.entering`, from
/// the saved health and the gear's maximum), made from `start`, the map's `placement` and the
/// tables. A play enters at the health its last save kept, capped at the maximum, and at full
/// health when none was kept; the Holocrypt's join enters at full health (the server's choice).
pub fn start(
  start start: UnitStart,
  placement placement: Placement,
  unit_settings unit_settings: UnitSettings,
) -> Result(unit_state.State, Fault) {
  let tables = unit_settings.tables
  let worn = start.gear
  let level = unit_state.level_in(unit: placement.unit)
  let assert Ok(resource) =
    class_resource.of_class(
      classes: unit_settings.class_resources,
      class_id: start.identity.class_id,
    )
    as "character creation makes only playable classes, and the content load refuses a table with no resource for one"
  use bases <- result.try(
    gear.bases(
      tables:,
      gear: worn,
      level:,
      focus_pool: class_resource.focus_pool(resource:),
    )
    |> result.map_error(fn(error) { NoBaseHealth(text: gear.describe(error:)) }),
  )
  use max_health <- result.try(
    gear.max_health(tables:, gear: worn, level:)
    |> result.map_error(fn(error) { NoBaseHealth(text: gear.describe(error:)) }),
  )
  let unit =
    placement.unit
    |> player_unit.with_gear(
      replacing: [],
      item_visuals: worn.visuals,
      bases:,
      defaults: unit_properties.defaults(tables:),
      shield: gear.shield_capacity(gear: worn),
    )
    |> player_unit.with_resource(resource:)
    |> player_unit.with_dash
    |> player_unit.with_sprint_energy
  let unit = UnitCreatePlayer(..unit, group_id: start.group_id)
  let properties =
    unit_properties.new(
      defaults: unit_properties.defaults(tables:),
      listed: unit.tail.properties,
      level:,
    )
  let resources = class_resource.new(resource:, properties:)
  let unit =
    player_unit.with_focus(
      record: unit,
      value: class_resource.focus_held(resources:),
    )
  let #(life, life_effects) =
    player_life.entering(
      saved: start.saved_health,
      max_health:,
      shield: full_shield(unit:),
      regeneration: player_life.regeneration(
        numbers: unit_settings.numbers,
        properties:,
        shield: worn.properties.shield,
      ),
      place: start_place.within_the_worlds_box(start.place),
    )
  let unit =
    unit
    |> player_unit.with_integer_stat(
      stat_id: unit_fields.health_stat,
      value: player_life.health(life:),
    )
    |> with_shield_stat(worn:, shield: player_life.shield(life:))
  let state =
    unit_state.new(
      start:,
      derived: unit_state.Derived(
        map: placement.map,
        address: placement.address,
        incarnation: placement.incarnation,
        unit_id: unit.unit_id,
        unit:,
        loadout: placement.loadout,
        clock_origin_ms: placement.clock_origin_ms,
        movement: movement.entered_moving(
          place: start.place,
          moving: start.moving,
        ),
        life:,
        properties:,
        look: look.new(base: unit.tail.item_visuals),
        resources:,
      ),
    )
  Ok(
    unit_state.State(
      ..state,
      buildings: placement.buildings
        |> list.map(fn(building) { building.unit_id })
        |> set.from_list,
      stage: Entering(held: [], life: life_effects),
    ),
  )
}

/// The burst, written by the unit that is `Entering` for `from`, its attached character:
/// 0xAD and the place, 0x262 and 0x19B, `block` as it is, the player's control, the life's
/// outs, 0xF1 and 0x61, and not the held writes (`held`). The unit is
/// `Entered` after it. Any other stage, or a `from` that is not the attached character, is a
/// debug log and no change.
pub fn begin(
  state state: unit_state.State,
  from from: CharacterAddress,
  block block: List(Frame),
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  case state.stage {
    Entering(life: life_effects, ..) if from == state.character -> {
      let entered = unit_state.State(..state, stage: Entered)
      let burst =
        list.flatten([
          [
            out.Write(
              enter_world_frame(place: start_place.within_the_worlds_box(
                state.entered_at,
              )),
            ),
            out.Write(unit_frame.unit_created_frame(unit: state.unit)),
            out.Write(unit_is_player_frame(unit_id: state.unit_id)),
          ],
          list.map(block, fn(frame) { out.Write(frame) }),
          control_at_entry(life: state.life, unit_id: state.unit_id),
          connection_life_effect.life_effects(
            entered:,
            unit_settings:,
            now:,
            effects: life_effects,
          ),
          [
            out.Write(movement_interval_frame()),
            out.Write(entered_world_frame()),
          ],
          group_at_entry(state: entered),
        ])
      #(entered, burst)
    }
    Entering(..) | Entered | Ended | Stopped -> #(state, [
      out.Log(level: LogDebug, text: dropped(state:, from:)),
    ])
  }
}

/// The writes the unit holds while it is `Entering`, oldest first: the frames the shell sends
/// after the burst (and the character's frames of the entry) once `begin` has been taken. A unit
/// in any other stage holds none.
pub fn held(state state: unit_state.State) -> List(Frame) {
  case state.stage {
    Entering(held:, ..) -> held
    Entered | Ended | Stopped -> []
  }
}

/// `begin` for a `Begin` that carries `quests`, the quest copy the login settled: the unit takes
/// it as its own value, at the revision it holds (the character's next quests copy is one above
/// it) and with no frame, before it writes its burst; the frames are the character's block. Only
/// a `Begin` that `begin` takes changes the copy.
pub fn begin_with(
  state state: unit_state.State,
  from from: CharacterAddress,
  block block: List(Frame),
  quests quests: copy.Quests,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let settled = case state.stage {
    Entering(..) if from == state.character ->
      unit_state.State(..state, copies: copies.Copies(..state.copies, quests:))
    Entering(..) | Entered | Ended | Stopped -> state
  }
  begin(state: settled, from:, block:, unit_settings:, now:)
}

fn dropped(
  state state: unit_state.State,
  from from: CharacterAddress,
) -> String {
  case state.stage, from == state.character {
    Entering(..), False ->
      "a Begin from a character the unit is not attached to is dropped"
    Entering(..), True | Entered, _ | Ended, _ | Stopped, _ ->
      "a Begin for a unit that is not entering is dropped"
  }
}

/// An input of the unit while it is `Entering` made `outs`: its writes are held and the rest
/// is carried out at once. In any other stage the outs are as they are.
pub fn holding(
  state state: unit_state.State,
  outs outs: List(Out),
) -> #(unit_state.State, List(Out)) {
  case state.stage {
    Entering(held:, life:) -> {
      let #(writes, rest) =
        list.partition(outs, fn(out) {
          case out {
            out.Write(..) -> True
            out.TellMap(..)
            | out.TellMove(..)
            | out.StartTimer(..)
            | out.CancelTimer(..)
            | out.Log(..)
            | out.ToCharacter(..)
            | out.End(..) -> False
          }
        })
      #(
        unit_state.State(
          ..state,
          stage: Entering(
            held: list.append(held, out.frames(outs: writes)),
            life:,
          ),
        ),
        rest,
      )
    }
    Entered | Ended | Stopped -> #(state, outs)
  }
}

/// The unit has sent its last message and its process stops: it takes nothing more.
pub fn stopped(state state: unit_state.State) -> unit_state.State {
  unit_state.State(..state, stage: Stopped)
}

/// The unit is left (`Leave`), the map took it out (`Left`), its map ended or its character
/// ended: it is `Ended`, and the writes it held are dropped, since the client was never given
/// the player. A unit already `Entered` is `Ended` as it is.
pub fn ended(state state: unit_state.State) -> unit_state.State {
  unit_state.State(..state, stage: Ended)
}

/// The map told the group a player enters in, which its join leaves at 0; nothing for a player
/// in no group.
fn group_at_entry(state state: unit_state.State) -> List(Out) {
  case state.unit.group_id {
    0 -> []
    group_id -> [
      unit_tell.to_the_map(told: map_message.GroupChanged(
        unit: state.address,
        group_id:,
      )),
    ]
  }
}

/// 0x636 for the body of a player that enters alive. A player that enters dead is given
/// control of its ghost by its life's effects.
fn control_at_entry(
  life life: player_life.Life,
  unit_id unit_id: Int,
) -> List(Out) {
  case player_life.state(life:) {
    player_life.Alive -> [
      out.Write(unit_frame.control_granted_frame(unit_id:)),
    ]
    player_life.Dead -> []
  }
}

/// The shield a player enters the world with: the stat 20 its client was told in
/// its 0x262 (`player_unit.with_gear`), or 0 when no shield is worn and the unit holds
/// none.
fn full_shield(unit unit: UnitCreatePlayer) -> Int {
  unit_fields.stat(tail: unit.tail, stat_id: unit_fields.shield_stat)
  |> result.unwrap(0)
}

/// The unit with the shield it enters with as stat 20, when a shield is worn: a unit
/// with none holds no stat 20, as `player_unit.with_gear` leaves it.
fn with_shield_stat(
  unit unit: UnitCreatePlayer,
  worn worn: gear.Gear,
  shield shield: Int,
) -> UnitCreatePlayer {
  case gear.shield_capacity(gear: worn) {
    Some(_) ->
      player_unit.with_integer_stat(
        unit,
        stat_id: unit_fields.shield_stat,
        value: shield,
      )
    None -> unit
  }
}

/// 0xAD with the saved world and position, and 0.0 in the last two floats, which neither entry
/// path reads (opcode.0xad.last_floats). The position is bounded to the box the client bounds a
/// unit's position to (`start_place.within_the_worlds_box`), because the client's world load
/// keeps 0xAD's as sent (opcode.0xad.position).
fn enter_world_frame(place place: Place) -> Frame {
  let body =
    bit_stream.must(
      EnterWorld(
        world_id: start_place.world_id(place),
        position_x: float32.to_bits(start_place.x(place)),
        position_y: float32.to_bits(start_place.y(place)),
        position_z: float32.to_bits(start_place.z(place)),
        unread_5: float32.to_bits(0.0),
        unread_6: float32.to_bits(0.0),
      ),
      enter_world.encode,
    )
  Frame(message_id: enter_world.message_id, body:)
}

/// 0x19B with the player's unit id and 0, which the client never reads
/// (opcode.0x19b.second_value).
fn unit_is_player_frame(unit_id unit_id: Int) -> Frame {
  let body =
    bit_stream.must(UnitIsPlayer(unit_id:, unread_2: 0), unit_is_player.encode)
  Frame(message_id: unit_is_player.message_id, body:)
}

/// 0xF1 with the world difficulty, prime level 0, flags 0 and the client's own movement send
/// interval (opcode.0xf1.fields).
fn movement_interval_frame() -> Frame {
  let body =
    bit_stream.must(
      MovementSendInterval(
        world_difficulty: prerequisite.world_difficulty,
        world_prime_level: prerequisite.world_prime_level,
        world_flags: 0,
        interval_milliseconds: movement_send_interval_ms,
      ),
      movement_send_interval.encode,
    )
  Frame(message_id: movement_send_interval.message_id, body:)
}

/// 0x61, whose body is empty.
fn entered_world_frame() -> Frame {
  let body = bit_stream.must(PlayerEnteredWorld, player_entered_world.encode)
  Frame(message_id: player_entered_world.message_id, body:)
}
