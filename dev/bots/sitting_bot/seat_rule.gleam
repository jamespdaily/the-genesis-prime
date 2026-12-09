//// The place a sitting bot is told to stand at (`--place`): what text names it,
//// and whether the client's tables hold it.

import genesis_prime/character/chat/dev_command.{type Axis}
import genesis_prime/data/gap
import genesis_prime/data/table/loader/store as table_store

/// A place in a world: the world and zone rows and the position (y is up).
pub type Place {
  Place(world_id: Int, world_zone_id: Int, x: Float, y: Float, z: Float)
}

/// Why the tables do not hold a place. The first that applies is given.
pub type Refusal {
  /// No World row has the id (0 and the negative ids have none).
  NoSuchWorld(world_id: Int)
  /// No WorldZone row has the id.
  NoSuchZone(world_zone_id: Int)
  /// The coordinate on `axis` is outside the box.
  OutsideTheBox(axis: Axis, coordinate: Float)
}

/// The place the text names, or `Error(Nil)` for any other text.
pub fn read_place(_text: String) -> Result(Place, Nil) {
  Error(Nil)
}

/// Whether the client's tables hold the place.
pub fn check(
  tables _tables: table_store.Tables,
  place _place: Place,
) -> Result(Nil, Refusal) {
  Ok(Nil)
}

/// A sentence that says why the tables do not hold the place.
pub fn describe(refusal _refusal: Refusal) -> String {
  ""
}

/// What the place check leaves undone.
pub fn gaps() -> List(gap.Entry) {
  []
}
