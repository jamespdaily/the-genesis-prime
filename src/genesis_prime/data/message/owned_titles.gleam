import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/owned_title_entry.{type OwnedTitleEntry}

pub type OwnedTitles {
  OwnedTitles(entries: List(OwnedTitleEntry))
}

pub fn encode(_message: OwnedTitles) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(OwnedTitles, DecodeError) {
  Error(bit_stream.EndOfData)
}
