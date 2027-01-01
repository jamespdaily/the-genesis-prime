//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0679 (soldier_event_next_wave), server to client: a Soldier
//// event's next wave: its index in the client's wave rows and whether it
//// brings a boss; whether retail also sent it for the first wave is open. Its
//// fields are listed in `schema.toml` with the client's evidence, and the fact
//// file's `opcode.0x679` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import gleam/result

/// The message's number.
pub const message_id = 0x0679

/// The body of message 0x0679, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type SoldierEventNextWave {
  SoldierEventNextWave(event_id: Int, wave_index: Int, boss: Int)
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: SoldierEventNextWave) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("event_id", message.event_id, 14)
  |> bit_stream.write_unsigned("wave_index", message.wave_index, 32)
  |> bit_stream.write_unsigned("boss", message.boss, 1)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(SoldierEventNextWave, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(event_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(wave_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(boss, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(SoldierEventNextWave(event_id:, wave_index:, boss:))
}
