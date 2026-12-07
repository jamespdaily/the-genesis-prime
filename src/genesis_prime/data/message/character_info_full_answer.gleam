//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0599 (character_info_full_answer), server to client: the full
//// answer to a 0x0597: the body of 0x0598, then whether the character is
//// online, its path, class and level, the offline flag and the time last
//// online; the client first runs the 0x0598 handler on it, then answers every
//// info lookup for the character, of every kind (opcode.0x599); the last field
//// is a float of signed days from now kept as its 32 bits: below 0 it is that
//// many days ago, 0 or more leaves the last-online time 0
//// (opcode.0x599.last_online); a result other than 0 is not found, and the
//// body keeps its full length. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `opcode.0x599` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0599

/// The body of message 0x0599, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type CharacterInfoFullAnswer {
  CharacterInfoFullAnswer(
    result: Int,
    realm: Int,
    character_id: Int,
    name: String,
    faction: Int,
    online: Int,
    path: Int,
    class: Int,
    level: Int,
    offline_flag: Int,
    last_online_days: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(
  message: CharacterInfoFullAnswer,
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
  |> bit_stream.write_unsigned("online", message.online, 1)
  |> bit_stream.write_unsigned("path", message.path, 3)
  |> bit_stream.write_unsigned("class", message.class, 14)
  |> bit_stream.write_unsigned("level", message.level, 32)
  |> bit_stream.write_unsigned("offline_flag", message.offline_flag, 1)
  |> bit_stream.write_float32_bits("last_online_days", message.last_online_days)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(CharacterInfoFullAnswer, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(realm, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(name, reader) <- result.try(
    bit_stream.read_counted_wide_text_without_terminator(reader, 32),
  )
  use #(faction, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(online, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(path, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(class, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(level, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(offline_flag, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(last_online_days, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(CharacterInfoFullAnswer(
    result:,
    realm:,
    character_id:,
    name:,
    faction:,
    online:,
    path:,
    class:,
    level:,
    offline_flag:,
    last_online_days:,
  ))
}
