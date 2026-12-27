//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: a combat log entry of type 29: the unit
//// whose worn gear lost durability, and how much. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x247.durability_loss` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type CombatLogDurabilityLoss {
  CombatLogDurabilityLoss(
    caster_unit_id: Int,
    /// Open: Is nAmount the fraction of the most durability each item lost? No
    /// recording holds a type 29 entry; the server sends the fraction.
    /// Safe by `opcode.0x247.durability_loss`: the client's code gives this
    /// field no use the server needs, and that fact shows its value is safe.
    amount: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: CombatLogDurabilityLoss,
) -> Writer {
  writer
  |> bit_stream.write_constant("kind", 29, 6)
  |> bit_stream.write_unsigned("caster_unit_id", record.caster_unit_id, 32)
  |> bit_stream.write_float32_bits("amount", record.amount)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(CombatLogDurabilityLoss, Reader), DecodeError) {
  use reader <- result.try(bit_stream.read_constant(reader, "kind", 6, 29))
  use #(caster_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(amount, reader) <- result.try(bit_stream.read_float32_bits(reader))
  Ok(#(CombatLogDurabilityLoss(caster_unit_id:, amount:), reader))
}
