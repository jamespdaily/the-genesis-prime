//// The housing property a settled character's residence stands on.
////
//// ```
//// load: HousingPropertyInfo 35 + HousingMapInfo + World + HousingNeighborhoodInfo 2 and 7
////       ─▶ Skyplot (property, map, world)
//// ```
////
//// - The client's tables hold one Skyplot property: HousingPropertyInfo 35, on World 1229
////   (a housing world, type 5) and HousingMapInfo 1, the only property of that map. Both
////   factions' neighbourhoods (HousingNeighborhoodInfo 2 and 7) have no primary map and map 1 as
////   their secondary, so every character settles on it.
//// - A table that no longer says so fails the load, as every game table row the server reads does.

import genesis_prime/data/table/loader/store as table_store

/// The property a residence stands on, as the load found it.
pub type Skyplot {
  Skyplot(property_id: Int, map_info_id: Int, world_id: Int)
}

/// The property as the tables' load builds it once.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: skyplot_key, build: fn(_tables) {
    Ok(Skyplot(property_id: 0, map_info_id: 0, world_id: 0))
  })
}

const skyplot_key: table_store.DerivedKey(Skyplot) =
  table_store.DerivedKey("SkyplotProperty")

/// The property the load built.
pub fn skyplot(tables tables: table_store.Tables) -> Skyplot {
  table_store.derived(tables:, key: skyplot_key)
}
