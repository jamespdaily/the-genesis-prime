//// The PNG file the dashboard's tools write of a ground picture. Expected values
//// are the PNG standard's (the browser's reader), not the client's: an 8-byte
//// signature, then chunks each of a length, a type, data and a CRC-32 over the
//// type and data, in the order IHDR, IDAT, IEND; the header of an 8-bit
//// grey-plus-alpha picture holds colour type 4; the pixels are a zlib stream of
//// rows each led by a filter byte. The CRCs written out are those of a header
//// and of the IEND chunk, worked out apart from the code under test with
//// Python's `zlib.crc32`.

import data/world/terrain_support
import gleam/bit_array
import gleam/int
import gleam/list
import tools/dashboard/png
import tools/dashboard/png_support
import tools/owned_test

/// The pixels of a picture `width` by `height`, made by a rule of the test's own: the
/// grey byte of a pixel is (37 x + 11 y) mod 256, the alpha byte (5 x + 29 y + 3) mod 256.
fn pixels_of(width width: Int, height height: Int) -> BitArray {
  terrain_support.span(from: 0, to: height - 1)
  |> list.flat_map(fn(y) {
    terrain_support.span(from: 0, to: width - 1)
    |> list.map(fn(x) {
      let grey = { 37 * x + 11 * y } % 256
      let alpha = { 5 * x + 29 * y + 3 } % 256
      <<grey, alpha>>
    })
  })
  |> bit_array.concat
}

fn written(width width: Int, height height: Int) -> BitArray {
  let assert Ok(file) =
    png.encode(width:, height:, pixels: pixels_of(width:, height:))
    as "a picture of pixels the right size is written"
  file
}

pub fn the_png_holds_the_signature_a_header_and_a_checksum_on_every_chunk_test() -> Nil {
  use <- owned_test.run(5000)
  let file = written(width: 3, height: 2)
  let assert Ok(chunks) = png_support.chunks(png: file)
    as "the file is a signature and whole chunks"
  assert bit_array.slice(file, 0, 8) == Ok(png_support.signature)
  // The order of the standard: the header first, the data chunks, the end last.
  let kinds = list.map(chunks, fn(chunk) { chunk.kind })
  assert list.first(kinds) == Ok("IHDR")
  assert list.last(kinds) == Ok("IEND")
  assert list.count(kinds, fn(kind) { kind == "IHDR" }) == 1
  assert list.count(kinds, fn(kind) { kind == "IEND" }) == 1
  assert list.count(kinds, fn(kind) { kind == "IDAT" }) >= 1
  assert list.all(kinds, fn(kind) {
    list.contains(["IHDR", "IDAT", "IEND"], kind)
  })
  // Every chunk's CRC-32 covers its type and data.
  list.each(chunks, fn(chunk) {
    assert chunk.checksum
      == png_support.checksum_of(kind: chunk.kind, data: chunk.data)
  })
  // The header of 3 by 2 pixels of 8 bits, colour type 4 (grey and alpha), the
  // standard's one compression method and filter method, and no interlace.
  let assert Ok(header) = list.first(chunks)
  assert header.data == <<0, 0, 0, 3, 0, 0, 0, 2, 8, 4, 0, 0, 0>>
  assert header.checksum == 0x377dae91
  // The end chunk holds no data, and its CRC-32 is the same in every PNG.
  let assert Ok(end) = list.last(chunks)
  assert end.data == <<>>
  assert end.checksum == 0xae426082
}

pub type Size {
  Size(width: Int, height: Int)
}

pub fn the_pixels_of_a_png_come_back_when_it_is_read_again_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [Size(1, 1), Size(3, 2), Size(5, 1), Size(64, 64)]
  list.each(rows, fn(size) {
    let file = written(width: size.width, height: size.height)
    let assert Ok(decoded) = png_support.decode(png: file)
      as { "the file of " <> int.to_string(size.width) <> " wide is read" }
    assert decoded.width == size.width
    assert decoded.height == size.height
    assert decoded.pixels == pixels_of(width: size.width, height: size.height)
  })
}

type Refused {
  Refused(
    reason: String,
    width: Int,
    height: Int,
    pixels: BitArray,
    expected: png.Refusal,
  )
}

pub fn a_png_of_no_pixels_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    Refused("no width", 0, 1, <<>>, png.NoPixels),
    Refused("no height", 1, 0, <<>>, png.NoPixels),
    Refused("neither", 0, 0, <<>>, png.NoPixels),
    Refused("a negative width", -1, 1, <<>>, png.NoPixels),
    Refused("a width of none and bytes anyway", 0, 2, <<1, 2>>, png.NoPixels),
    // Not asked for by the standard but by the writer: a picture whose bytes are not
    // 2 for each pixel would make a stream the reader of the browser refuses.
    Refused(
      "too few bytes",
      2,
      2,
      <<1, 2, 3, 4, 5, 6, 7>>,
      png.WrongPixelCount(8, 7),
    ),
    Refused("no bytes for a pixel", 1, 1, <<>>, png.WrongPixelCount(2, 0)),
  ]
  list.each(rows, fn(row) {
    assert png.encode(width: row.width, height: row.height, pixels: row.pixels)
      == Error(row.expected)
      as row.reason
  })
}
