//// A PNG file of a picture of 8-bit greyscale-plus-alpha pixels, which the
//// dashboard serves for the ground of a zone.
////
//// No Gleam package writes a PNG: OTP's `zlib` compresses the pixels and
//// `erlang:crc32` checks each chunk, and the rest is the few bytes written here.

import gleam/bit_array
import gleam/bool
import gleam/list

/// Why a picture cannot be written as a PNG.
pub type Refusal {
  /// The width or the height is 0, which the PNG standard forbids.
  NoPixels
  /// The pixels are not 2 bytes (grey, then alpha) for each of the width
  /// times the height.
  WrongPixelCount(expected: Int, found: Int)
}

/// The 8 bytes that open every PNG file.
const signature = <<137, 80, 78, 71, 13, 10, 26, 10>>

/// The CRC-32 of `data`.
@external(erlang, "erlang", "crc32")
fn crc32(data data: BitArray) -> Int

/// A chunk of a PNG file: the length of `data`, `kind` (4 bytes of text), `data`
/// and the CRC-32 of `kind` and `data`.
fn chunk(kind kind: BitArray, data data: BitArray) -> BitArray {
  let size = bit_array.byte_size(data)
  let checksum = crc32(bit_array.concat([kind, data]))
  <<size:size(32), kind:bits, data:bits, checksum:size(32)>>
}

/// The zlib stream (RFC 1950) of `raw`.
@external(erlang, "zlib", "compress")
fn compress(raw raw: BitArray) -> BitArray

/// The PNG file of a picture `width` by `height` pixels: `pixels` holds the
/// grey byte and then the alpha byte of each pixel, row by row from the top,
/// each row from the left.
pub fn encode(
  width width: Int,
  height height: Int,
  pixels pixels: BitArray,
) -> Result(BitArray, Refusal) {
  use <- bool.guard(when: width < 1 || height < 1, return: Error(NoPixels))
  let row_bytes = 2 * width
  let expected = row_bytes * height
  let found = bit_array.byte_size(pixels)
  use <- bool.guard(
    when: found != expected,
    return: Error(WrongPixelCount(expected:, found:)),
  )
  // 8 bits a sample, colour type 4 (grey and alpha), the standard's one
  // compression and filter method, no interlacing.
  let header = <<width:size(32), height:size(32), 8, 4, 0, 0, 0>>
  Ok(
    bit_array.concat([
      signature,
      chunk(<<"IHDR":utf8>>, header),
      chunk(<<"IDAT":utf8>>, compress(filtered_rows(pixels, row_bytes))),
      chunk(<<"IEND":utf8>>, <<>>),
    ]),
  )
}

/// The rows of `pixels`, each led by the filter byte 0 (none): the layout of the
/// data that the zlib stream of an IDAT chunk holds.
fn filtered_rows(pixels: BitArray, row_bytes: Int) -> BitArray {
  filtered_rows_loop(pixels, row_bytes, [])
  |> list.reverse
  |> bit_array.concat
}

fn filtered_rows_loop(
  pixels: BitArray,
  row_bytes: Int,
  led: List(BitArray),
) -> List(BitArray) {
  case pixels {
    <<row:bytes-size(row_bytes), rest:bytes>> ->
      filtered_rows_loop(rest, row_bytes, [<<0, row:bits>>, ..led])
    _ -> led
  }
}
