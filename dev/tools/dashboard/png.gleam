//// A PNG file of a picture of 8-bit greyscale-plus-alpha pixels, which the
//// dashboard serves for the ground of a zone.

/// Why a picture cannot be written as a PNG.
pub type Refusal {
  /// The width or the height is 0, which the PNG standard forbids.
  NoPixels
  /// The pixels are not 2 bytes (grey, then alpha) for each of the width
  /// times the height.
  WrongPixelCount(expected: Int, found: Int)
}

/// The PNG file of a picture `width` by `height` pixels: `pixels` holds the
/// grey byte and then the alpha byte of each pixel, row by row from the top,
/// each row from the left.
pub fn encode(
  width _width: Int,
  height _height: Int,
  pixels _pixels: BitArray,
) -> Result(BitArray, Refusal) {
  Ok(<<>>)
}
