//// The ground picture from whole files: a terrain folder made on disk and the fixture's
//// World table, and fixed squares of the real terrain folder of this machine, so a publish
//// that adds squares moves no figure. The real figures are worked
//// out apart from the code under test by reading those squares' `.heights` bytes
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
import simplifile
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

/// Squares of a real asset folder, each a file name's area row and column in hex, and the
/// picture of them alone.
type RealSquares {
  RealSquares(
    folder: String,
    squares: List(String),
    width: Int,
    height: Int,
    left: Int,
    top: Int,
    drawn: Int,
    lowest: Float,
    highest: Float,
  )
}

pub fn fixed_squares_of_each_real_asset_folder_give_a_picture_of_the_expected_size_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(terrain_support.real_folder_present())
  // Each row has its folder's lowest and highest square and one drawn in part; the box is
  // the squares' at 8 units a pixel, 64 pixels a square.
  let rows = [
    RealSquares(
      "Western",
      ["3236", "393f", "3b32", "3c36"],
      896,
      704,
      -7168,
      -7168,
      16_342,
      -1122.0967436750389,
      897.2148808252205,
    ),
    RealSquares(
      "NewCentral",
      ["3042", "354b", "3d45", "3e45"],
      640,
      960,
      1024,
      -8192,
      16_374,
      -1151.2226325266274,
      -366.1986754966888,
    ),
    RealSquares(
      "Eastern",
      ["3346", "3349", "384d", "3b43"],
      704,
      576,
      1536,
      -6656,
      16_382,
      -1190.0988189336833,
      273.9458601641895,
    ),
    RealSquares(
      "NewPlayerExperience",
      ["3737", "3738", "4040", "4041"],
      704,
      640,
      -4608,
      -4608,
      5792,
      -1024.0937528611103,
      -223.1943113498337,
    ),
    RealSquares(
      "PvPArena2",
      ["3f3f", "4040", "4140", "4141"],
      192,
      192,
      -512,
      -512,
      132,
      -993.4678182317575,
      -969.3420819727164,
    ),
    RealSquares(
      "PvPArena",
      ["3e3e", "403e", "4040"],
      192,
      192,
      -1024,
      -1024,
      4800,
      -1024.0937528611103,
      -884.7144993438521,
    ),
  ]
  list.each(rows, fn(row) {
    let files =
      list.map(row.squares, fn(square) {
        let path = row.folder <> "/" <> square <> ".heights"
        let assert Ok(bytes) =
          simplifile.read_bits(terrain_support.real_folder() <> "/" <> path)
          as { "the real folder holds " <> path }
        #(path, bytes)
      })
    use folder <- terrain_support.planted_folder(files:)
    let assert Ok(ground) =
      content_terrain.folder_reader(folder)(row.folder, [])
      as { "the squares of " <> row.folder <> " are read" }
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
