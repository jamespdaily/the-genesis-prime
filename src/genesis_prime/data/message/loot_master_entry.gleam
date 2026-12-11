//// Stub: replaced by the module the schema generates.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}

pub type LootMasterEntry {
  LootMasterEntry(realm_id: Int, character_id: Int)
}

pub fn write(writer writer: Writer, record _record: LootMasterEntry) -> Writer {
  writer
}

pub fn read(
  _reader: Reader,
) -> Result(#(LootMasterEntry, Reader), DecodeError) {
  Error(bit_stream.EndOfData)
}
