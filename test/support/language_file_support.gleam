//// Plants a language file (`en-US.bin`) for tests: the bytes of the fact file's
//// `language_file.layout` from the texts given, written to a scratch folder the caller's body
//// runs in.

import genesis_prime/data/message/bit_stream
import gleam/bit_array
import gleam/int
import gleam/list
import simplifile
import support/planted_table

/// The bytes of a language file holding these texts by id, in id order: the 0x60-byte header,
/// the 8-byte entries, then each text as zero-terminated UTF-16LE.
pub fn bytes(texts texts: List(#(Int, String))) -> BitArray {
  bytes_of_units(
    texts: list.map(texts, fn(text) {
      #(text.0, bit_stream.utf16_units(text.1))
    }),
  )
}

/// The bytes of a language file holding these texts as UTF-16 code units, which a test may
/// make invalid (a lone surrogate).
pub fn bytes_of_units(texts texts: List(#(Int, List(Int)))) -> BitArray {
  let sorted = list.sort(texts, fn(a, b) { int.compare(a.0, b.0) })
  let units = list.map(sorted, fn(text) { list.append(text.1, [0]) })
  let #(length, starts) =
    list.fold(units, #(0, []), fn(state, text_units) {
      #(state.0 + list.length(text_units), [state.0, ..state.1])
    })
  let entries =
    list.zip(sorted, list.reverse(starts))
    |> list.map(fn(entry) {
      let #(#(text_id, _), start) = entry
      <<text_id:32-little, start:32-little>>
    })
    |> bit_array.concat
  let text =
    units
    |> list.flatten
    |> list.map(fn(unit) { <<unit:16-little>> })
    |> bit_array.concat
  let count = list.length(sorted)
  bit_array.concat([
    <<
      "XETL":utf8,
      0:size(480),
      count:32-little,
      0:32,
      // The entries' place, the text's length in characters and its place, from byte 0x60.
      0:64-little,
      length:64-little,
      { 8 * count }:64-little,
    >>,
    entries,
    text,
  ])
}

/// Runs `body` with the path of a file holding `bytes`, in a scratch folder removed after.
pub fn with_bytes(bytes bytes: BitArray, body body: fn(String) -> a) -> a {
  use folder <- planted_table.with_folder("/tmp")
  let file = folder <> "/en-US.bin"
  let assert Ok(Nil) = simplifile.write_bits(file, bytes)
    as "the scratch language file could not be written"
  body(file)
}

/// Runs `body` with the path of a file holding these texts by id.
pub fn with_texts(
  texts texts: List(#(Int, String)),
  body body: fn(String) -> a,
) -> a {
  with_bytes(bytes: bytes(texts:), body:)
}

/// Runs `body` with the path of a language file with no texts.
pub fn with_no_texts(body body: fn(String) -> a) -> a {
  with_texts(texts: [], body:)
}
