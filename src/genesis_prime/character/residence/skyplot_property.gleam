//// The housing property a settled character's residence stands on.
////
//// ```
//// load: HousingNeighborhoodInfo with no primary map ─▶ its secondary map (HousingMapInfo)
////       ─▶ that map's World ─▶ the one HousingPropertyInfo of that map and world
////       ─▶ Skyplot (property, map, world)
//// ```
////
//// - The client's tables hold one Skyplot property: HousingPropertyInfo 35, on HousingMapInfo 1
////   and World 1229 (`Map\HousingAlgorocSky`), the only property of that map. The two
////   neighbourhoods with no primary map (HousingNeighborhoodInfo 2 of faction 1 and 7 of
////   faction 2) have map 1 as their secondary, so every character settles on it.
//// - A table that no longer says so fails the load, as every game table row the server reads does.

import genesis_prime/data/table/housing_map_info
import genesis_prime/data/table/housing_neighborhood_info
import genesis_prime/data/table/housing_property_info
import genesis_prime/data/table/id.{HousingMapInfoId, WorldId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/world
import genesis_prime/data/world/start_place.{type Place}
import gleam/int
import gleam/list
import gleam/result

/// The property a residence stands on, as the load found it.
pub type Skyplot {
  Skyplot(property_id: Int, map_info_id: Int, world_id: Int, entry: Place)
}

/// The property as the tables' load builds it once: the Skyplot property of the tables, or why
/// they hold no one property of it.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: skyplot_key, build: fn(tables) {
    let maps =
      housing_neighborhood_info.all(tables)
      |> list.filter(fn(row) { row.housing_map_info_id_primary == 0 })
      |> list.map(fn(row) { row.housing_map_info_id_secondary })
      |> list.unique
    use map_info_id <- result.try(case maps {
      [map_info_id] -> Ok(map_info_id)
      [] -> Error("no HousingNeighborhoodInfo row has no primary map")
      [_, _, ..] ->
        Error(
          "the HousingNeighborhoodInfo rows with no primary map reach more than one map",
        )
    })
    let map_text = "HousingMapInfo " <> int.to_string(map_info_id)
    use map <- result.try(
      housing_map_info.get(tables:, id: HousingMapInfoId(map_info_id))
      |> result.replace_error("no row of " <> map_text),
    )
    use _ <- result.try(
      world.get(tables:, id: WorldId(map.world_id))
      |> result.replace_error(
        "no World row "
        <> int.to_string(map.world_id)
        <> ", the world of "
        <> map_text,
      ),
    )
    let properties =
      housing_property_info.all(tables)
      |> list.filter(fn(row) {
        row.housing_map_info_id == map_info_id && row.world_id == map.world_id
      })
    case properties {
      [property] -> {
        use entry <- result.try(
          start_place.place(
            world_id: map.world_id,
            world_zone_id: 0,
            x: 0.0,
            y: 0.0,
            z: 0.0,
            facing: start_place.unturned,
          )
          |> result.replace_error("the stub entry is in world 0"),
        )
        Ok(Skyplot(
          property_id: property.id,
          map_info_id:,
          world_id: map.world_id,
          entry:,
        ))
      }
      [] ->
        Error("no HousingPropertyInfo row on " <> map_text <> " and its world")
      [_, _, ..] ->
        Error(
          map_text
          <> " holds more than one HousingPropertyInfo row, so no one is the character's",
        )
    }
  })
}

const skyplot_key: table_store.DerivedKey(Skyplot) =
  table_store.DerivedKey("SkyplotProperty")

/// The property the load built.
pub fn skyplot(tables tables: table_store.Tables) -> Skyplot {
  table_store.derived(tables:, key: skyplot_key)
}
