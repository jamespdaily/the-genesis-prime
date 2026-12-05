//// What the tests of the ground picture share: a reader of a PNG file that
//// follows the PNG standard (the signature, then chunks of a length, a type,
//// data and a CRC-32 over the type and data), and a lookup of one pixel in a
//// picture's grey-plus-alpha bytes. Its zlib and CRC-32 are Erlang's own, not
//// the code under test.

import gleam/bit_array
import gleam/list
import gleam/result

/// The first 8 bytes of every PNG file.
pub const signature = <<137, 80, 78, 71, 13, 10, 26, 10>>

/// One chunk of a PNG file: its 4-letter type, its data and the CRC-32 the
/// file holds for them.
pub type Chunk {
  Chunk(kind: String, data: BitArray, checksum: Int)
}

/// Why a file is not a PNG of 8-bit grey-plus-alpha pixels.
pub type Unreadable {
  NoSignature
  ChunkTypeNotText
  ChunkCutShort
  NoHeader
  HeaderNotGreyAndAlpha
  RowCutShortOrFiltered
  BytesAfterLastRow
}

/// A picture read back from a PNG file: its size, and its pixels as the grey
/// byte and then the alpha byte of each, row by row from the top.
pub type Decoded {
  Decoded(width: Int, height: Int, pixels: BitArray)
}

@external(erlang, "erlang", "crc32")
fn crc32(data: BitArray) -> Int

@external(erlang, "zlib", "uncompress")
fn uncompress(data: BitArray) -> BitArray

/// The CRC-32 the standard puts on a chunk: over its type and data.
pub fn checksum_of(kind kind: String, data data: BitArray) -> Int {
  crc32(bit_array.concat([<<kind:utf8>>, data]))
}

/// The chunks of a PNG file after its signature, or why it is not one.
pub fn chunks(png png: BitArray) -> Result(List(Chunk), Unreadable) {
  case png {
    <<137, 80, 78, 71, 13, 10, 26, 10, rest:bytes>> -> chunks_from(rest, [])
    _ -> Error(NoSignature)
  }
}

fn chunks_from(
  rest: BitArray,
  found: List(Chunk),
) -> Result(List(Chunk), Unreadable) {
  case rest {
    <<>> -> Ok(list.reverse(found))
    <<
      length:32,
      kind:bytes-size(4),
      data:bytes-size(length),
      checksum:32,
      more:bytes,
    >> ->
      case bit_array.to_string(kind) {
        Ok(name) -> chunks_from(more, [Chunk(name, data, checksum), ..found])
        Error(Nil) -> Error(ChunkTypeNotText)
      }
    _ -> Error(ChunkCutShort)
  }
}

/// The picture a PNG file of 8-bit grey-plus-alpha pixels holds: its header's
/// size, and the pixels of its zlib stream with each row's filter byte (which
/// must be 0, none) taken off.
pub fn decode(png png: BitArray) -> Result(Decoded, Unreadable) {
  use found <- result.try(chunks(png:))
  use header <- result.try(
    list.find(found, fn(chunk) { chunk.kind == "IHDR" })
    |> result.replace_error(NoHeader),
  )
  case header.data {
    <<width:32, height:32, 8, 4, 0, 0, 0>> -> {
      let stream =
        found
        |> list.filter(fn(chunk) { chunk.kind == "IDAT" })
        |> list.map(fn(chunk) { chunk.data })
        |> bit_array.concat
      use rows <- result.try(rows_of(uncompress(stream), width * 2, height, []))
      Ok(Decoded(width:, height:, pixels: bit_array.concat(rows)))
    }
    _ -> Error(HeaderNotGreyAndAlpha)
  }
}

fn rows_of(
  stream: BitArray,
  row_bytes: Int,
  rows_left: Int,
  found: List(BitArray),
) -> Result(List(BitArray), Unreadable) {
  case rows_left, stream {
    0, <<>> -> Ok(list.reverse(found))
    0, _ -> Error(BytesAfterLastRow)
    _, <<0, row:bytes-size(row_bytes), more:bytes>> ->
      rows_of(more, row_bytes, rows_left - 1, [row, ..found])
    _, _ -> Error(RowCutShortOrFiltered)
  }
}

/// The grey byte and the alpha byte of the pixel at column `x` and row `y`
/// (from the top left) of `pixels`, which hold `width` pixels to a row.
pub fn pixel_at(
  pixels pixels: BitArray,
  width width: Int,
  x x: Int,
  y y: Int,
) -> #(Int, Int) {
  let skipped = { y * width + x } * 2
  let assert <<_:bytes-size(skipped), grey, alpha, _:bytes>> = pixels
    as "the pixel lies inside the picture"
  #(grey, alpha)
}

/// Every pixel's grey and alpha bytes, row by row from the top.
pub fn all_pixels(pixels pixels: BitArray) -> List(#(Int, Int)) {
  case pixels {
    <<grey, alpha, more:bytes>> -> [#(grey, alpha), ..all_pixels(more)]
    _ -> []
  }
}
