//// The server's equip string for one profile: one digit for each item id from 1 to the last
//// Item2 id, for the character the session pins.
////
//// ```
//// gleam run -m tools/equip_string -- <faction> <class> <level>
//// ```

import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store

/// The profile of a pinned character: its faction, class and level.
pub type Profile {
  Profile(faction_id: Int, class_id: Int, level: Int)
}

/// Why a profile has no string.
pub type ProfileError {
  /// The Class table has no row for the class.
  UnknownClass(class_id: Int)
  /// No CharacterCreation row gives the class and faction a loadout.
  NoLoadout(class_id: Int, faction_id: Int)
}

/// The character the profile pins.
pub fn character_of(_profile: Profile) -> store.Character {
  panic as "the profile's character is not built yet"
}

/// The wearer of the profile's character.
pub fn wearer_of(
  tables _tables: table_store.Tables,
  profile _profile: Profile,
) -> Result(Wearer, ProfileError) {
  panic as "the profile's wearer is not built yet"
}

/// The last id of the Item2 table.
pub fn last_id(_tables: table_store.Tables) -> Int {
  panic as "the last id is not built yet"
}

/// The string of the profile.
pub fn string_of(
  tables _tables: table_store.Tables,
  profile _profile: Profile,
) -> Result(String, ProfileError) {
  panic as "the string is not built yet"
}

pub fn main() -> Nil {
  panic as "the tool is not built yet"
}
