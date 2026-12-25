//// The SHA-256 digest as the text the server and its tools compare: lower-case
//// hex, the form `sha256sum` and `shasum -a 256` print.

import gleam/bit_array
import gleam/crypto
import gleam/string

/// The SHA-256 of the bytes as lower-case hex.
pub fn sha256(bytes: BitArray) -> String {
  crypto.hash(crypto.Sha256, bytes)
  |> bit_array.base16_encode
  |> string.lowercase
}

/// A number from 0 to 2^32 - 1 that the bytes choose, the same on every machine: the first
/// 32 bits of their SHA-256. Inputs that differ in one bit give unrelated numbers.
pub fn number(bytes: BitArray) -> Int {
  case crypto.hash(crypto.Sha256, bytes) {
    <<number:32, _:bits>> -> number
    _ -> panic as "a SHA-256 has 256 bits"
  }
}

/// The SHA-256 of the lines, one to a line joined by line feeds with none after the last: a line added, dropped or
/// changed changes it.
pub fn of_lines(lines: List(String)) -> String {
  lines
  |> string.join("\n")
  |> bit_array.from_string
  |> sha256
}
