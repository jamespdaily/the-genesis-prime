//// A picture of an asset's ground, shaded by height: one pixel for each 8 world units,
//// drawn from the ground the server reads (`terrain.height_at`).
////
//// ```
//// Ground ─▶ the box of its areas ─▶ height_at at each pixel's centre ─▶ lowest, highest
////        ─▶ alpha 64 to 255 by height (0 where there is no ground) ─▶ Picture
//// ```
////
//// - **The box.** The lowest to the highest row and column of the areas the ground
////   holds, 64 pixels for each area (512 units, `area_file.cell`): the picture's top
////   left is the corner of the first column and the first row, `(column - 64) * 512`
////   and `(row - 64) * 512`, so a pixel's world place is read off the picture.
//// - **A pixel.** Its centre, 4 units in from its corner, falls on a vertex of the
////   ground's cells (a cell is 2 units), so the height at a pixel is a vertex height,
////   with no blending (`terrain.height_at`, 0x14037d790).
//// - **The shade.** The one grey (200) and an alpha that carries the height: 64 at
////   the lowest drawn height, 255 at the highest, linear between, 0 where the ground
////   answers no file, chunk, layer or a hole (0x1402df8a0, 0x140c41340, 0x140386280).
////   The page shows the alpha as a mask over a colour of its own.
//// - **Flat ground.** Where the highest equals the lowest every drawn pixel is 255
////   (no division by zero).

import genesis_prime/data/world/terrain.{type Ground}
import gleam/bit_array
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// World units a pixel covers along x and along z. This project's own constant.
pub const units_per_pixel = 8

/// The alpha of the lowest drawn height; the highest is 255 and a place with no
/// ground is 0. This project's own constant.
pub const floor_alpha = 64

/// The grey byte of every pixel. This project's own constant: the alpha carries the
/// height, and the page colours the picture.
const grey = 200

/// World units an area covers along x and along z (`area_file.cell`).
const area_units = 512

/// The picture of an asset's ground. `left` and `top` are the world position
/// of the top-left pixel's corner; `pixels` hold the grey byte and then the
/// alpha byte of each of `width` by `height` pixels, row by row from the top
/// (z increasing), each row from the left (x increasing); `lowest` and
/// `highest` are the heights the alpha runs between.
pub type Picture {
  Picture(
    left: Int,
    top: Int,
    units_per_pixel: Int,
    width: Int,
    height: Int,
    lowest: Float,
    highest: Float,
    pixels: BitArray,
  )
}

/// Why a ground has no picture.
pub type NoPicture {
  /// The ground holds no area file.
  NoArea
  /// The ground holds area files but no pixel of their box has a height: every
  /// place answers no chunk, no layer or a hole.
  NoHeight
}

/// The rows and columns of the areas a ground holds, from the first to the last
/// of each.
type Box {
  Box(first_row: Int, last_row: Int, first_column: Int, last_column: Int)
}

/// The picture covering the box of the areas the ground holds.
pub fn of(ground ground: Ground) -> Result(Picture, NoPicture) {
  use box <- result.try(box_of(ground))
  let per_area = area_units / units_per_pixel
  let width = { box.last_column - box.first_column + 1 } * per_area
  let height = { box.last_row - box.first_row + 1 } * per_area
  let left = { box.first_column - 64 } * area_units
  let top = { box.first_row - 64 } * area_units
  // The heights are read once, a row at a time, as the bytes `heights_row`
  // describes: the shade needs the lowest and the highest before any pixel is made.
  let rows =
    int.range(from: 0, to: height, with: [], run: fn(rows, y) {
      [heights_row(ground:, left:, width:, z: centre(top, y)), ..rows]
    })
    |> list.reverse
  use #(lowest, highest) <- result.try(
    list.fold(rows, None, fn(range, row) { widen_over(row, range) })
    |> option.to_result(NoHeight),
  )
  Ok(Picture(
    left:,
    top:,
    units_per_pixel:,
    width:,
    height:,
    lowest:,
    highest:,
    pixels: rows
      |> list.map(fn(row) { shaded_row(row, lowest:, highest:, led: []) })
      |> bit_array.concat,
  ))
}

/// The box of the areas the ground holds, or `NoArea` when it holds none.
fn box_of(ground: Ground) -> Result(Box, NoPicture) {
  case terrain.squares(ground:) {
    [] -> Error(NoArea)
    [#(row, column), ..rest] ->
      Ok(
        list.fold(rest, Box(row, row, column, column), fn(box, square) {
          Box(
            first_row: int.min(box.first_row, square.0),
            last_row: int.max(box.last_row, square.0),
            first_column: int.min(box.first_column, square.1),
            last_column: int.max(box.last_column, square.1),
          )
        }),
      )
  }
}

/// The world coordinate of the centre of the pixel `index` places from the corner
/// at `origin`.
fn centre(origin: Int, index: Int) -> Float {
  int.to_float(origin + index * units_per_pixel + units_per_pixel / 2)
}

/// The heights along one row of pixels at `z`, left to right, as bytes: a pixel with
/// ground is a 1 and its height as a 64-bit float, one with none is a 0.
fn heights_row(
  ground ground: Ground,
  left left: Int,
  width width: Int,
  z z: Float,
) -> BitArray {
  int.range(from: 0, to: width, with: <<>>, run: fn(row, x) {
    case terrain.height_at(ground:, x: centre(left, x), z:) {
      Ok(height) -> <<row:bits, 1, height:float>>
      // Every `NoGround` is drawn clear.
      Error(terrain.OutsideTheWorld)
      | Error(terrain.NoFile)
      | Error(terrain.NoChunk)
      | Error(terrain.NoLayer)
      | Error(terrain.Hole) -> <<row:bits, 0>>
    }
  })
}

/// The lowest and highest height over a row of `heights_row` bytes and a range already
/// found, which is `None` while no height has been found.
fn widen_over(
  row: BitArray,
  range: Option(#(Float, Float)),
) -> Option(#(Float, Float)) {
  case row {
    <<1, height:float, rest:bits>> ->
      widen_over(rest, case range {
        Some(#(low, high)) ->
          Some(#(float.min(low, height), float.max(high, height)))
        None -> Some(#(height, height))
      })
    <<0, rest:bits>> -> widen_over(rest, range)
    _ -> range
  }
}

/// A row of `heights_row` bytes as pixels: the grey and the alpha of each.
fn shaded_row(
  row: BitArray,
  lowest lowest: Float,
  highest highest: Float,
  led led: List(BitArray),
) -> BitArray {
  case row {
    <<1, height:float, rest:bits>> ->
      shaded_row(rest, lowest:, highest:, led: [
        <<grey, alpha_of(height:, lowest:, highest:)>>,
        ..led
      ])
    <<0, rest:bits>> ->
      shaded_row(rest, lowest:, highest:, led: [<<grey, 0>>, ..led])
    _ -> led |> list.reverse |> bit_array.concat
  }
}

/// The alpha of a drawn height: `floor_alpha` at the lowest, 255 at the highest and
/// linear between, rounded; 255 for all of flat ground.
fn alpha_of(
  height height: Float,
  lowest lowest: Float,
  highest highest: Float,
) -> Int {
  use <- bool.guard(when: highest <=. lowest, return: 255)
  float.round(
    int.to_float(floor_alpha)
    +. int.to_float(255 - floor_alpha)
    *. { height -. lowest }
    /. { highest -. lowest },
  )
}
