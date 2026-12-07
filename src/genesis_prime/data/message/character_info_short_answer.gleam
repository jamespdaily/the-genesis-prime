//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0598 (character_info_short_answer), server to client: the short
//// answer to a 0x0597: the result (0 is found; 1 to 7 have no name in the
//// client and every callback treats them as not found, opcode.0x598.result),
//// the realm and character id asked, the character's name and its faction; the
//// name has a 16-bit count of UTF-16 units and no terminator, and at most 32
//// units, the client's name buffer: its reader takes any count, and the
//// terminator it writes after the 32nd unit ends the name there (reader
//// 0x1400a2eb0, KeepCharacterName 0x1403f8590); a found result stores the name
//// and answers the name lookups and the info lookups of kinds 0, 1, 5 and 8,
//// and the answer never resolves a friend or rival (kinds 2 and 3). Its fields
//// are listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x598` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0598

/// The body of message 0x0598, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CharacterInfoShortAnswer {
  CharacterInfoShortAnswer(
    result: Int,
    realm: Int,
    character_id: Int,
    name: String,
    faction: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: CharacterInfoShortAnswer,
) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("result", message.result, 3)
  |> bit_stream.write_unsigned("realm", message.realm, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_counted_wide_text_without_terminator(
    "name",
    message.name,
    32,
  )
  |> bit_stream.write_unsigned("faction", message.faction, 14)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CharacterInfoShortAnswer, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(realm, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name, reader) <- result.try(
    bit_stream.read_counted_wide_text_without_terminator(reader, 32),
  )
  use #(faction, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CharacterInfoShortAnswer(result:, realm:, character_id:, name:, faction:))
}
