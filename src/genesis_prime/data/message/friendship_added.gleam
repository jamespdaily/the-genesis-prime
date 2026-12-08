import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/friendship_entry.{type FriendshipEntry}

pub type FriendshipAdded {
  FriendshipAdded(entry: FriendshipEntry)
}

pub fn encode(_message: FriendshipAdded) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(FriendshipAdded, DecodeError) {
  Error(bit_stream.EndOfData)
}
