//// Where the two doors of a house stand, for the tests that walk through them. Each place is the
//// plug's HousingResidenceInfo row's WorldLocation2 of facing 2, moved to the house plot
//// (`0x1405b2b50`): the WorldSocket 1159 and World rows of the client's tables, worked out once.
////
//// - A column of the table is not a side: for plug 296 the Outside column is the door down
////   inside the house.

import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor_prop_report.{
  type HousingDecorPropReport, HousingDecorPropReport,
}
import genesis_prime/data/world/start_place.{type Place}
import gleam/float
import gleam/result
import support/decor_entry_support

/// A place of a door, and the quaternion its WorldLocation2 row faces.
pub type Door {
  Door(x: Float, y: Float, z: Float, turn: #(Float, Float, Float, Float))
}

/// The Outside and Inside columns of a listed design, and its door decor.
pub type House {
  House(plug: Int, door_decor: Int, outside: Door, inside: Door)
}

/// Plug 295, HousingResidenceInfo 19: the Outside column at the ground, the Inside column below.
pub fn house_295() -> House {
  House(
    plug: 295,
    door_decor: 551,
    outside: Door(1481.478515625, -708.9507523242187, 1444.24609375, #(
      0.0,
      -0.7071064710617065,
      0.0,
      0.7071070671081543,
    )),
    inside: Door(1472.771484375, -814.7530594531249, 1444.41015625, #(
      0.0,
      0.7071066498756409,
      0.0,
      0.70710688829422,
    )),
  )
}

/// Plug 296, HousingResidenceInfo 23, which shares 295's door decor and has the columns the
/// other way: the Outside column below, the Inside column at the ground.
pub fn house_296() -> House {
  House(
    plug: 296,
    door_decor: 551,
    outside: Door(1486.0625, -867.7041092578124, 1455.54296875, #(
      0.0,
      0.7049158811569214,
      0.0,
      0.7092909216880798,
    )),
    inside: Door(1490.4375, -711.2576370898437, 1446.306640625, #(
      0.0,
      -0.7093900442123413,
      0.0,
      0.7048161625862122,
    )),
  )
}

/// The id of the door at the Outside column: the residence id cut to 60 bits.
pub fn plain_id(residence_id residence_id: Int) -> Int {
  residence_id
}

/// The id of the door at the Inside column: the plain id with the top bit set.
pub fn top_bit_id(residence_id residence_id: Int) -> Int {
  0x8000000000000000 + residence_id
}

/// The number as a 32-bit float holds it, which is what the client sends.
pub fn single(value: Float) -> Float {
  let assert Ok(held) =
    float32.bits(float32.to_bits(value)) |> result.try(float32.value)
  held
}

/// The 0x04E6 of a door of the house at `door`, turned as the unit faces it (no turn), with the
/// door decor `info` in `state`.
pub fn report(
  realm realm: Int,
  residence_id residence_id: Int,
  decor_id decor_id: Int,
  info info: Int,
  state state: Int,
  door door: Door,
) -> HousingDecorPropReport {
  HousingDecorPropReport(
    ..decor_entry_support.prop_report(
      realm:,
      residence_id:,
      decor_id:,
      info:,
      state:,
    ),
    position_x: float32.to_bits(door.x),
    position_y: float32.to_bits(door.y),
    position_z: float32.to_bits(door.z),
  )
}

/// A removal as the client sends it: the place (0, 0, 0).
pub fn removal(
  realm realm: Int,
  residence_id residence_id: Int,
  decor_id decor_id: Int,
  info info: Int,
) -> HousingDecorPropReport {
  decor_entry_support.prop_report(
    realm:,
    residence_id:,
    decor_id:,
    info:,
    state: 2,
  )
}

/// The place the unit of a door stands at for a report of `door`: in the plot's world and area,
/// facing as the report turns it.
pub fn unit_place(plot plot: Place, door door: Door) -> Place {
  plot
  |> start_place.moved(x: single(door.x), y: single(door.y), z: single(door.z))
  |> start_place.turned(start_place.facing_of_quaternion(
    x: 0.0,
    y: 0.0,
    z: 0.0,
    w: 1.0,
  ))
}

/// Whether `place` is where `door` stands, in the plot's world and area, facing as its
/// WorldLocation2 row does.
pub fn at_door(place place: Place, plot plot: Place, door door: Door) -> Bool {
  let near = fn(left: Float, right: Float) {
    float.absolute_value(left -. right) <. 0.01
  }
  let #(x, y, z, w) = door.turn
  start_place.world_id(place) == start_place.world_id(plot)
  && start_place.world_zone_id(place) == start_place.world_zone_id(plot)
  && near(start_place.x(place), door.x)
  && near(start_place.y(place), door.y)
  && near(start_place.z(place), door.z)
  && start_place.facing(place)
  == start_place.facing_of_quaternion(x:, y:, z:, w:)
}
