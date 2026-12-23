//// The digests of bytes. The SHA-256 is the text the server and its tools compare:
//// lower-case hex, the form `sha256sum` and `shasum -a 256` print. The CRC-32 is a
//// number, the same on every ERTS release and machine.

import gleam/bit_array
import gleam/crypto
import gleam/string

/// The SHA-256 of the bytes as lower-case hex.
pub fn sha256(bytes: BitArray) -> String {
  crypto.hash(crypto.Sha256, bytes)
  |> bit_array.base16_encode
  |> string.lowercase
}

/// The SHA-256 of the lines, one to a line joined by line feeds with none after the last: a line added, dropped or
/// changed changes it.
pub fn of_lines(lines: List(String)) -> String {
  lines
  |> string.join("\n")
  |> bit_array.from_string
  |> sha256
}

/// The CRC-32 of the bytes.
@external(erlang, "erlang", "crc32")
pub fn crc32(bytes: BitArray) -> Int
