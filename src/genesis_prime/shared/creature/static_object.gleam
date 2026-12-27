//// A static object: a world database spawn of unit type 4 (Door), 8
//// (Collectible), 10 (Simple), 11 (Platform), 12 (Mailbox), 13 (Turret), 14
//// (InstancePortal), 19 (BindPoint) or 32 (SimpleCollidable), which the client draws from a
//// Creature2 row and a display and places where its 0x262 says: it has no process and no
//// fight, and a player's click may cast at it (an activate cast, or for a type 19 unit a
//// bind cast, genesis_prime/unit/cast/cast `bind`). The map owns these units
//// (genesis_prime/map/map): it decides who sees each and tells the
//// player's connection, which writes the 0x262 this module builds and the 0x355.
////
//// ```
//// spawn.select (at start) ─▶ StaticObject, in its world's WorldSpawns
//// map: a player comes into sight ─▶ create(object, unit id, server time) ─▶ ObjectsSeen
//// ```
////
//// - **Type data**, by the unit type's reader (`opcode.0x262.type_data`): types 8,
////   10, 11, 13 and 32 the Creature2 id and the spawn's quest checklist index, as
////   a creature's (`0x140095fb0`, opcode.0x262.simple); types 4, 12 and 19 the
////   Creature2 id alone (`0x140080d30`); type 14 the id and a time left of 0
////   (`0x140095ed0`, `opcode.0x262.portal_time`).
//// - **Health and level:** types 4, 8, 10, 11, 12, 14 and 19 send stat 0 and stat 10
////   only as the spawn records them, since the client never creates them dead
////   (`0x140457bc5`); types 13 and 32 send both always, as a creature's
////   (genesis_prime/shared/creature/spawn): the recorded stats, else the creature's
////   `minLevel` and its Base Health at the level. A type 13 or 32 object with
////   health 0 is created dead, so the load leaves one out (`0x140457bc5`,
////   opcode.0x262.simple).
//// - **Place:** a kind 2 and a kind 14 command at the spawn's position and facing
////   (`player_unit.standing`, opcode.0x262.creature).
//// - **A dungeon's door** that its event opens and shuts is created with stat 12, its stand
////   state (`opcode.0x262.stat_12`), which opens or shuts the prop it claims
////   (`0x14046cdc0.door`, genesis_prime/data/world/dungeon_event).
//// - **Factions** as the spawn records them, 0 included: drawing an object reads
////   no faction (opcode.0x262.simple).
//// - **The world object link:** the spawn's `active_prop_id` and world socket in
////   the second tagged value, 0 and 0 for none, when the unit builds its own actor
////   and world unit (`0x14043e900`, opcode.0x262.simple).
//// - Every other field as every spawned unit's (`unit_fields.spawned_tail`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/unit_create_bind_point.{
  type UnitCreateBindPoint, UnitCreateBindPoint,
}
import genesis_prime/data/message/unit_create_creature.{
  type UnitCreateCreature, UnitCreateCreature,
}
import genesis_prime/data/message/unit_create_door.{
  type UnitCreateDoor, UnitCreateDoor,
}
import genesis_prime/data/message/unit_create_mailbox.{
  type UnitCreateMailbox, UnitCreateMailbox,
}
import genesis_prime/data/message/unit_create_plug.{
  type UnitCreatePlug, UnitCreatePlug,
}
import genesis_prime/data/message/unit_create_portal.{
  type UnitCreatePortal, UnitCreatePortal,
}
import genesis_prime/data/message/unit_create_static.{
  type UnitCreateStatic, UnitCreateStatic,
}
import genesis_prime/data/message/unit_create_tail.{type UnitCreateTail}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/table/id.{
  type Creature2Id, type PrerequisiteId, Creature2Id,
}
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import gleam/list
import gleam/option.{type Option}
import gleam/result

/// The unit type of a static object, as message 0x262 numbers it
/// (`0x140649e20`, `world_data.entity_type`): only these ten are static
/// objects, so no other type can be one.
pub type UnitType {
  /// Type 0: a decor's active prop of a creature, drawn and used as an object, with no
  /// process. No spawn row makes one: `unit_type_of` gives none for 0.
  Creature
  /// Type 4: a door, drawn from its Creature2 row alone.
  Door
  /// Type 8: something a player collects.
  Collectible
  /// Type 10: drawn, and walked through (`0x14038d520` is not set for it).
  Simple
  /// Type 11: drawn and stood on.
  Platform
  /// Type 12: a mailbox, drawn from its Creature2 row alone.
  Mailbox
  /// Type 13: a turret, created dead with health 0.
  Turret
  /// Type 14: an instance portal, drawn with a time left.
  InstancePortal
  /// Type 19: a bind point, a Transmat Terminal, drawn from its Creature2 row alone.
  BindPoint
  /// Type 32: drawn and solid, and created dead with health 0.
  SimpleCollidable
}

