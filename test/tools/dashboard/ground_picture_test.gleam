//// The picture of an asset's ground the dashboard's tools draw: one pixel for
//// each 8 world units, shaded by the height the server's ground reader answers
//// at the pixel's centre (`terrain.height_at`, from the client's code at
//// 0x14037d790), and clear where it answers no ground (0x1402df8a0 for a chunk
//// the file lacks, 0x140c41340 for the default layer, 0x140386280 for a hole).
//// The pixel size, the floor alpha of 64, the one grey of 200 and the alpha 255 of flat
//// ground are this project's own constants, marked so. An area is 512 world units
//// and its row and column are 64 + floor(z / 512) and 64 + floor(x / 512)
//// (`area_file.cell`), so an area is 64 pixels across and the picture's top left
//// is the first column's and first row's corner. Expected values are worked out
//// by hand from the raw values planted (a height is linear in its raw value, so
//// the shade of a raw value between the lowest and the highest is
//// 64 + 191 * (raw - lowest raw) / (highest raw - lowest raw), rounded).

import data/world/terrain_support
import genesis_prime/data/world/terrain
import gleam/bit_array
import gleam/float
import gleam/list
import tools/dashboard/ground_picture
import tools/dashboard/png_support
import tools/owned_test

/// The one grey of every pixel: this project's own constant.
const grey = 200

const floor_alpha = 64

const low_raw = 8192

const high_raw = 24_576

fn picture_of(ground ground: terrain.Ground) -> ground_picture.Picture {
  let assert Ok(picture) = ground_picture.of(ground:)
    as "a ground with an area has a picture"
  picture
}

fn pixel(
  picture picture: ground_picture.Picture,
  x x: Int,
  y y: Int,
) -> #(Int, Int) {
  png_support.pixel_at(pixels: picture.pixels, width: picture.width, x:, y:)
}

fn is_height_of(found found: Float, raw raw: Int) -> Bool {
  float.loosely_equals(found, terrain_support.height(raw:), tolerating: 1.0e-6)
}

/// A file of 16 by 16 chunks, each of one raw value: that of the function at the
/// chunk's column and row (each 0 to 15).
fn chunked_file(raw raw: fn(Int, Int) -> Int) -> BitArray {
  terrain_support.span(from: 0, to: 255)
  |> list.map(fn(slot) {
    #(slot, terrain_support.uniform(raw: raw(slot % 16, slot / 16)))
  })
  |> terrain_support.file
}

