//// The zones the dashboard can draw: one for each asset folder in the terrain
//// folder, with the worlds of the client's World table that stand on it listed
//// beneath. A world's folder is the part of `World.assetPath` after the last
//// backslash (`content_terrain.asset`), a row with no asset name has no ground
//// to load (`content_terrain` refuses it), and a world is named by its
//// `localizedTextIdName` text (`language_file.text`) or, when the file has none,
//// by its id. The rows are the fixture's World table (`test/fixture/client_tables/World.tsv`):
//// Western is the asset of worlds 22, 870 and 1387, Eastern of 51, 426 and 990,
//// and Protopia of 790 alone.

import genesis_prime/data/language_file
import genesis_prime/data/table/world.{type World}
import gleam/list
import gleam/option.{None, Some}
import support/fixture_tables
import support/language_file_support
import tools/dashboard/ground_zones.{Zone, ZoneWorld}
import tools/owned_test

fn fixture_worlds() -> List(World) {
  world.all(fixture_tables.shared())
}

fn fixture_world(id id: Int) -> World {
  let assert Ok(row) =
    list.find(fixture_worlds(), fn(each: World) { each.id == id })
    as "the fixture's World table holds the row"
  row
}

pub fn a_world_whose_asset_folder_exists_is_listed_under_that_folder_test() -> Nil {
  use <- owned_test.run(10_000)
  // World 790's asset path is `Map\\Protopia`.
  assert ground_zones.of(
      worlds: fixture_worlds(),
      folders: ["Protopia"],
      language: None,
    )
    == Ok([Zone("Protopia", [ZoneWorld(790, "World 790")])])
  // A folder no world stands on is a zone with no worlds under it, and a world
  // whose folder is not listed is under no zone.
  assert ground_zones.of(
      worlds: fixture_worlds(),
      folders: ["Protopia", "Unclaimed"],
      language: None,
    )
    == Ok([
      Zone("Protopia", [ZoneWorld(790, "World 790")]),
      Zone("Unclaimed", []),
    ])
}

pub fn worlds_on_one_asset_folder_share_one_zone_and_all_are_listed_under_it_test() -> Nil {
  use <- owned_test.run(10_000)
  // The zones come in the order of the folders given, the worlds under each in
  // the order of the World table (by id).
  assert ground_zones.of(
      worlds: fixture_worlds(),
      folders: ["Western", "Eastern"],
      language: None,
    )
    == Ok([
      Zone("Western", [
        ZoneWorld(22, "World 22"),
        ZoneWorld(870, "World 870"),
        ZoneWorld(1387, "World 1387"),
        ZoneWorld(1496, "World 1496"),
      ]),
      Zone("Eastern", [
        ZoneWorld(51, "World 51"),
        ZoneWorld(426, "World 426"),
        ZoneWorld(647, "World 647"),
        ZoneWorld(990, "World 990"),
      ]),
    ])
}

type Odd {
  Odd(reason: String, asset_path: String)
}

pub fn a_world_with_no_asset_name_or_no_folder_is_in_no_zone_test() -> Nil {
  use <- owned_test.run(10_000)
  let protopia = fixture_world(id: 790)
  let rows = [
    Odd("an empty asset name", ""),
    Odd("a name with no folder in the listing", "Map\\Nowhere"),
  ]
  list.each(rows, fn(row) {
    let odd = world.World(..protopia, id: 9001, asset_path: row.asset_path)
    // World 790 is the control: it stands on the listed folder, the odd world does not.
    assert ground_zones.of(
        worlds: [protopia, odd],
        folders: ["Protopia"],
        language: None,
      )
      == Ok([Zone("Protopia", [ZoneWorld(790, "World 790")])])
      as row.reason
  })
}

pub fn a_world_is_named_by_its_text_or_by_its_id_when_the_language_file_has_none_test() -> Nil {
  use <- owned_test.run(10_000)
  // World 1232 names text 766942, which the language file holds; World 1263 names
  // text 766937, which it does not; World 790 names no text (0).
  let worlds = [
    fixture_world(id: 790),
    fixture_world(id: 1232),
    fixture_world(id: 1263),
  ]
  let folders = ["Protopia", "ShiphandInfestation", "Skullcano"]
  let assert Ok(language) =
    language_file.read(
      bytes: language_file_support.bytes(texts: [
        #(766_942, "Shiphand: Infestation"),
      ]),
    )
    as "the planted language file is a language file"
  assert ground_zones.of(worlds:, folders:, language: Some(language))
    == Ok([
      Zone("Protopia", [ZoneWorld(790, "World 790")]),
      Zone("ShiphandInfestation", [ZoneWorld(1232, "Shiphand: Infestation")]),
      Zone("Skullcano", [ZoneWorld(1263, "World 1263")]),
    ])
  // With no language file every world is named by its id.
  assert ground_zones.of(worlds:, folders:, language: None)
    == Ok([
      Zone("Protopia", [ZoneWorld(790, "World 790")]),
      Zone("ShiphandInfestation", [ZoneWorld(1232, "World 1232")]),
      Zone("Skullcano", [ZoneWorld(1263, "World 1263")]),
    ])
}

pub fn a_damaged_language_file_entry_is_refused_not_hidden_behind_the_id_test() -> Nil {
  use <- owned_test.run(10_000)
  // World 1232 names text 766942, whose entry here is a lone high surrogate,
  // which `language_file.text` refuses as not UTF-16 when asked for it.
  let assert Ok(language) =
    language_file.read(
      bytes: language_file_support.bytes_of_units(texts: [#(766_942, [0xD800])]),
    )
    as "the planted language file is a language file"
  assert ground_zones.of(
      worlds: [fixture_world(id: 1232)],
      folders: ["ShiphandInfestation"],
      language: Some(language),
    )
    == Error(language_file.NotUtf16(text_id: 766_942))
}
