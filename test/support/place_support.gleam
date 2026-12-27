//// A place for a test to put a character at, in a world of the test's naming.

import genesis_prime/data/world/start_place.{type Place}
import gleam/float

/// The hit radius of a player: the Race row's hitRadius, 1.2 for the eight player races
/// as the table's 32-bit float reads (genesis_prime/shared/combat/hit_radius).
pub const player_hit_radius = 1.2000000476837158

/// Where the live character of the client's 0x262 vector stands, in World 3460
/// (vector.opcode.0x262.roxo_alive): the place a test puts a unit at.
pub fn live_character_place() -> Place {
  at(world_id: 3460, world_zone_id: 6009, x: 4605.65, y: -7.571, z: 494.996)
}

/// The place a player left for its plot: in World 51, another world than the plot's and than
/// the start of the tests' medic.
pub fn left_for_a_plot() -> Place {
  at(world_id: 51, world_zone_id: 1, x: 128.0, y: -16.5, z: 2048.0)
}

/// Inside the Ruins of Kel Voreth (World 1336), near its start (`WorldLocation2 40297`).
pub fn in_kel_voreth() -> Place {
  at(world_id: 1336, world_zone_id: 1662, x: 116.5, y: -873.8, z: 64.9)
}

/// Aboard Infestation's ship (World 1232), at this place on the ground.
pub fn in_infestation(x x: Float, z z: Float) -> Place {
  at(world_id: 1232, world_zone_id: 1157, x:, y: -500.0, z:)
}

/// A place in Fragment Zero (World 3180, WorldZone 4618).
pub fn in_fragment_zero(x x: Float, z z: Float) -> Place {
  at(world_id: 3180, world_zone_id: 4618, x:, y: -760.0, z:)
}

/// The place in the World row `world_id`, with the zone and the position,
/// facing as a character that has never turned does, for a test whose world is
/// not 0 (`start_place.place` refuses world 0).
pub fn at(
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
  x x: Float,
  y y: Float,
  z z: Float,
) -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id:,
      world_zone_id:,
      x:,
      y:,
      z:,
      facing: start_place.unturned,
    )
    as "the test's world is not 0"
  place
}

/// `metres` east of the live character's place.
pub fn east_of_live(metres: Float) -> Place {
  let live = live_character_place()
  at(
    world_id: 3460,
    world_zone_id: 6009,
    x: start_place.x(live) +. metres,
    y: start_place.y(live),
    z: start_place.z(live),
  )
}

/// The place is in the world and zone, at the point, or the test fails with `reason`.
pub fn assert_place(
  place place: Place,
  world world: Int,
  zone zone: Int,
  x x: Float,
  y y: Float,
  z z: Float,
  reason reason: String,
) -> Nil {
  assert start_place.world_id(place) == world as reason
  assert start_place.world_zone_id(place) == zone as reason
  assert start_place.x(place) == x as reason
  assert start_place.y(place) == y as reason
  assert start_place.z(place) == z as reason
}

/// The landing is a place in the world and zone, at the point, or the test fails with
/// `reason`.
pub fn assert_landed(
  landing landing: Result(Place, refusal),
  world world: Int,
  zone zone: Int,
  x x: Float,
  y y: Float,
  z z: Float,
  reason reason: String,
) -> Nil {
  let assert Ok(place) = landing as reason
  assert_place(place:, world:, zone:, x:, y:, z:, reason:)
}

/// Whether two coordinates are within a millionth of each other.
pub fn near(left left: Float, right right: Float) -> Bool {
  float.absolute_value(left -. right) <. 0.000_001
}
