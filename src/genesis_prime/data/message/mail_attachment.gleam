//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one attachment of a mail as message 0x5A3
//// carries it: the item id and stack, the item's property inputs, and the five
//// stat multipliers and eight values of list B as raw bytes (a plain mail has
//// none). Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x5a3.attachment_properties` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type MailAttachment {
  MailAttachment(
    item_id: Int,
    stack_count: Int,
    /// Open: What is the attachment's second 32-bit value (record offset +8)?
    /// The reader stores it and the Lua builder 0x1406b33f0 does not name it. A
    /// plain mail has no attachment, so the server never writes it.
    field_3: Int,
    random_stat_word: Int,
    rune_slots: Int,
    rune_value: Int,
    category_id: Int,
    multipliers: BitArray,
    list_b: BitArray,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: MailAttachment) -> Writer {
  writer
  |> bit_stream.write_unsigned("item_id", record.item_id, 18)
  |> bit_stream.write_unsigned("stack_count", record.stack_count, 32)
  |> bit_stream.write_unsigned("field_3", record.field_3, 32)
  |> bit_stream.write_unsigned("random_stat_word", record.random_stat_word, 64)
  |> bit_stream.write_unsigned("rune_slots", record.rune_slots, 32)
  |> bit_stream.write_unsigned("rune_value", record.rune_value, 64)
  |> bit_stream.write_unsigned("category_id", record.category_id, 18)
  |> bit_stream.write_raw_bytes("multipliers", record.multipliers, 20)
  |> bit_stream.write_raw_bytes("list_b", record.list_b, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(MailAttachment, Reader), DecodeError) {
  use #(item_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(stack_count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(field_3, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(random_stat_word, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    64,
  ))
  use #(rune_slots, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(rune_value, reader) <- result.try(bit_stream.read_unsigned(reader, 64))
  use #(category_id, reader) <- result.try(bit_stream.read_unsigned(reader, 18))
  use #(multipliers, reader) <- result.try(bit_stream.read_raw_bytes(reader, 20))
  use #(list_b, reader) <- result.try(bit_stream.read_raw_bytes(reader, 32))
  Ok(#(
    MailAttachment(
      item_id:,
      stack_count:,
      field_3:,
      random_stat_word:,
      rune_slots:,
      rune_value:,
      category_id:,
      multipliers:,
      list_b:,
    ),
    reader,
  ))
}
