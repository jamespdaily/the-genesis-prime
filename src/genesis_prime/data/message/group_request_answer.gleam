//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0453 (group_request_answer), client to server: the client answers
//// a request to join its group (message 0x424): the 64-bit value the request
//// carried, a bit that is 1 to accept and 0 to decline, the requester's name
//// and a trailing bit the request handler sets to 1. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x453` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0453

/// The body of message 0x0453, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type GroupRequestAnswer {
  GroupRequestAnswer(
    request_token: Int,
    accepted: Int,
    requester_name: String,
    /// Open: What does the trailing bit mean? The request handler sets it to 1
    /// when it keeps the request, and both senders write it back as it was
    /// kept.
    answers_request: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: GroupRequestAnswer) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("request_token", message.request_token, 64)
  |> bit_stream.write_unsigned("accepted", message.accepted, 1)
  |> bit_stream.write_wide_text("requester_name", message.requester_name)
  |> bit_stream.write_unsigned("answers_request", message.answers_request, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(GroupRequestAnswer, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(request_token, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(accepted, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(requester_name, reader) <- result.try(bit_stream.read_wide_text(reader))
  use #(answers_request, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    1,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(GroupRequestAnswer(
    request_token:,
    accepted:,
    requester_name:,
    answers_request:,
  ))
}
