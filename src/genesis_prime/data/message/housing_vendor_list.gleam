//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0508 (housing_vendor_list), server to client: a vendor list of a
//// residence: a 32-bit count, the entries, then the 2-bit list kind; the
//// client keeps only kind 0, the plug list (opcode.0x508). Its fields are
//// listed in `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x508` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/housing_vendor_entry.{type HousingVendorEntry}
import gleam/result

/// The message's number.
pub const message_id = 0x0508

/// The body of message 0x0508, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type HousingVendorList {
  HousingVendorList(entries: List(HousingVendorEntry), kind: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: HousingVendorList) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array(
    "entries",
    message.entries,
    32,
    housing_vendor_entry.write,
  )
  |> bit_stream.write_unsigned("kind", message.kind, 8)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(HousingVendorList, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(entries, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    housing_vendor_entry.read,
  ))
  use #(kind, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(HousingVendorList(entries:, kind:))
}
