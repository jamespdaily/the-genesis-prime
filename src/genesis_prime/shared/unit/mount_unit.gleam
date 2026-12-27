//// The messages of a mount: its create and the seat messages of its rider.

import genesis_prime/data/message/unit_create_mount
import genesis_prime/data/message/vehicle_seat_left
import genesis_prime/data/message/vehicle_seat_taken
import genesis_prime/data/table/loader/store.{type Tables}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/spell/ride.{type Ride}

/// Why a mount could not be made: its creature has no row, no health or no display.
pub type MountError {
  NoMount
}

/// The create of a ride's mount (0x0262, unit type 7) at `place`, of the rider's level and
/// faction, with no seat taken.
pub fn create(
  tables _tables: Tables,
  ride _ride: Ride,
  owner_unit_id _owner_unit_id: Int,
  level _level: Int,
  faction_id _faction_id: Int,
  place _place: Place,
  server_time _server_time: Int,
) -> Result(Frame, MountError) {
  Ok(Frame(message_id: unit_create_mount.message_id, body: <<>>))
}

/// The rider takes the pilot's seat of the mount (0x086F).
pub fn seat_taken(
  mount_unit_id _mount_unit_id: Int,
  rider_unit_id _rider_unit_id: Int,
) -> Frame {
  Frame(message_id: vehicle_seat_taken.message_id, body: <<>>)
}

/// The rider leaves the mount (0x08C7).
pub fn seat_left(
  mount_unit_id _mount_unit_id: Int,
  rider_unit_id _rider_unit_id: Int,
) -> Frame {
  Frame(message_id: vehicle_seat_left.message_id, body: <<>>)
}
