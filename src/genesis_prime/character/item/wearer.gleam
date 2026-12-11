//// The character the equip checks read, built in one place for every caller: the connection's
//// equip and turn-in decisions and the session's equip comparison.

import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/platform/store/store
import genesis_prime/shared/item/loadout.{type Loadout}

/// The wearer of the loaded character, with what it holds, at `place`.
pub fn of(
  loaded _loaded: store.Character,
  items _items: List(store.HeldItem),
  house_item _house_item: Bool,
  tradeskills _tradeskills: List(store.HeldTradeskill),
  achievements _achievements: List(store.HeldAchievement),
  loadout _loadout: Loadout,
  tables _tables: table_store.Tables,
  place _place: start_place.Place,
) -> Wearer {
  panic as "the shared wearer builder is not built yet"
}
