//// A record inside a message body: one entry of the friendship list. This is a stub: the codec
//// writes nothing and reads nothing, so each test of the entry's layout fails until the schema
//// generates the real one.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}

/// The record's fields in wire order.
pub type FriendshipEntry {
  FriendshipEntry(
    friendship_id: Int,
    realm_id: Int,
    character_id: Int,
    note: String,
    friendship_type: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record _record: FriendshipEntry,
) -> Writer {
  writer
}

/// Reads the record from the stream, and the stream after it.
pub fn read(_reader: Reader) -> Result(#(FriendshipEntry, Reader), DecodeError) {
  Error(bit_stream.EndOfData)
}
