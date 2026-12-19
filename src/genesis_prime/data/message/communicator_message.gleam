//// Placeholder for message 0x0757 (communicator_message), server to client, until the
//// schema entry and the generated codec replace it: its encode and decode refuse every
//// value.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}

/// The message's number.
pub const message_id = 0x0757

/// A CommunicatorMessages row and the bit that asks the client to check the row's
/// conditions.
pub type CommunicatorMessage {
  CommunicatorMessage(row_id: Int, check: Int)
}

pub fn encode(message: CommunicatorMessage) -> Result(BitArray, EncodeError) {
  Error(bit_stream.ValueDoesNotFit("row_id", 0, message.row_id))
}

pub fn decode(_body: BitArray) -> Result(CommunicatorMessage, DecodeError) {
  Error(bit_stream.EndOfData)
}
