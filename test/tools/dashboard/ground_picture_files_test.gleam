//// The ground picture from whole files: a terrain folder made on disk and the fixture's
//// World table, and the real terrain folder of this machine. The real figures are worked
//// out apart from the code under test by reading each folder's `.heights` bytes
//// with a script (a pixel is drawn where the area has a file, the chunk is present and
//// not the client's default, and the cell's low corner is no hole; its height is the
//// vertex's low 15 bits times 4096 / 32767, less 2048; the 8-unit pixel centres fall
//// on the vertex lattice).

import data/world/terrain_support
import genesis_prime/data/table/world
import genesis_prime/root/content/terrain as content_terrain
import gleam/float
import gleam/list
import gleam/option.{None}
import support/client_tables
import support/fixture_tables
import tools/dashboard/ground_picture
import tools/dashboard/ground_zones.{Zone, ZoneWorld}
import tools/dashboard/png
import tools/dashboard/png_support
import tools/owned_test
import unitest

pub fn a_made_folder_and_the_fixture_world_table_give_a_picture_end_to_end_test() -> Nil {
  use <- owned_test.run(60_000)
  // The chunks of columns 0 to 7 (x below 256) are low, the others high.
  let file =
    terrain_support.span(from: 0, to: 255)
    |> list.map(fn(slot) {
      let raw = case slot % 16 < 8 {
        True -> 8192
        False -> 24_576
      }
      #(slot, terrain_support.uniform(raw:))
    })
    |> terrain_support.file
  use folder <- terrain_support.planted_folder(files: [
    #("Protopia/" <> terrain_support.file_name(row: 64, column: 64), file),
    #("state.json", <<"{}":utf8>>),
  ])
  // The listing holds the asset folder and not the extractor's `state.json`.
  let assert Ok(names) = ground_zones.folders(terrain_folder: folder)
    as "the made folder can be listed"
  assert names == ["Protopia"]
  let zones =
    ground_zones.of(
      worlds: world.all(fixture_tables.shared()),
      folders: names,
      language: None,
    )
  assert zones == Ok([Zone("Protopia", [ZoneWorld(790, "World 790")])])
  let assert Ok(ground) = content_terrain.folder_reader(folder)("Protopia", [])
    as "the made folder is read by the server's reader"
  let assert Ok(picture) = ground_picture.of(ground:)
    as "the made folder's ground has a picture"
  let assert Ok(file_bytes) =
    png.encode(
      width: picture.width,
      height: picture.height,
      pixels: picture.pixels,
    )
    as "the picture is written as a PNG"
  let assert Ok(decoded) = png_support.decode(png: file_bytes)
    as "the PNG is read again"
  assert decoded.width == 64
  assert decoded.height == 64
  assert decoded.pixels == picture.pixels
  // The low side is the floor alpha of 64 and the high side 255.
  assert png_support.pixel_at(pixels: decoded.pixels, width: 64, x: 0, y: 0).1
    == 64
  assert png_support.pixel_at(pixels: decoded.pixels, width: 64, x: 63, y: 63).1
    == 255
}

type RealFolder {
  RealFolder(
    folder: String,
    width: Int,
    height: Int,
    left: Int,
    top: Int,
    drawn: Int,
    lowest: Float,
    highest: Float,
  )
}

pub fn the_real_ground_of_each_asset_folder_gives_a_picture_of_the_expected_size_test() -> Nil {
  use <- owned_test.run(600_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(terrain_support.real_folder_present())
  // The sizes are the extractor's file names' box at 8 units a pixel: Western's
  // 27 by 17 areas, the drawn pixels and the heights are counted from the bytes.
  let rows = [
    RealFolder(
      "Western",
      1728,
      1088,
      -9216,
      -7168,
      1_120_783,
      -1122.0967436750389,
      897.2148808252205,
    ),
    RealFolder(
      "NewCentral",
      1088,
      1728,
      -2048,
      -8192,
      1_085_024,
      -1151.2226325266274,
      -366.1986754966888,
    ),
    RealFolder(
      "Eastern",
      1152,
      1152,
      -1536,
      -6656,
      905_175,
      -1190.0988189336833,
      273.9458601641895,
    ),
    RealFolder(
      "NewPlayerExperience",
      832,
      768,
      -4608,
      -4608,
      75_722,
      -1024.0937528611103,
      -223.1943113498337,
    ),
    RealFolder(
      "PvPArena2",
      256,
      256,
      -512,
      -512,
      187,
      -993.4678182317575,
      -969.3420819727164,
    ),
    RealFolder(
      "PvPArena",
      192,
      256,
      -1024,
      -1024,
      20_032,
      -1024.0937528611103,
      -884.7144993438521,
    ),
  ]
  list.each(rows, fn(row) {
    let assert Ok(ground) =
      content_terrain.folder_reader(terrain_support.real_folder())(
        row.folder,
        [],
      )
      as { "the real folder " <> row.folder <> " is read" }
    let assert Ok(picture) = ground_picture.of(ground:)
      as { row.folder <> " has a picture" }
    assert picture.width == row.width as row.folder
    assert picture.height == row.height as row.folder
    assert picture.left == row.left as row.folder
    assert picture.top == row.top as row.folder
    assert list.count(png_support.all_pixels(pixels: picture.pixels), fn(each) {
        each.1 > 0
      })
      == row.drawn
      as row.folder
    assert float.loosely_equals(picture.lowest, row.lowest, tolerating: 1.0e-6)
      as row.folder
    assert float.loosely_equals(
      picture.highest,
      row.highest,
      tolerating: 1.0e-6,
    )
      as row.folder
  })
}