/// Whether a door the server opens and shuts is closed or open: stat 12 of its 0x262, the
/// unit's stand state, and the state a 0x93c changes it to. The client shows the door's
/// prop as solid only in state 3 (`0x14046cdc0.door`), so 3 is closed and 4 is open.
pub type DoorStand {
  DoorClosed
  DoorOpen
}

/// The stand state of a closed or an open door.
pub fn stand_state(stand: DoorStand) -> Int {
  case stand {
    DoorClosed -> 3
    DoorOpen -> 4
  }
}

/// A plug of a plot the player is shown: the plot's WorldSocket id and the plug's World id.
pub type Plug {
  Plug(world_socket_id: Int, world_id: Int)
}

/// Message 0x262 for the plug as unit `unit_id`, stamped with `server_time_estimate_start`:
/// no stat, no id and the place 0, 0, 0, as the unit only loads the plug's world
/// (`opcode.0x262.plug`).
pub fn plug_create(
  plug plug: Plug,
  unit_id unit_id: Int,
  server_time_estimate_start server_time_estimate_start: Int,
) -> UnitCreatePlug {
  UnitCreatePlug(
    unit_id:,
    world_socket_id: plug.world_socket_id,
    world_id: plug.world_id,
    field_6: plug_field_6,
    tail: unit_fields.spawned_tail(
      create_flags: 0,
      interrupt_armor: option.None,
      health: option.None,
      level: option.None,
      base_health: option.None,
      standing: #(
        UnitPositionCommand(x: 0, y: 0, z: 0, blends: 0),
        MovementRotation(yaw: 0, pitch: 0, roll: 0, blends: 0),
      ),
      faction_id: 0,
      base_faction_id: 0,
      world_object_id: 0,
      world_socket_id: 0,
      display_info_id: 0,
      outfit_info_id: 0,
      server_time_estimate_start:,
    ),
  )
}

/// The frame of a plug's 0x262 (`plug_create`).
pub fn plug_frame(building building: UnitCreatePlug) -> Frame {
  Frame(
    message_id: unit_create_plug.message_id,
    body: bit_stream.must(building, unit_create_plug.encode),
  )
}

/// The 6-bit value of a plug's 0x262, whose use is not traced: bezgelor's value, a marked
/// guess (`opcode.0x262.plug`).
const plug_field_6 = 63

/// One static object's spawn and the values its 0x262 carries, so the 0x262
/// needs no table at run time.
pub type StaticObject {
  StaticObject(
    /// The spawn table's id, the object's number for the run.
    id: SpawnId,
    /// The 0x262's unit type, the row's entity type.
    unit_type: UnitType,
    /// The object's Creature2 row.
    creature_id: Creature2Id,
    /// Where the object stands and faces, in the row's world and area.
    place: Place,
    /// Stat 10, `None` for none sent: the row's recorded level, or for type 32 the
    /// creature's `minLevel`.
    level: Option(Int),
    /// Stat 0, `None` for none sent: the row's recorded health, or for type 32 the
    /// creature's Base Health at its level.
    health: Option(Health),
    /// The faction the 0x262 sends, 0 for none.
    faction_id: Int,
    /// The base faction the 0x262 sends, 0 for none.
    base_faction_id: Int,
    /// The Creature2DisplayInfo the 0x262 sends.
    display_info_id: Int,
    /// The Creature2OutfitInfo the 0x262 sends, 0 for none.
    outfit_info_id: Int,
    /// The row's quest checklist index, 0 to 255.
    checklist_index: Int,
    /// The row's `active_prop_id`: the 64-bit id of the world's object the unit
    /// claims, 0 for none.
    world_object_id: Int,
    /// The row's WorldSocket id, sent with `world_object_id`.
    world_socket_id: Int,
    /// The creature's `prerequisiteIdVisibility`, `None` for 0: the player sees the
    /// object only while this prerequisite does not fail for them
    /// (genesis_prime/shared/quest/visibility).
    visibility: Option(PrerequisiteId),
  )
}

/// The health an object's 0x262 sends: stat 0 at `value`, and Base Health
/// (property 7) at `max`, its maximum.
pub type Health {
  Health(value: Int, max: Int)
}

