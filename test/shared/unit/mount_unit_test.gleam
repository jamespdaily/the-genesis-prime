//// The bytes of a mount's create and of the seat messages. Expected values are the fields and
//// widths the client reads: the mount's create, `0x140096850` (`opcode.0x262.mount`: unit
//// type 7, Creature2 18 bits, UnitVehicle 14, owner 32, a 3-bit count of seats of 2 + 3 + 32
//// bits), 0x86f (`0x140097990`), 0x8c7 (`0x14007a040`) and 0x01AF, which has no field
//// (`0x14039e400`).

import bots/game_client
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/leave_ride_request.{LeaveRideRequest}
import genesis_prime/data/message/unit_create_mount.{UnitCreateMount}
import genesis_prime/data/message/unit_create_tail
import genesis_prime/data/message/vehicle_seat.{VehicleSeat}
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/ride
import genesis_prime/shared/unit/mount_unit
import genesis_prime/shared/unit/player_unit
import gleam/dict
import gleam/list
import support/client_tables
import support/place_support
import support/ride_support
import tools/owned_test
import unitest

const mount = 2_147_488_770

const owner = 7

/// The unsigned fields of these widths read off the front of the body, and the rest.
fn fields(
  body: BitArray,
  widths: List(Int),
) -> #(List(Int), bit_stream.Reader) {
  let #(reader, read) =
    list.map_fold(widths, bit_stream.new_reader(body), fn(reader, width) {
      let assert Ok(#(value, reader)) = bit_stream.read_unsigned(reader, width)
        as "the body holds the field"
      #(reader, value)
    })
  #(read, reader)
}

fn hoverboard_create() -> Frame {
  let assert Ok(frame) =
    mount_unit.create(
      tables: client_tables.shared(),
      ride: ride.Ride(
        key: ride.Key(cast_id: 100, effect_id: Spell4EffectsId(224_965)),
        mount: ride_support.board(),
        unit_id: mount,
      ),
      owner_unit_id: owner,
      level: 3,
      faction_id: 167,
      standing: player_unit.standing(
        place: place_support.live_character_place(),
      ),
      server_time: 5000,
    )
    as "the hoverboard's creature has health and a display"
  frame
}

pub fn a_mount_create_has_the_clients_layout_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let frame = hoverboard_create()
  assert frame.message_id == 0x0262
  // No seat: the count is 0 and the tail follows it.
  let #(head, reader) = fields(frame.body, [32, 6, 18, 14, 32, 3])
  assert head == [mount, 7, 58_424, 411, owner, 0]
  let assert Ok(#(tail, _)) = unit_create_tail.read(reader)
    as "the tail every unit has"
  assert tail.faction_id == 167 && tail.base_faction_id == 167
  assert tail.display_info_id != 0
  assert tail.server_time_estimate_start == 5000
  // One seat: the pilot's, type 0 at position 0, with its passenger.
  let assert Ok(body) =
    unit_create_mount.encode(UnitCreateMount(
      unit_id: mount,
      creature_id: 58_424,
      vehicle_id: 411,
      owner_unit_id: owner,
      seats: [
        VehicleSeat(seat_type: 2, seat_position: 5, passenger_unit_id: 9),
      ],
      tail:,
    ))
  let #(head, _) = fields(body, [32, 6, 18, 14, 32, 3, 2, 3, 32])
  assert head == [mount, 7, 58_424, 411, owner, 1, 2, 5, 9]
}

pub fn the_seat_messages_have_the_clients_layout_test() -> Nil {
  use <- owned_test.run(5000)
  let taken = mount_unit.seat_taken(mount_unit_id: mount, rider_unit_id: owner)
  assert taken.message_id == 0x086F
  assert fields(taken.body, [32, 2, 3, 32]).0 == [mount, 0, 0, owner]
    as "the rider takes the pilot's seat"
  let left = mount_unit.seat_left(mount_unit_id: mount, rider_unit_id: owner)
  assert left.message_id == 0x08C7
  assert fields(left.body, [32, 32]).0 == [mount, owner]
  assert leave_ride_request.message_id == 0x01AF
  assert leave_ride_request.decode(<<>>) == Ok(LeaveRideRequest)
}

/// The bots crash on a 0x262 their reader does not know, and the tutorial puts each on a board.
pub fn the_scripted_client_holds_a_created_mount_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let create = hoverboard_create()
  assert case game_client.created_unit(body: create.body) {
    Ok(game_client.MountCreated(unit:)) -> unit.unit_id == mount
    _ -> False
  }
    as "the client's reader of 0x262 names it a mount with its unit id"
  let others = game_client.observe(others: dict.new(), frame: create)
  assert dict.keys(others) == [mount] as "observe holds the mount"
  assert game_client.life_created_in(frame: create) == Ok(#(mount, False))
    as "a mount with health is not created dead"
}
