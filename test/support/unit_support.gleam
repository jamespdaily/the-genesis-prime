//// What the tests that need a player's unit share: a loadout that holds nothing
//// (so a test of the unit's place, body or level reads no table) and the unit of
//// a character with the loadout the tables give its class and faction.

import genesis_prime/data/message/item_visual.{type ItemVisual}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type Character}
import genesis_prime/shared/item/item_property.{ItemProperties}
import genesis_prime/shared/item/loadout.{type Loadout, Loadout}
import genesis_prime/shared/unit/player_unit.{type PlayerUnit}
import genesis_prime/shared/unit/unit_frame
import gleam/dict
import gleam/option.{None}
import support/character_support

/// A loadout of no armor, no ability, no drawn piece and gear that gives
/// nothing, with a weapon in the weapon slot.
pub fn bare_loadout() -> Loadout {
  Loadout(
    weapon: Item2Id(1),
    weapon_slot: 16,
    armor: [],
    visuals: [],
    abilities: [],
    later: [],
    innate: None,
    properties: ItemProperties(
      base_health: 0.0,
      assault_rating: 0.0,
      support_rating: 0.0,
      armor: 0.0,
      shield: None,
      budget: dict.new(),
    ),
  )
}

/// The health of a unit made with `bare_loadout`: the client's level-1 creature
/// Base Health (`vector.opcode.0x262.health`), which the tests that read the
/// unit's bytes against the client's own need.
pub const bare_health = 136

/// The unit of the character with `bare_loadout`.
pub fn bare_unit(
  character character: Character,
  place place: Place,
  unit_id unit_id: Int,
  body body: List(ItemVisual),
) -> PlayerUnit {
  player_unit.new(character:, place:, unit_id:, body:, loadout: bare_loadout())
}

/// The unit of the character with the loadout of its class and faction, from the
/// tables.
pub fn novice_unit(
  tables tables: table_store.Tables,
  character character: Character,
  place place: Place,
  unit_id unit_id: Int,
  body body: List(ItemVisual),
) -> PlayerUnit {
  let assert Ok(loadout) =
    loadout.of(
      tables:,
      class_id: character.class_id,
      faction_id: character.faction_id,
    )
    as "the tables hold a Novice set for the class and faction"
  player_unit.new(character:, place:, unit_id:, body:, loadout:)
}

/// The 0x262 of the player `unit_id` at `place`, written as the map writes a unit
/// that comes into sight: the unit of `character_support.character(number: unit_id)`
/// with `bare_loadout` and no worn piece.
pub fn player_created_frame(unit_id unit_id: Int, place place: Place) -> Frame {
  character_created_frame(
    character: character_support.character(number: unit_id),
    unit_id:,
    place:,
  )
}

/// The 0x262 of the character as the player `unit_id` at `place`, as `player_created_frame`
/// writes it.
pub fn character_created_frame(
  character character: Character,
  unit_id unit_id: Int,
  place place: Place,
) -> Frame {
  unit_frame.unit_created_frame(unit: player_unit.create(
    unit: bare_unit(character:, place:, unit_id:, body: []),
    realm_id: 1,
  ))
}