/// The static object type of a row's entity type, the 0x262's unit type, or
/// `Error(Nil)` for a type that is not one. Types 8, 10, 11, 13 and 32 are the
/// generated `static_unit_type`'s; types 4 (Door), 12 (Mailbox), 14
/// (InstancePortal) and 19 (BindPoint) are numbered by `opcode.0x262.type_data`, the reader
/// table of message 0x262 (`0x140096fa0`), and are the constants the schema's
/// `unit_create_door`, `unit_create_mailbox`, `unit_create_portal` and
/// `unit_create_bind_point` write.
pub fn unit_type_of(entity_type entity_type: Int) -> Result(UnitType, Nil) {
  case static_unit_type.from_value(entity_type) {
    static_unit_type.Collectible -> Ok(Collectible)
    static_unit_type.Simple -> Ok(Simple)
    static_unit_type.Platform -> Ok(Platform)
    static_unit_type.Turret -> Ok(Turret)
    static_unit_type.SimpleCollidable -> Ok(SimpleCollidable)
    static_unit_type.Other(4) -> Ok(Door)
    static_unit_type.Other(12) -> Ok(Mailbox)
    static_unit_type.Other(14) -> Ok(InstancePortal)
    static_unit_type.Other(19) -> Ok(BindPoint)
    static_unit_type.Other(_) -> Error(Nil)
  }
}

/// The 0x262's number of the type: 0, 4, 8, 10, 11, 12, 13, 14, 19 or 32. The numbers 4,
/// 12, 14 and 19 are those of `unit_type_of`, from `opcode.0x262.type_data`.
pub fn type_number(unit_type unit_type: UnitType) -> Int {
  case unit_type {
    Creature -> 0
    Door -> 4
    Collectible -> static_unit_type.to_value(static_unit_type.Collectible)
    Simple -> static_unit_type.to_value(static_unit_type.Simple)
    Platform -> static_unit_type.to_value(static_unit_type.Platform)
    Mailbox -> 12
    Turret -> static_unit_type.to_value(static_unit_type.Turret)
    InstancePortal -> 14
    BindPoint -> 19
    SimpleCollidable ->
      static_unit_type.to_value(static_unit_type.SimpleCollidable)
  }
}

/// Message 0x262 for an object, in the form of its unit type's reader: types 4,
/// 12, 14 and 19 each have a message of their own, and the types that read a quest
/// checklist index share one.
pub type Created {
  /// Type 0 (`0x140095fb0`).
  CreatedCreature(UnitCreateCreature)
  /// Types 8, 10, 11, 13 and 32 (`0x140095fb0`).
  CreatedWithChecklist(UnitCreateStatic)
  /// Type 4 (`0x140080d30`).
  CreatedDoor(UnitCreateDoor)
  /// Type 12 (`0x140080d30`).
  CreatedMailbox(UnitCreateMailbox)
  /// Type 14 (`0x140095ed0`).
  CreatedPortal(UnitCreatePortal)
  /// Type 19 (`0x140080d30`).
  CreatedBindPoint(UnitCreateBindPoint)
}

/// The id of the unit a 0x262 creates.
pub fn unit_id(created created: Created) -> Int {
  case created {
    CreatedCreature(message) -> message.unit_id
    CreatedWithChecklist(message) -> message.unit_id
    CreatedDoor(message) -> message.unit_id
    CreatedMailbox(message) -> message.unit_id
    CreatedPortal(message) -> message.unit_id
    CreatedBindPoint(message) -> message.unit_id
  }
}

/// The Creature2 row a 0x262 draws its unit from.
pub fn creature_id(created created: Created) -> Creature2Id {
  case created {
    CreatedCreature(message) -> Creature2Id(message.creature_id)
    CreatedWithChecklist(message) -> Creature2Id(message.creature_id)
    CreatedDoor(message) -> Creature2Id(message.creature_id)
    CreatedMailbox(message) -> Creature2Id(message.creature_id)
    CreatedPortal(message) -> Creature2Id(message.creature_id)
    CreatedBindPoint(message) -> Creature2Id(message.creature_id)
  }
}

/// The checklist index a 0x262 gives its unit: the one the types that read it send, 0
/// for the others (the client's reader leaves it 0).
pub fn checklist_index(created created: Created) -> Int {
  case created {
    CreatedCreature(message) -> message.checklist_index
    CreatedWithChecklist(message) -> message.checklist_index
    CreatedDoor(_)
    | CreatedMailbox(_)
    | CreatedPortal(_)
    | CreatedBindPoint(_) -> 0
  }
}

/// The Faction2 id a 0x262 gives its unit.
pub fn faction_id(created created: Created) -> Int {
  tail_of(created:).faction_id
}

/// The tail every unit type's 0x262 ends with.
fn tail_of(created created: Created) -> UnitCreateTail {
  case created {
    CreatedCreature(message) -> message.tail
    CreatedWithChecklist(message) -> message.tail
    CreatedDoor(message) -> message.tail
    CreatedMailbox(message) -> message.tail
    CreatedPortal(message) -> message.tail
    CreatedBindPoint(message) -> message.tail
  }
}

