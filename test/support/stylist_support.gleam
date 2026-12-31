//// The characters the stylist's tests change: an Aurin man, his labels and his bone values, and
//// one of any race.

import character/world_entry_support
import genesis_prime/data/table/id.{RaceId}
import genesis_prime/platform/store/store.{type Character, Character}
import gleam/list
import support/character_tables

/// The lowest value of every label of an Aurin man (race 4, sex 0, Exile).
pub const aurin = [
  #(1, 1),
  #(2, 1),
  #(3, 1),
  #(4, 1),
  #(7, 1),
  #(10, 1),
  #(25, 1),
]

/// The lowest value of every label the fixture's Mordesh rows use, man or woman (race 16,
/// Exile).
pub const mordesh = [
  #(1, 1),
  #(2, 1),
  #(3, 1),
  #(4, 1),
  #(7, 1),
  #(17, 1),
  #(25, 1),
]

/// New bone values: 46 of them, as many as an Aurin or a Mordesh has, each 0.75.
pub fn new_bones() -> List(Int) {
  list.repeat(0x3F400000, 46)
}

/// The bone values he is saved with: 46 of them, each 0.5.
pub fn saved_bones() -> List(Int) {
  list.repeat(0x3F000000, 46)
}

/// A character of a race, sex and faction who wears these pairs and bones.
pub fn player(
  race race: Int,
  sex sex: Int,
  faction faction: Int,
  pairs pairs: List(#(Int, Int)),
  bones bones: List(Int),
) -> Character {
  Character(
    ..world_entry_support.character(class: 1, faction:, level: 10),
    race_id: RaceId(race),
    gender: sex,
    look: character_tables.look(pairs),
    bones:,
  )
}

/// The Aurin man who wears these pairs, with the saved bones.
pub fn aurin_man(pairs: List(#(Int, Int))) -> Character {
  player(race: 4, sex: 0, faction: 167, pairs:, bones: saved_bones())
}
