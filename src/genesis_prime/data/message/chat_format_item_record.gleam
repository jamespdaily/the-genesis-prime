//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a chat format of type 8, a link that
//// carries a full item record (ReadChatItemRecord 0x140085790); the client's
//// own text never makes one (0x140402720). Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's `0x140085ca0`
//// names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/chat_item_record.{type ChatItemRecord}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type ChatFormatItemRecord {
  ChatFormatItemRecord(start: Int, end: Int, item: ChatItemRecord)
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: ChatFormatItemRecord,
) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 8, 4)
  |> bit_stream.write_unsigned("start", record.start, 16)
  |> bit_stream.write_unsigned("end", record.end, 16)
  |> chat_item_record.write(record.item)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(ChatFormatItemRecord, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 4, 8))
  use #(start, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(end, reader) <- result.try(bit_stream.read_unsigned(reader, 16))
  use #(item, reader) <- result.try(chat_item_record.read(reader))
  Ok(#(ChatFormatItemRecord(start:, end:, item:), reader))
}
