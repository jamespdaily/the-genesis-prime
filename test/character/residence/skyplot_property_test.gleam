//// The property a settled character's residence stands on (`genesis_prime/character/residence/
//// skyplot_property`). Expected values come from the client's tables, through the fixture's
//// rows (`roots.tsv`):
//// - HousingPropertyInfo 35: worldId 1229, housingMapInfoId 1; it is the only property of
////   HousingMapInfo 1.
//// - HousingMapInfo 1: worldId 1229.
//// - World 1229: `Map\HousingAlgorocSky`, type 5.
//// - HousingNeighborhoodInfo 2 (housingFactionEnum 1, the Exile faction) and 7
////   (housingFactionEnum 2, the Dominion faction): no primary map (0), map 1 as the secondary.
////   They are the only two rows of the whole table with no primary map, so both factions reach
////   map 1.
//// - CLAUDE.md: a table row the server reads and the client holds is required, so a load whose
////   tables lack the property fails.

import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/skyplot_property.{Skyplot}
import genesis_prime/data/table/housing_map_info
import genesis_prime/data/table/housing_neighborhood_info
import genesis_prime/data/table/housing_property_info
import genesis_prime/data/table/id.{
  HousingMapInfoId, HousingNeighborhoodInfoId, HousingPropertyInfoId, WorldId,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/world
import gleam/list
import support/fixture_tables
import tools/owned_test

pub fn the_settled_property_is_35_in_map_1_on_housing_world_1229_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let assert Ok(property) =
    housing_property_info.get(tables:, id: HousingPropertyInfoId(35))
    as "the client's HousingPropertyInfo holds row 35"
  assert property.world_id == 1229 as "HousingPropertyInfo 35: worldId 1229"
  assert property.housing_map_info_id == 1
    as "HousingPropertyInfo 35: housingMapInfoId 1"
  assert list.filter(housing_property_info.all(tables), fn(row) {
      row.housing_map_info_id == 1
    })
    == [property]
    as "HousingPropertyInfo 35 is the only property of map 1"
  let assert Ok(map) = housing_map_info.get(tables:, id: HousingMapInfoId(1))
    as "the client's HousingMapInfo holds row 1"
  assert map.world_id == 1229 as "HousingMapInfo 1: worldId 1229"
  let assert Ok(housing_world) = world.get(tables:, id: WorldId(1229))
    as "the client's World holds row 1229"
  assert housing_world.asset_path == "Map\\HousingAlgorocSky"
    as "World 1229 is the Skyplot's map"
  assert housing_world.type_ == 5 as "World 1229: type 5"
  assert skyplot_property.skyplot(tables:)
    == Skyplot(property_id: 35, map_info_id: 1, world_id: 1229)
    as "the load finds the property, its map and its world from the rows above"
  assert residence_map.skyplot_world_id
    == skyplot_property.skyplot(tables:).world_id
    as "the residence map names the Skyplot's world by the id the tables hold"
}

pub fn both_factions_reach_map_1_with_no_primary_map_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let skyplot = skyplot_property.skyplot(tables:)
  list.each(
    [#(2, 1, "the Exile faction"), #(7, 2, "the Dominion faction")],
    fn(row) {
      let #(neighborhood_id, faction, who) = row
      let assert Ok(neighborhood) =
        housing_neighborhood_info.get(
          tables:,
          id: HousingNeighborhoodInfoId(neighborhood_id),
        )
        as "the client's HousingNeighborhoodInfo holds the row"
      assert neighborhood.housing_faction_enum == faction
        as { "HousingNeighborhoodInfo's faction of " <> who }
      assert neighborhood.housing_map_info_id_primary == 0
        as { "no primary map for " <> who }
      assert neighborhood.housing_map_info_id_secondary == 1
        as { "map 1 is the secondary map of " <> who }
      assert skyplot.map_info_id == neighborhood.housing_map_info_id_secondary
        as { "the settled property's map is the one " <> who <> " reaches" }
    },
  )
  assert list.filter(housing_neighborhood_info.all(tables), fn(row) {
      row.housing_map_info_id_primary == 0
    })
    |> list.map(fn(row) { row.id })
    == [2, 7]
    as "the neighbourhoods with no primary map are these two"
}

pub fn the_load_fails_when_housing_property_35_is_missing_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(without) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "HousingPropertyInfo",
      id: 35,
    )
    as "the fixture holds HousingPropertyInfo 35"
  let assert Error(store.DerivationFailed(name: "SkyplotProperty", ..)) =
    fixture_tables.load(rows: without)
    as "CLAUDE.md: a table row the server reads is required; map 1 then has no property"
  let assert Ok(two) =
    fixture_tables.add(
      rows: fixture_tables.rows(),
      table: "HousingPropertyInfo",
      copy_of: 35,
      id: 99_035,
      with: [],
    )
    as "a second property on map 1"
  let assert Error(store.DerivationFailed(name: "SkyplotProperty", ..)) =
    fixture_tables.load(rows: two)
    as "map 1 holds one property in the client's table; two would leave the character's property a guess"
  Nil
}
