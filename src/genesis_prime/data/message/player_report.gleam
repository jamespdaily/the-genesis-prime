//// A placeholder for the codec `schema.toml` generates for this message: the type is
//// the real one and the functions refuse everything.
////
//// Message 0x06C5 (player_report), client to server: the client reports another player: the
//// reported character's identity, a reason, a source, a text, a context, the days from now of
//// the report's time and the bit that asks to ignore the player. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `opcode.0x6c5` names the
//// message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x06C5

/// The body of message 0x06C5, its fields in wire order.
pub type PlayerReport {
  PlayerReport(
    realm_id: Int,
    character_id: Int,
    reason: Int,
    source: Int,
    text: String,
    context_id: Int,
    days_from_now: Float,
    ignore_permanently: Int,
  )
}

/// The message's bytes: the codec is not written, so this refuses every message.
pub fn encode(message _message: PlayerReport) -> Result(BitArray, EncodeError) {
  Error(bit_stream.WrongByteCount(
    field: "player_report",
    expected: 0,
    actual: 0,
  ))
}

/// The message of a body: the codec is not written, so this refuses every body.
pub fn decode(body _body: BitArray) -> Result(PlayerReport, DecodeError) {
  Error(bit_stream.EndOfData)
}