type Box {
  Box(reason: String, areas: List(#(Int, Int)), width: Int, height: Int)
}

pub fn a_picture_covers_the_box_of_the_areas_the_ground_holds_at_eight_units_a_pixel_test() -> Nil {
  use <- owned_test.run(60_000)
  let flat = terrain_support.flat_file()
  // Each area is a (row, column); the box is the rows and columns from the lowest
  // to the highest, 64 pixels (512 units / 8) for each.
  let rows = [
    Box("one area", [#(64, 64)], 64, 64),
    Box("two side by side along x", [#(64, 64), #(64, 65)], 128, 64),
    Box("two one under the other along z", [#(64, 64), #(65, 64)], 64, 128),
    Box("one away from the origin", [#(10, 100)], 64, 64),
    // Columns 63 to 65 (3 areas) and rows 63 to 66 (4 areas): 192 wide, 256 tall.
    Box("two far apart", [#(63, 63), #(66, 65)], 192, 256),
  ]
  assert ground_picture.units_per_pixel == 8
  list.each(rows, fn(row) {
    let picture =
      picture_of(
        ground: terrain_support.ground_of(
          list.map(row.areas, fn(area) { #(area.0, area.1, flat) }),
        ),
      )
    assert picture.units_per_pixel == 8 as row.reason
    assert picture.width == row.width as row.reason
    assert picture.height == row.height as row.reason
    assert bit_array.byte_size(picture.pixels) == 2 * row.width * row.height
      as row.reason
  })
}

pub fn a_pixel_is_shaded_from_the_ground_height_at_its_centre_test() -> Nil {
  use <- owned_test.run(60_000)
  // Four areas along x, each of one raw value: the lowest and the highest give the
  // floor alpha and 255, the two between them 64 + 191 * 0.25 = 111.75 and
  // 64 + 191 * 0.75 = 207.25, whatever the pixel of the area.
  let raws = [low_raw, 12_288, 20_480, high_raw]
  let alphas = [floor_alpha, 112, 207, 255]
  let uniform =
    picture_of(
      ground: terrain_support.ground_of(
        list.index_map(raws, fn(raw, column) {
          #(64, 64 + column, terrain_support.uniform_file(raw:))
        }),
      ),
    )
  assert uniform.width == 256
  assert is_height_of(uniform.lowest, raw: low_raw)
  assert is_height_of(uniform.highest, raw: high_raw)
  list.each(list.zip(terrain_support.span(from: 0, to: 3), alphas), fn(held) {
    let #(column, alpha) = held
    list.each([#(0, 0), #(63, 0), #(0, 63), #(63, 63), #(31, 40)], fn(inside) {
      assert pixel(picture: uniform, x: column * 64 + inside.0, y: inside.1)
        == #(grey, alpha)
    })
  })
  // A pixel's shade is the height at its centre, 4 units in from its corner, and not at
  // its corner: x of 0 to 256 holds a height of 100 where x mod 8 is below 4 and 0
  // elsewhere, and from 256 on a height of 50. Every pixel of the first 32 columns
  // centres on x mod 8 = 4, a height of 0, the lowest; from the 33rd the height is 50,
  // the highest. (Read at the corner, the first 32 would be 100, the highest.)
  let comb =
    picture_of(
      ground: terrain_support.ground_along_x(areas: 1, height: fn(x) {
        case x <. 256.0 {
          False -> 50.0
          True ->
            case x -. 8.0 *. float.floor(x /. 8.0) <. 4.0 {
              True -> 100.0
              False -> 0.0
            }
        }
      }),
    )
  assert pixel(picture: comb, x: 0, y: 0) == #(grey, floor_alpha)
  assert pixel(picture: comb, x: 31, y: 63) == #(grey, floor_alpha)
  assert pixel(picture: comb, x: 32, y: 0) == #(grey, 255)
  assert pixel(picture: comb, x: 63, y: 63) == #(grey, 255)
  assert float.loosely_equals(comb.lowest, 0.0, tolerating: 0.07)
  assert float.loosely_equals(comb.highest, 50.0, tolerating: 0.07)
}

pub fn a_higher_place_is_drawn_stronger_than_a_lower_one_test() -> Nil {
  use <- owned_test.run(60_000)
  // The chunks in rows 0 to 7 of the area (z below 256) are high, those in rows 8 to
  // 15 low: the top 32 pixel rows are the high side, the bottom 32 the low side.
  let picture =
    picture_of(
      ground: terrain_support.ground_at_origin(
        file: chunked_file(raw: fn(_column, row) {
          case row < 8 {
            True -> high_raw
            False -> low_raw
          }
        }),
      ),
    )
  assert picture.width == 64
  assert picture.height == 64
  let #(_, high_side) = pixel(picture:, x: 10, y: 5)
  let #(_, low_side) = pixel(picture:, x: 10, y: 50)
  assert high_side > low_side
  // The highest drawn height is 255 and the lowest the floor alpha.
  assert high_side == 255
  assert low_side == floor_alpha
  assert pixel(picture:, x: 63, y: 31) == #(grey, 255)
  assert pixel(picture:, x: 0, y: 32) == #(grey, floor_alpha)
  assert is_height_of(picture.lowest, raw: low_raw)
  assert is_height_of(picture.highest, raw: high_raw)
}

type Position {
  Position(reason: String, areas: List(#(Int, Int)), left: Int, top: Int)
}

pub fn the_picture_says_where_its_top_left_pixel_is_in_world_units_test() -> Nil {
  use <- owned_test.run(60_000)
  let flat = terrain_support.flat_file()
  // left = (first column - 64) * 512 and top = (first row - 64) * 512, taken
  // from the lowest column and the lowest row of the areas, each a (row, column).
  let rows = [
    Position("the area holding the origin", [#(64, 64)], 0, 0),
    Position(
      "an area up and to the left of the origin",
      [#(60, 62)],
      -1024,
      -2048,
    ),
    Position(
      "areas whose lowest row and lowest column are not one area's",
      [
        #(70, 66),
        #(61, 72),
      ],
      1024,
      -1536,
    ),
  ]
  list.each(rows, fn(row) {
    let picture =
      picture_of(
        ground: terrain_support.ground_of(
          list.map(row.areas, fn(area) { #(area.0, area.1, flat) }),
        ),
      )
    assert picture.left == row.left as row.reason
    assert picture.top == row.top as row.reason
    assert picture.units_per_pixel == 8 as row.reason
  })
  // The top-left pixel is drawn from the area of the first row and first column: here
  // a high area at (row 60, column 62) and a low one at (row 61, column 63) make a
  // box of 128 by 128 pixels whose other two corners hold no file.
  let box =
    picture_of(
      ground: terrain_support.ground_of([
        #(60, 62, terrain_support.uniform_file(raw: high_raw)),
        #(61, 63, terrain_support.uniform_file(raw: low_raw)),
      ]),
    )
  assert box.width == 128
  assert box.height == 128
  assert pixel(picture: box, x: 0, y: 0) == #(grey, 255)
  assert pixel(picture: box, x: 127, y: 127) == #(grey, floor_alpha)
  assert pixel(picture: box, x: 127, y: 0) == #(grey, 0)
  assert pixel(picture: box, x: 0, y: 127) == #(grey, 0)
}

type Clear {
  Clear(
    reason: String,
    files: List(#(Int, Int, BitArray)),
    width: Int,
    height: Int,
    clear: List(#(Int, Int)),
    drawn: List(#(Int, Int)),
    clear_count: Int,
  )
}

/// A file of flat chunks whose chunk in slot 17 (column 1, row 1: x 32 to 64 and z 32 to
/// 64 of the area, pixels 4 to 7 across and down) is the given one, or is missing.
fn file_with_slot_17(chunk chunk: Result(Int, Nil)) -> BitArray {
  terrain_support.span(from: 0, to: 255)
  |> list.filter_map(fn(slot) {
    case slot, chunk {
      17, Error(Nil) -> Error(Nil)
      17, Ok(raw) -> Ok(#(slot, terrain_support.uniform(raw:)))
      _, _ ->
        Ok(#(slot, terrain_support.uniform(raw: terrain_support.flat_raw)))
    }
  })
  |> terrain_support.file
}

pub fn a_place_with_no_ground_is_drawn_clear_test() -> Nil {
  use <- owned_test.run(60_000)
  let flat = terrain_support.flat_file()
  let in_slot_17 = [#(4, 4), #(7, 7), #(4, 7), #(7, 4)]
  let around_slot_17 = [#(3, 4), #(8, 7), #(4, 3), #(7, 8), #(0, 0), #(63, 63)]
  // One row for each way a place has no ground (`terrain.NoGround`).
  let rows = [
    Clear(
      "no file: the area at column 65 lies inside the box and is not there",
      [#(64, 64, flat), #(64, 66, flat)],
      192,
      64,
      [#(64, 0), #(127, 63), #(100, 30)],
      [#(0, 0), #(63, 63), #(128, 0), #(191, 63)],
      4096,
    ),
    Clear(
      "no chunk: the file holds no chunk in slot 17",
      [#(64, 64, file_with_slot_17(chunk: Error(Nil)))],
      64,
      64,
      in_slot_17,
      around_slot_17,
      16,
    ),
    Clear(
      "no layer: the chunk holds the client's shared default, every value 0x1fff",
      [#(64, 64, file_with_slot_17(chunk: Ok(0x1fff)))],
      64,
      64,
      in_slot_17,
      around_slot_17,
      16,
    ),
    Clear(
      "a hole: every cell of the chunk has bit 15 set",
      [
        #(
          64,
          64,
          file_with_slot_17(chunk: Ok(terrain_support.flat_raw + 0x8000)),
        ),
      ],
      64,
      64,
      in_slot_17,
      around_slot_17,
      16,
    ),
  ]
  list.each(rows, fn(row) {
    let picture = picture_of(ground: terrain_support.ground_of(row.files))
    assert picture.width == row.width as row.reason
    assert picture.height == row.height as row.reason
    list.each(row.clear, fn(place) {
      assert pixel(picture:, x: place.0, y: place.1) == #(grey, 0) as row.reason
    })
    list.each(row.drawn, fn(place) {
      assert pixel(picture:, x: place.0, y: place.1) == #(grey, 255)
        as row.reason
    })
    // The pixels clear are only those, and the place with no ground does not
    // reach the lowest or the highest height.
    let clear =
      list.count(png_support.all_pixels(pixels: picture.pixels), fn(each) {
        each.1 == 0
      })
    assert clear == row.clear_count as row.reason
    assert is_height_of(picture.lowest, raw: terrain_support.flat_raw)
      as row.reason
    assert is_height_of(picture.highest, raw: terrain_support.flat_raw)
      as row.reason
  })
}

pub fn flat_ground_is_drawn_in_one_shade_test() -> Nil {
  use <- owned_test.run(60_000)
  // Whatever the height, the lowest equals the highest, which would divide by
  // zero: flat ground is alpha 255, this project's own guard (the client has none).
  list.each([terrain_support.flat_raw, low_raw, 32_767, 0], fn(raw) {
    let picture =
      picture_of(
        ground: terrain_support.ground_at_origin(
          file: terrain_support.uniform_file(raw:),
        ),
      )
    let pixels = png_support.all_pixels(pixels: picture.pixels)
    assert list.length(pixels) == 4096
    assert list.all(pixels, fn(each) { each == #(grey, 255) })
    assert is_height_of(picture.lowest, raw:)
    assert is_height_of(picture.highest, raw:)
  })
}

pub fn a_ground_with_no_area_has_no_picture_test() -> Nil {
  use <- owned_test.run(5000)
  assert ground_picture.of(ground: terrain.empty())
    == Error(ground_picture.NoArea)
}

pub fn a_ground_whose_places_all_have_no_height_has_no_picture_test() -> Nil {
  use <- owned_test.run(60_000)
  // The lowest and the highest height would be of no pixel: one row for each way
  // every place of an area's file answers no ground.
  let rows = [
    #("no chunk: the file holds none", terrain_support.file([])),
    #("no layer: every chunk holds the client's shared default", {
      terrain_support.uniform_file(raw: 0x1fff)
    }),
    #("a hole: every cell of every chunk has bit 15 set", {
      terrain_support.uniform_file(raw: terrain_support.flat_raw + 0x8000)
    }),
  ]
  list.each(rows, fn(row) {
    assert ground_picture.of(ground: terrain_support.ground_at_origin(
        file: row.1,
      ))
      == Error(ground_picture.NoHeight)
      as row.0
  })
}
