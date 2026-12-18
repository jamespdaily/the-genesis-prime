//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x06C5 (player_report), client to server: the player's report of
//// another player: the reported character's identity, the reason (Spam 0, Bot
//// 1, Cheat 2, AFK 3) and the source (Default 0 to Overturn 11) the report
//// window offers, the text (the reported chat line or the typed name), the
//// reported unit's id or 0, the report's time as days from now (0 or less),
//// and whether the reporter asked to ignore the player permanently; the client
//// adds no ignore entry itself and expects no answer. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x6c5` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x06C5

/// The body of message 0x06C5, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PlayerReport {
  PlayerReport(
    realm_id: Int,
    character_id: Int,
    reason: Int,
    source: Int,
    text: String,
    context_id: Int,
    days_from_now: Int,
    ignore_permanently: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PlayerReport) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("realm_id", message.realm_id, 14)
  |> bit_stream.write_unsigned("character_id", message.character_id, 64)
  |> bit_stream.write_unsigned("reason", message.reason, 3)
  |> bit_stream.write_unsigned("source", message.source, 4)
  |> bit_stream.write_wide_text("text", message.text)
  |> bit_stream.write_unsigned("context_id", message.context_id, 64)
  |> bit_stream.write_float32_bits("days_from_now", message.days_from_now)
  |> bit_stream.write_unsigned(
    "ignore_permanently",
    message.ignore_permanently,
    1,
  )
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PlayerReport, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(realm_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(character_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(reason, reader) <- result.try(bit_stream.read_unsigned(reader, 3))
  use #(source, reader) <- result.try(bit_stream.read_unsigned(reader, 4))
  use #(text, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(context_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(days_from_now, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(ignore_permanently, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PlayerReport(
    realm_id:,
    character_id:,
    reason:,
    source:,
    text:,
    context_id:,
    days_from_now:,
    ignore_permanently:,
  ))
}
