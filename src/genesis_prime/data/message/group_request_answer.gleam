//// A stub: the type of `group_request_answer`, with a codec that fails every test of it until
//// the generated file takes its place.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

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

pub fn encode(message: GroupRequestAnswer) -> Result(BitArray, EncodeError) {
  let _ = message
  Ok(<<>>)
}

pub fn decode(body: BitArray) -> Result(GroupRequestAnswer, DecodeError) {
  let _ = body
  Error(bit_stream.EndOfData)
}
