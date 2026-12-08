import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}

pub type OwnedTitleEntry {
  OwnedTitleEntry(
    title_id: Int,
    revoked: Int,
    scheduled: Int,
    remaining_time: Int,
  )
}

pub fn write(writer writer: Writer, record _record: OwnedTitleEntry) -> Writer {
  writer
}

pub fn read(
  _reader: Reader,
) -> Result(#(OwnedTitleEntry, Reader), DecodeError) {
  Error(bit_stream.EndOfData)
}
