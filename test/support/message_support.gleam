//// Shared by the message tests: hexadecimal vectors, checked against the fact
//// file's records that state them.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/choose_resurrection.{ChooseResurrection}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import qcheck
import support/connection_vectors
import support/fact_file

/// A short text of ASCII letters and digits.
pub fn short_text() -> qcheck.Generator(String) {
  qcheck.generic_string(
    qcheck.alphanumeric_ascii_codepoint(),
    qcheck.bounded_int(from: 0, to: 150),
  )
}

/// The bytes of a vector written as hexadecimal groups, spaces ignored, as the
/// fact file's `vector.*` records write them.
pub fn hex(text: String) -> BitArray {
  connection_vectors.hex(string.replace(text, " ", ""))
}

/// The bytes of values laid end to end, each a width in bits and its value, the
/// first value in the lowest bits and the last byte padded with zero bits, as
/// the client's bit stream does. A test writes the widths of a client reader in
/// the reader's order, so the bytes owe nothing to the codec under test.
pub fn packed(values: List(#(Int, Int))) -> BitArray {
  let #(number, total) =
    list.fold(values, #(0, 0), fn(state, value) {
      let #(number, used) = state
      let #(width, bits) = value
      #(number + int.bitwise_shift_left(bits, used), used + width)
    })
  let bytes = { total + 7 } / 8
  <<number:size({ bytes * 8 })-little>>
}

