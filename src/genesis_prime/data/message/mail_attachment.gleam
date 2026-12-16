//// A placeholder for the codec `schema.toml` generates for this record: the type is
//// the real one and the functions refuse everything.
////
//// A record inside a message body: one attachment of a mail as message 0x5A3
//// carries it: the item id and stack, the item's property inputs, and the five
//// stat multipliers and eight values of list B as raw bytes (a plain mail has
//// none). Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x5a3.attachment_properties` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}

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

/// The record's write: the codec is not written, so this writes nothing.
pub fn write(writer writer: Writer, record _record: MailAttachment) -> Writer {
  writer
}

/// The record's read: the codec is not written, so this refuses every stream.
pub fn read(_reader: Reader) -> Result(#(MailAttachment, Reader), DecodeError) {
  Error(bit_stream.EndOfData)
}
