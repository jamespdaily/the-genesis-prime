//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x05A8 (mail_item_result), server to client: the result of taking
//// one attached item: the mail id, the result (a GameLib.CodeEnumGenericError
//// number when it is not 0) and the position; on 0 the client removes the
//// attachment at that position and moves the later ones down by one. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x5a8` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x05A8

/// The body of message 0x05A8, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type MailItemResult {
  MailItemResult(mail_id: Int, result: Int, position: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: MailItemResult) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("mail_id", message.mail_id, 64)
  |> bit_stream.write_unsigned("result", message.result, 8)
  |> bit_stream.write_unsigned("position", message.position, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(MailItemResult, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(mail_id, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(result, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(position, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(MailItemResult(mail_id:, result:, position:))
}
