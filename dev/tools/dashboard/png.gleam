//// A PNG file of a picture of 8-bit greyscale-plus-alpha pixels, which the
//// dashboard serves for the ground of a zone.
////
//// The signature and each chunk (its length, type, data and CRC-32) come from
//// the hex package `png` (0.2.1, pure Erlang): its `header/0` and `chunk/2`
//// through exact types. The rest of that package is not used: its writer is
//// built on a file handle and a map of options, which no exact Gleam type
//// states. The pixels are compressed by OTP's `zlib:compress/1`, as the package
//// would. The package writes the same bytes at the same speed as a writer of the
//// chunks written here (Western's whole picture, 1728 x 1088 pixels: 10 ms of
//// smooth ground, 201 ms of noise against 10 and 196 ms).

import gleam/bit_array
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
@external(erlang, "png", "header")
fn signature() -> BitArray

/// A chunk of a PNG file: the length of `data`, `kind` (4 bytes of text), `data`
/// and the CRC-32 of `kind` and `data`.
@external(erlang, "png", "chunk")
fn chunk(kind kind: BitArray, data data: BitArray) -> BitArray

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
  case width < 1 || height < 1 {
    True -> Error(NoPixels)
    False -> {
      let row_bytes = 2 * width
      let expected = row_bytes * height
      case bit_array.byte_size(pixels) == expected {
        False ->
          Error(WrongPixelCount(expected:, found: bit_array.byte_size(pixels)))
        True -> {
          // 8 bits a sample, colour type 4 (grey and alpha), the standard's one
          // compression and filter method, no interlacing.
          let header = <<width:size(32), height:size(32), 8, 4, 0, 0, 0>>
          Ok(
            bit_array.concat([
              signature(),
              chunk(<<"IHDR":utf8>>, header),
              chunk(<<"IDAT":utf8>>, compress(filtered_rows(pixels, row_bytes))),
              chunk(<<"IEND":utf8>>, <<>>),
            ]),
          )
        }
      }
    }
  }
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
