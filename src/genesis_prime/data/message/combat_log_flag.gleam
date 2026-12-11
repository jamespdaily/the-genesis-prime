//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0248 (combat_log_flag), client to server: the client's combat log
//// flag word (game 0x7ba4) after the player changed
//// cmbtlog.disableOtherPlayers; the client sets or clears bit 0 only, so the
//// word is 0 or 1, and the writer 0x14007d010 has no reader. Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0xd5.combat_log_options` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0248

/// The body of message 0x0248, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CombatLogFlag {
  CombatLogFlag(hides_other_players: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: CombatLogFlag) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned_below(
    "hides_other_players",
    message.hides_other_players,
    32,
    2,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CombatLogFlag, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(hides_other_players, reader) <- result.try(
    bit_stream.read_unsigned_below(reader, "hides_other_players", 32, 2),
  )
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CombatLogFlag(hides_other_players:))
}