/// The Creature2DisplayInfo a 0x262 sends.
pub fn display_info_id(created created: Created) -> Int {
  tail_of(created:).display_info_id
}

/// Where a 0x262's kind 2 movement command puts the unit: x, y and z, or
/// `Error(Nil)` for a 0x262 with none (`create` writes one, `player_unit.standing`).
pub fn standing_at(
  created created: Created,
) -> Result(#(Float, Float, Float), Nil) {
  use command <- result.try(
    list.find_map(tail_of(created:).movement_commands, fn(command) {
      case command {
        start_movement.Position(position) -> Ok(position)
        start_movement.Rotation(_)
        | start_movement.Time(_)
        | start_movement.Platform(_)
        | start_movement.TimedPath(_)
        | start_movement.Path(_)
        | start_movement.SplineWalk(_)
        | start_movement.Velocity(_)
        | start_movement.VelocityDefault(_)
        | start_movement.MoveAsked(_)
        | start_movement.MoveDefault(_)
        | start_movement.FaceUnit(_)
        | start_movement.FacePoint(_)
        | start_movement.Spin(_)
        | start_movement.RotationDefault(_)
        | start_movement.StateFlags(_)
        | start_movement.StateDefault(_)
        | start_movement.Mode(_) -> Error(Nil)
      }
    }),
  )
  use x <- result.try(float_of(bits: command.x))
  use y <- result.try(float_of(bits: command.y))
  use z <- result.try(float_of(bits: command.z))
  Ok(#(x, y, z))
}

fn float_of(bits bits: Int) -> Result(Float, Nil) {
  float32.bits(bits) |> result.try(float32.value)
}

/// A door's tail in its `stand`, unchanged for a door the server does not open and shut.
fn standing_door(
  tail tail: UnitCreateTail,
  stand stand: Option(DoorStand),
) -> UnitCreateTail {
  case stand {
    option.Some(stand) ->
      unit_fields.with_stat(
        tail:,
        stat: unit_fields.stand_state_stat(stand_state: stand_state(stand)),
      )
    option.None -> tail
  }
}

/// Message 0x262 for the object as unit `unit_id`, stamped with
/// `server_time_estimate_start`, the map's server time (`server_clock.server_time`). A
/// door the server opens and shuts is created in its `stand`; any other object has
/// `None` and sends no stat 12, so a door of these stands in state 0, which the client shows
/// as any state but 3 (`0x14046cdc0.door`).
pub fn create(
  object object: StaticObject,
  unit_id unit_id: Int,
  stand stand: Option(DoorStand),
  server_time_estimate_start server_time_estimate_start: Int,
) -> Created {
  let Creature2Id(creature_id) = object.creature_id
  let tail =
    unit_fields.spawned_tail(
      create_flags: 0,
      interrupt_armor: option.None,
      health: option.map(object.health, fn(health) { health.value }),
      level: object.level,
      base_health: option.map(object.health, fn(health) { health.max }),
      standing: player_unit.standing(place: object.place),
      faction_id: object.faction_id,
      base_faction_id: object.base_faction_id,
      world_object_id: object.world_object_id,
      world_socket_id: object.world_socket_id,
      display_info_id: object.display_info_id,
      outfit_info_id: object.outfit_info_id,
      server_time_estimate_start:,
    )
  let with_checklist = fn(wire_type) {
    CreatedWithChecklist(UnitCreateStatic(
      unit_id:,
      unit_type: wire_type,
      creature_id:,
      checklist_index: object.checklist_index,
      tail:,
    ))
  }
  case object.unit_type {
    Creature ->
      CreatedCreature(UnitCreateCreature(
        unit_id:,
        creature_id:,
        checklist_index: object.checklist_index,
        tail:,
      ))
    Door ->
      CreatedDoor(UnitCreateDoor(
        unit_id:,
        creature_id:,
        tail: standing_door(tail:, stand:),
      ))
    Mailbox -> CreatedMailbox(UnitCreateMailbox(unit_id:, creature_id:, tail:))
    BindPoint ->
      CreatedBindPoint(UnitCreateBindPoint(unit_id:, creature_id:, tail:))
    InstancePortal ->
      CreatedPortal(UnitCreatePortal(
        unit_id:,
        creature_id:,
        time_left: 0,
        tail:,
      ))
    Collectible -> with_checklist(static_unit_type.Collectible)
    Simple -> with_checklist(static_unit_type.Simple)
    Platform -> with_checklist(static_unit_type.Platform)
    Turret -> with_checklist(static_unit_type.Turret)
    SimpleCollidable -> with_checklist(static_unit_type.SimpleCollidable)
  }
}
