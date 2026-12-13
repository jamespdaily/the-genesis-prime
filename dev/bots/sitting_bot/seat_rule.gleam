//// What a sitting bot is told to stand at (`--place`), to be (`--faction`) and to
//// be at (`--level`): what text names it, and whether the client's tables allow it.
////
//// ```
//// "world,zone,x,y,z" ─▶ read_place ─▶ Place ─▶ check(tables)         ─┐
//// faction id         ─▶ read_whole ─▶ Int   ─▶ check_faction(tables) ─┼▶ Ok | Refusal
//// level              ─▶ read_whole ─▶ Int   ─▶ check_level(tables)   ─┘
//// ```
////
//// - The text is five fields split at commas: the World row and the WorldZone row as
////   whole numbers, then x, y and z as whole numbers or decimals, each of digits with
////   an optional minus sign and an optional point between digits. A blank, a letter or
////   a space makes it no place. The form is the tool's own choice.
//// - The refusals are those of `!go` for the same place: `check` calls
////   `dev_command.check_place`, which `!go` calls too. It gives the World row first,
////   then the WorldZone row, then the first axis of x, y and z outside the box the
////   client keeps a unit's position in (0x1405b5070), with `!go`'s own limits; a
////   position on the edge is accepted.
//// - A faction is allowed when a CharacterCreation row names it as its `factionId`,
////   which is how the client's character creation lists the factions a character is
////   made in (Faction2 166 and 167; their parent 165 has no row). A level is allowed
////   from 1 to the highest level (`shared/player/level.highest_level`) when
////   XpPerLevel holds its row, which `character/experience.entering` needs at world
////   entry. The two arguments' form, whole numbers, is the tool's own choice.

import genesis_prime/character/chat/dev_command.{type Axis}
import genesis_prime/character/experience
import genesis_prime/data/ascii
import genesis_prime/data/gap
import genesis_prime/data/table/character_creation
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/combatant
import genesis_prime/shared/player/level
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None}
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
  /// No Creature2 row has the id.
  NoSuchCreature(creature_id: Int)
  /// The client refuses a player's target at the creature (its uiFlags have bit 0x4000).
  NotATarget(creature_id: Int)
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
pub fn read_whole(text: String) -> Result(Int, Nil) {
  case digits(unsigned(text)) {
    True -> int.parse(text)
    False -> Error(Nil)
  }
}

/// A whole number or a decimal, as a float: digits with an optional point and
/// digits after it, after an optional minus sign. A number too large for a float is
/// no place: Erlang's float parse refuses it.
fn read_coordinate(text: String) -> Result(Float, Nil) {
  case string.split(unsigned(text), ".") {
    [whole] ->
      case digits(whole) {
        True -> float.parse(text <> ".0")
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
  text != "" && list.all(string.to_graphemes(text), ascii.is_digit)
}

/// Whether the client's tables hold the place: the World row, the WorldZone row and a
/// position inside the box, as `dev_command.check_place` gives it for `!go`.
pub fn check(
  tables tables: table_store.Tables,
  place place: Place,
) -> Result(Nil, Refusal) {
  dev_command.check_place(
    tables:,
    world_id: place.world_id,
    world_zone_id: place.world_zone_id,
    x: place.x,
    y: place.y,
    z: place.z,
  )
  |> result.map_error(fn(refusal) {
    case refusal {
      dev_command.NoWorldRow(world_id:) -> NoSuchWorld(world_id:)
      dev_command.NoWorldZoneRow(world_zone_id:) -> NoSuchZone(world_zone_id:)
      dev_command.BeyondTheBox(axis:, coordinate:) ->
        OutsideTheBox(axis:, coordinate:)
    }
  })
}

/// Whether the client's tables allow the faction: a CharacterCreation row names
/// it.
pub fn check_faction(
  tables tables: table_store.Tables,
  faction_id faction_id: Int,
) -> Result(Nil, Refusal) {
  let named =
    list.any(character_creation.all(tables), fn(row) {
      row.faction_id == faction_id
    })
  case named {
    True -> Ok(Nil)
    False -> Error(NoSuchFaction(faction_id:))
  }
}

/// Whether the client's tables allow the level: from 1 to the highest level, with
/// an XpPerLevel row.
pub fn check_level(
  tables tables: table_store.Tables,
  level wanted: Int,
) -> Result(Nil, Refusal) {
  case level.highest_level(tables) {
    Ok(highest) ->
      case
        wanted >= 1
        && wanted <= highest
        && result.is_ok(experience.entering(tables:, level: wanted, saved: None))
      {
        True -> Ok(Nil)
        False -> Error(NoSuchLevel(level: wanted))
      }
    // The tables do not load without the row that gives the highest level, so a
    // loaded table never gets here; the level is refused all the same.
    Error(Nil) -> Error(NoSuchLevel(level: wanted))
  }
}

/// Whether the client's tables allow the creature as the one `--hunt` targets: a Creature2 row
/// holds the id, and the client does not refuse a player's target at it
/// (`combatant.refused_as_target`).
pub fn check_creature(
  tables tables: table_store.Tables,
  creature_id creature_id: Int,
) -> Result(Nil, Refusal) {
  use creature <- result.try(
    creature2.get(tables, id.Creature2Id(creature_id))
    |> result.replace_error(NoSuchCreature(creature_id:)),
  )
  case combatant.refused_as_target(creature:) {
    True -> Error(NotATarget(creature_id:))
    False -> Ok(Nil)
  }
}

/// A sentence that says why the tables do not hold the place, the faction, the
/// level or the creature.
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
      let #(name, limit) = dev_command.axis_limit(axis:)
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
    NoSuchCreature(creature_id:) ->
      "the client's Creature2 table has no row "
      <> int.to_string(creature_id)
      <> ": --hunt names a creature the client holds"
    NotATarget(creature_id:) ->
      "the client refuses a player's target at creature "
      <> int.to_string(creature_id)
      <> " (its uiFlags have bit 0x4000): --hunt names a creature the client lets a player target"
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
