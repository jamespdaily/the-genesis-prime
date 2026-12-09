//// The property a settled character's residence stands on (`genesis_prime/character/residence/
//// skyplot_property`). Expected values come from the client's tables, through the fixture's
//// rows (`roots.tsv`):
//// - HousingPropertyInfo 35: worldId 1229, housingMapInfoId 1; it is the only property of
////   HousingMapInfo 1.
//// - HousingMapInfo 1: worldId 1229.
//// - World 1229: `Map\HousingAlgorocSky`, type 5.
//// - HousingPropertyInfo 35's worldLocation2Id is 17419: WorldLocation2 17419 is in World 1229 and
////   WorldZone 1136, at (1573.51, -707.93, 1322.66), and it is the place a recall to the
////   residence arrives at.
//// - HousingNeighborhoodInfo 2 (housingFactionEnum 1, the Exile faction) and 7
////   (housingFactionEnum 2, the Dominion faction): no primary map (0), map 1 as the secondary.
////   They are the only two rows of the whole table with no primary map, so both factions reach
////   map 1.
//// - CLAUDE.md: a table row the server reads and the client holds is required, so a load whose
////   tables lack the property, or the place it names, fails.

import character/world_entry_support
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/skyplot_property.{Skyplot}
import genesis_prime/data/table/housing_map_info
import genesis_prime/data/table/housing_neighborhood_info
import genesis_prime/data/table/housing_property_info
import genesis_prime/data/table/id.{
  HousingMapInfoId, HousingNeighborhoodInfoId, HousingPropertyInfoId, WorldId,
  WorldLocation2Id,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/world
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place
import gleam/list
import gleam/string
import support/fixture_tables
import support/planted_table.{Integer}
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
  assert property.world_location2_id == 17_419
    as "HousingPropertyInfo 35: worldLocation2Id 17419"
  let assert Ok(entry_row) =
    world_location2.get(tables:, id: WorldLocation2Id(17_419))
    as "the client's WorldLocation2 holds row 17419"
  assert entry_row.world_id == 1229 && entry_row.world_zone_id == 1136
    as "WorldLocation2 17419: World 1229, WorldZone 1136"
  assert entry_row.position0 == 1573.510009765625
    && entry_row.position1 == -707.93359375
    && entry_row.position2 == 1322.6600341796875
    as "WorldLocation2 17419: position (1573.51, -707.93, 1322.66)"
  let entry = skyplot_property.skyplot(tables:).entry
  assert start_place.world_id(entry) == 1229
    && start_place.world_zone_id(entry) == 1136
    && start_place.x(entry) == 1573.510009765625
    && start_place.y(entry) == -707.93359375
    && start_place.z(entry) == 1322.6600341796875
    as "the entry place is WorldLocation2 17419's world, zone and position"
  assert skyplot_property.skyplot(tables:)
    == Skyplot(
      property_id: 35,
      map_info_id: 1,
      world_id: 1229,
      entry: world_entry_support.skyplot_place(),
    )
    as "the load finds the property, its map, its world and its entry place (the row's facing too) from the rows above"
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

pub fn the_load_fails_when_the_skyplot_entry_row_is_missing_or_in_world_0_test() -> Nil {
  use <- owned_test.run(60_000)
  // HousingPropertyInfo 35 names WorldLocation2 17419 as its place: a recall to the residence
  // arrives there, so the load needs the row and a place in a world (`start_place.of_row`
  // refuses world 0).
  let assert Ok(without) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "WorldLocation2",
      id: 17_419,
    )
    as "the fixture holds WorldLocation2 17419"
  let assert Error(store.DerivationFailed(name: "SkyplotProperty", reason:)) =
    fixture_tables.load(rows: without)
    as "CLAUDE.md: a table row the server reads is required; property 35 then has no entry place"
  assert string.contains(reason, "17419")
    as "the load's message names the missing row"
  let assert Ok(in_no_world) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "WorldLocation2",
      id: 17_419,
      with: [#("worldId", Integer(0))],
    )
    as "the fixture holds WorldLocation2 17419"
  let assert Error(store.DerivationFailed(name: "SkyplotProperty", reason:)) =
    fixture_tables.load(rows: in_no_world)
    as "a place in world 0 is no place a character can be put in"
  assert string.contains(reason, "17419") && string.contains(reason, "world 0")
    as "the load's message names the row and its world"
  Nil
}
