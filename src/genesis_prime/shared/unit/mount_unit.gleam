//// The messages of a mount: its create and the seat messages of its rider.
////
//// - **A mount is a unit of type 7** (`opcode.0x262.mount`) of its creature, with the health,
////   the level and Base Health a unit of its own needs, since a mount with no health is
////   created dead. It takes its rider's level and faction, a guess, as a bot does.
//// - **The create has no seat taken**: 0x86f seats the rider after it, so the client puts the
////   rider on a mount it holds.

import genesis_prime/data/message/movement_rotation.{type MovementRotation}
import genesis_prime/data/message/unit_create_mount.{UnitCreateMount}
import genesis_prime/data/message/unit_position_command.{
  type UnitPositionCommand,
}
import genesis_prime/data/message/vehicle_seat.{VehicleSeat}
import genesis_prime/data/message/vehicle_seat_left.{VehicleSeatLeft}
import genesis_prime/data/message/vehicle_seat_taken.{VehicleSeatTaken}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/ride.{type Ride}
import genesis_prime/shared/unit/pet_unit
import genesis_prime/shared/unit/unit_fields
import gleam/option.{None, Some}
import gleam/result

/// The type of the rider's seat, the pilot's (`opcode.0x86f`).
const pilot_seat = 0

/// The create of a ride's mount (0x0262, unit type 7) standing as the rider stands, of the
/// rider's level and faction, with no seat taken; `server_time` is the map's, which the client
/// takes a sample of from each create (`0x1404586e0`).
pub fn create(
  tables tables: table_store.Tables,
  ride ride: Ride,
  owner_unit_id owner_unit_id: Int,
  level level: Int,
  faction_id faction_id: Int,
  standing standing: #(UnitPositionCommand, MovementRotation),
  server_time server_time: Int,
) -> Result(Frame, pet_unit.BodyError) {
  use #(health, display_info_id) <- result.map(pet_unit.body_at(
    tables:,
    creature_id: ride.mount.creature_id,
    level:,
  ))
  frame.of(
    message_id: unit_create_mount.message_id,
    message: UnitCreateMount(
      unit_id: ride.unit_id,
      creature_id: ride.mount.creature_id.value,
      vehicle_id: ride.mount.vehicle_id,
      owner_unit_id:,
      seats: [],
      tail: unit_fields.spawned_tail(
        create_flags: 0,
        health: Some(health),
        level: Some(level),
        interrupt_armor: None,
        base_health: Some(health),
        standing:,
        faction_id:,
        base_faction_id: faction_id,
        world_object_id: 0,
        world_socket_id: 0,
        display_info_id:,
        outfit_info_id: 0,
        server_time_estimate_start: server_time,
      ),
    ),
    encode: unit_create_mount.encode,
  )
}

/// The rider takes the pilot's seat of the mount (0x086F).
pub fn seat_taken(
  mount_unit_id mount_unit_id: Int,
  rider_unit_id rider_unit_id: Int,
) -> Frame {
  frame.of(
    message_id: vehicle_seat_taken.message_id,
    message: VehicleSeatTaken(
      vehicle_unit_id: mount_unit_id,
      seat: VehicleSeat(
        seat_type: pilot_seat,
        seat_position: 0,
        passenger_unit_id: rider_unit_id,
      ),
    ),
    encode: vehicle_seat_taken.encode,
  )
}

/// The rider leaves the mount (0x08C7).
pub fn seat_left(
  mount_unit_id mount_unit_id: Int,
  rider_unit_id rider_unit_id: Int,
) -> Frame {
  frame.of(
    message_id: vehicle_seat_left.message_id,
    message: VehicleSeatLeft(
      vehicle_unit_id: mount_unit_id,
      passenger_unit_id: rider_unit_id,
    ),
    encode: vehicle_seat_left.encode,
  )
}
