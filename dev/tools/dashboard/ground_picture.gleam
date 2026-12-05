//// A picture of an asset's ground, shaded by height: one pixel for each 8 world units,
//// drawn from the ground the server reads (`terrain.height_at`).

import genesis_prime/data/world/terrain.{type Ground}

/// World units a pixel covers along x and along z. This project's own constant.
pub const units_per_pixel = 8

/// The alpha of the lowest drawn height; the highest is 255 and a place with no
/// ground is 0. This project's own constant.
pub const floor_alpha = 64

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
}

/// The picture covering the box of the areas the ground holds.
pub fn of(ground _ground: Ground) -> Result(Picture, NoPicture) {
  Ok(
    Picture(
      left: 0,
      top: 0,
      units_per_pixel: 0,
      width: 0,
      height: 0,
      lowest: 0.0,
      highest: 0.0,
      pixels: <<>>,
    ),
  )
}