/// The bytes of a counted list of entries as a client reader takes it: the count in `count_bits`
/// bits, then each entry's bits, an entry written as in `packed`.
pub fn counted(
  count_bits count_bits: Int,
  entries entries: List(List(#(Int, Int))),
) -> BitArray {
  packed([#(count_bits, list.length(entries)), ..list.flatten(entries)])
}

/// A wide text as the client's writer lays it out (WriteWideText 0x140336040): a flag bit set when
/// the text has more than 127 UTF-16 units, the count of units in 7 or 15 bits, then each unit in
/// 16 bits.
pub fn wide_text_bits(units units: List(Int)) -> List(#(Int, Int)) {
  let count = list.length(units)
  let count_bits = case count > 127 {
    True -> [#(1, 1), #(15, count)]
    False -> [#(1, 0), #(7, count)]
  }
  list.append(count_bits, list.map(units, fn(unit) { #(16, unit) }))
}

/// The UTF-16 units of a text with no character above the basic plane: one unit for each code
/// point.
pub fn basic_units(text text: String) -> List(Int) {
  list.map(string.to_utf_codepoints(text), string.utf_codepoint_to_int)
}

/// The bits of a wide text of these characters, which have no code point above the basic plane.
pub fn basic_text_bits(text text: String) -> List(#(Int, Int)) {
  wide_text_bits(units: basic_units(text))
}

/// The bytes 01 02 .. 10, the session key of the fact file's vectors.
pub fn session_key() -> BitArray {
  <<1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16>>
}

/// Checks a message against a body vector of the fact file. `name` is the key
/// of the record that gives the bytes, which must state them (`fact_file`): a
/// record that is missing, or whose statement gives other bytes, fails the
/// test. Then `bit_stream.must` is checked against the bytes, and `assert_codec`
/// checks the message against the bytes.
pub fn assert_vector(
  name name: String,
  body body: BitArray,
  value value: a,
  encode encode: fn(a) -> Result(BitArray, EncodeError),
  decode decode: fn(BitArray) -> Result(a, DecodeError),
) -> Nil {
  assert fact_file.gives(record: name, bytes: body) == Ok(Nil)
    as {
      name
      <> ": the fact file has this record, and its statement gives these bytes: "
      <> bit_array.base16_encode(body)
    }
  assert bit_stream.must(value, encode) == body
    as {
      name <> ": the value goes through `bit_stream.must` to the same bytes"
    }
  assert_codec(name:, body:, value:, encode:, decode:)
}

/// Checks a message against the bytes of its body: the bytes decode to the
/// values, the values encode back to the same bytes, and every shorter run of
/// the bytes, one that ends inside a field, is a decode error, as the client's
/// reader fails with 0x80070026 (ReadBitsSlow 0x140336D60). `name` says what
/// gives the bytes.
pub fn assert_codec(
  name name: String,
  body body: BitArray,
  value value: a,
  encode encode: fn(a) -> Result(BitArray, EncodeError),
  decode decode: fn(BitArray) -> Result(a, DecodeError),
) -> Nil {
  assert decode(body) == Ok(value)
    as { name <> ": the bytes decode to the record's values" }
  assert encode(value) == Ok(body)
    as { name <> ": the values encode back to the same bytes" }
  let length = bit_array.byte_size(body)
  int.range(from: 0, to: length, with: Nil, run: fn(_, shorter) {
    let assert Ok(prefix) = bit_array.slice(body, 0, shorter)
      as "a prefix of the vector exists"
    assert decode(prefix) == Error(bit_stream.EndOfData)
      as {
        name
        <> ": the first "
        <> int.to_string(shorter)
        <> " of "
        <> int.to_string(length)
        <> " bytes end inside a field"
      }
  })
}

/// The whole bytes as one number, the first byte the lowest, as the client's bit
/// stream takes bytes read as bits (ReadBytesAsBits).
pub fn little_number(bytes: BitArray) -> Int {
  let size = bit_array.byte_size(bytes) * 8
  let assert <<number:size(size)-little>> = bytes
    as "a whole number of bytes is a number"
  number
}

/// An unsigned value of `bits` bits (0 to 64), every pattern of its bits
/// reachable, with 0 and the largest value drawn more often. qcheck draws an
/// integer from at most 32 bits, so a value of more than 32 bits is two draws.
pub fn unsigned_of(bits: Int) -> qcheck.Generator(Int) {
  let largest = int.bitwise_shift_left(1, bits) - 1
  let anywhere = case bits > 32 {
    False -> qcheck.bounded_int(from: 0, to: largest)
    True -> {
      use high <- qcheck.bind(unsigned_of(bits - 32))
      use low <- qcheck.map(unsigned_of(32))
      high * 4_294_967_296 + low
    }
  }
  qcheck.from_weighted_generators(#(8, anywhere), [
    #(1, qcheck.constant(0)),
    #(1, qcheck.constant(largest)),
  ])
}

/// The bytes with `width` bits from the bit `at` (counted from the first bit of
/// the first byte, least significant bit first, as the client's bit stream
/// does) set to `value`.
pub fn set_bits(
  body body: BitArray,
  at at: Int,
  width width: Int,
  to value: Int,
) -> BitArray {
  let size = bit_array.byte_size(body) * 8
  let number = little_number(body)
  let mask = int.bitwise_shift_left(int.bitwise_shift_left(1, width) - 1, at)
  let cleared = int.bitwise_and(number, int.bitwise_not(mask))
  let changed = int.bitwise_or(cleared, int.bitwise_shift_left(value, at))
  <<changed:size(size)-little>>
}

/// The body of 0x15a for the unit, the choice and the value
/// (`opcode.0x15a`).
pub fn choice_body(
  unit_id unit_id: Int,
  choice choice: Int,
  value value: Int,
) -> BitArray {
  let assert Ok(body) =
    choose_resurrection.encode(ChooseResurrection(
      unit_id:,
      choice:,
      caster_unit_id: value,
    ))
    as "a unit id, a 7-bit choice and a 32-bit value fit the message"
  body
}

/// A 0x361 as the client's reader takes it: the quest, the objective index and its progress.
pub fn quest_progress_frame(
  quest quest: Int,
  index index: Int,
  progress progress: Int,
) -> #(Int, BitArray) {
  #(0x0361, packed([#(15, quest), #(32, index), #(32, progress)]))
}

/// A 0x35c as the client's reader takes it, with objective id 0: the quest and its state.
pub fn quest_state_frame(
  quest quest: Int,
  state state: Int,
) -> #(Int, BitArray) {
  #(0x035C, packed([#(15, quest), #(32, state), #(32, 0)]))
}

/// The result of decoding what an encoder made, with either failure reduced to `Nil`.
pub fn result_decode(
  encoded: Result(BitArray, encode_error),
  decode: fn(BitArray) -> Result(a, decode_error),
) -> Result(a, Nil) {
  use body <- result.try(result.replace_error(encoded, Nil))
  result.replace_error(decode(body), Nil)
}

/// The frame of a message the test plants: its id and the body its encoder made.
pub fn encoded_frame(
  message_id: Int,
  encoded: Result(BitArray, encode_error),
) -> Frame {
  let assert Ok(body) = encoded as "the planted message encodes"
  Frame(message_id:, body:)
}

/// Zero to three of the items, for the counts a property draws.
pub fn few(item: qcheck.Generator(a)) -> qcheck.Generator(List(a)) {
  qcheck.generic_list(item, qcheck.bounded_int(from: 0, to: 3))
}

/// The bits of a half float that holds the whole number `value` exactly, written by the
/// runtime and not by the server's own writer.
pub fn half(value: Int) -> Int {
  let assert <<bits:size(16)>> = <<int.to_float(value):float-size(16)>>
    as "a small integer is a half float"
  bits
}
