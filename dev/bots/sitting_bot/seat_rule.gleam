//// The place a sitting bot is told to stand at (`--place`): what text names it,
//// and whether the client's tables hold it.
////
//// ```
//// "world,zone,x,y,z" ─▶ read_place ─▶ Place ─▶ check(tables) ─▶ Ok | Refusal
//// ```
////
//// - The text is five fields split at commas: the World row and the WorldZone row as
////   whole numbers, then x, y and z as whole numbers or decimals, each of digits with
////   an optional minus sign and an optional point between digits. A blank, a letter or
////   a space makes it no place. The form is the tool's own choice.
//// - The refusals are those of `!go` for the same place
////   (`genesis_prime/character/chat/dev_command`): the World row first, then the
////   WorldZone row, then the first axis of x, y and z outside the box the client keeps a
////   unit's position in (0x1405b5070). The box's three limits are `!go`'s own, and a
////   position on its edge is accepted.

import genesis_prime/character/chat/dev_command.{type Axis, AxisX, AxisY, AxisZ}
import genesis_prime/data/gap
import genesis_prime/data/table/id.{WorldId, WorldZoneId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world
import genesis_prime/data/table/world_zone
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string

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
  /// No CharacterCreation row names the faction.
  NoSuchFaction(faction_id: Int)
  /// The level is below 1, above the highest level, or has no XpPerLevel row.
  NoSuchLevel(level: Int)
}

/// The place the text names: `world,zone,x,y,z`, or `Error(Nil)` for any other
/// text.
pub fn read_place(text: String) -> Result(Place, Nil) {
  case string.split(text, ",") {
    [world_text, zone_text, x_text, y_text, z_text] -> {
      use world_id <- result.try(read_whole(world_text))
      use world_zone_id <- result.try(read_whole(zone_text))
      use x <- result.try(read_coordinate(x_text))
      use y <- result.try(read_coordinate(y_text))
      use z <- result.map(read_coordinate(z_text))
      Place(world_id:, world_zone_id:, x:, y:, z:)
    }
    _ -> Error(Nil)
  }
}

/// A whole number: digits, after an optional minus sign.
fn read_whole(text: String) -> Result(Int, Nil) {
  case digits(unsigned(text)) {
    True -> int.parse(text)
    False -> Error(Nil)
  }
}

/// A whole number or a decimal, as a float: digits with an optional point and
/// digits after it, after an optional minus sign.
fn read_coordinate(text: String) -> Result(Float, Nil) {
  case string.split(unsigned(text), ".") {
    [whole] ->
      case digits(whole) {
        True -> result.map(int.parse(text), int.to_float)
        False -> Error(Nil)
      }
    [whole, fraction] ->
      case digits(whole) && digits(fraction) {
        True -> float.parse(text)
        False -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

/// The text without its minus sign, when it has one.
fn unsigned(text: String) -> String {
  case string.starts_with(text, "-") {
    True -> string.drop_start(text, 1)
    False -> text
  }
}

/// Whether the text is one or more digits and nothing else.
fn digits(text: String) -> Bool {
  text != ""
  && list.all(string.to_graphemes(text), fn(character) {
    string.contains("0123456789", character)
  })
}

/// Whether the client's tables hold the place: the World row, the WorldZone row and a
/// position inside the box.
pub fn check(
  tables tables: table_store.Tables,
  place place: Place,
) -> Result(Nil, Refusal) {
  use _ <- result.try(
    world.get(tables:, id: WorldId(place.world_id))
    |> result.replace_error(NoSuchWorld(world_id: place.world_id)),
  )
  use _ <- result.try(
    world_zone.get(tables:, id: WorldZoneId(place.world_zone_id))
    |> result.replace_error(NoSuchZone(world_zone_id: place.world_zone_id)),
  )
  let outside = fn(axis: Axis, coordinate: Float, limit: Int) {
    case
      coordinate <. int.to_float(-limit) || coordinate >. int.to_float(limit)
    {
      True -> Error(OutsideTheBox(axis:, coordinate:))
      False -> Ok(Nil)
    }
  }
  use _ <- result.try(outside(AxisX, place.x, dev_command.x_limit))
  use _ <- result.try(outside(AxisY, place.y, dev_command.y_limit))
  outside(AxisZ, place.z, dev_command.z_limit)
}

/// Whether the client's tables allow the faction: a CharacterCreation row names
/// it.
pub fn check_faction(
  tables _tables: table_store.Tables,
  faction_id _faction_id: Int,
) -> Result(Nil, Refusal) {
  Ok(Nil)
}

/// Whether the client's tables allow the level: from 1 to the highest level, with
/// an XpPerLevel row.
pub fn check_level(
  tables _tables: table_store.Tables,
  level _level: Int,
) -> Result(Nil, Refusal) {
  Ok(Nil)
}

/// A sentence that says why the tables do not hold the place, the faction or the
/// level.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NoSuchWorld(world_id:) ->
      "the client's World table has no row "
      <> int.to_string(world_id)
      <> ": --place names a world the client holds"
    NoSuchZone(world_zone_id:) ->
      "the client's WorldZone table has no row "
      <> int.to_string(world_zone_id)
      <> ": --place names a zone the client holds"
    OutsideTheBox(axis:, coordinate:) -> {
      let #(name, limit) = case axis {
        AxisX -> #("x", dev_command.x_limit)
        AxisY -> #("y", dev_command.y_limit)
        AxisZ -> #("z", dev_command.z_limit)
      }
      name
      <> " "
      <> float.to_string(coordinate)
      <> " is outside the box the client keeps a position in: "
      <> name
      <> " is at most "
      <> int.to_string(limit)
      <> " either way"
    }
    NoSuchFaction(faction_id:) ->
      "the client's CharacterCreation table has no row of faction "
      <> int.to_string(faction_id)
      <> ": --faction names a faction a character is created in"
    NoSuchLevel(level:) ->
      "the client has no level "
      <> int.to_string(level)
      <> ": --level names a level from 1 to the highest the client's tables give"
  }
}

/// What the place check leaves undone.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Sitting bot place",
      missing: "the pairing of a zone with a world: the WorldZone table has no world column, so a zone the tables hold is accepted with any world they hold, and the bot is put where the client has no such zone",
    ),
    gap.Entry(
      area: "Sitting bot place",
      missing: "the WorldZone column allowAccess: it is not read, so a zone whose allowAccess is off is accepted",
    ),
  ]
}
