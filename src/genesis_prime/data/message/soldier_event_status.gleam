//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x067B (soldier_event_status), server to client: a Soldier event's
//// whole state, which replaces what the client held; a holdout lists no unit
//// and both floats are 0; which wave index retail sent in the first delay is
//// open. Its fields are listed in `schema.toml` with the client's evidence,
//// and the fact file's `opcode.0x67b.fields` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/soldier_event_mode.{type SoldierEventMode}
import genesis_prime/data/message/soldier_event_unit.{type SoldierEventUnit}
import gleam/result

/// The message's number.
pub const message_id = 0x067B

/// The body of message 0x067B, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type SoldierEventStatus {
  SoldierEventStatus(
    event_id: Int,
    units: List(SoldierEventUnit),
    event_unit_id: Int,
    boss: Int,
    mode: SoldierEventMode,
    stage_ms: Int,
    wave_index: Int,
    defend_health_max: Int,
    auxiliary_health_max: Int,
    since_start_ms: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: SoldierEventStatus) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("event_id", message.event_id, 14)
  |> bit_stream.write_array(
    "units",
    message.units,
    32,
    soldier_event_unit.write,
  )
  |> bit_stream.write_unsigned("event_unit_id", message.event_unit_id, 32)
  |> bit_stream.write_unsigned("boss", message.boss, 1)
  |> bit_stream.write_unsigned(
    "mode",
    soldier_event_mode.to_value(message.mode),
    32,
  )
  |> bit_stream.write_unsigned("stage_ms", message.stage_ms, 32)
  |> bit_stream.write_unsigned("wave_index", message.wave_index, 32)
  |> bit_stream.write_float32_bits(
    "defend_health_max",
    message.defend_health_max,
  )
  |> bit_stream.write_float32_bits(
    "auxiliary_health_max",
    message.auxiliary_health_max,
  )
  |> bit_stream.write_unsigned("since_start_ms", message.since_start_ms, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(SoldierEventStatus, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(event_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(units, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    soldier_event_unit.read,
  ))
  use #(event_unit_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(boss, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(mode, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let mode = soldier_event_mode.from_value(mode)
  use #(stage_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(wave_index, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(defend_health_max, reader) <- result.try(bit_stream.read_float32_bits(
    reader,
  ))
  use #(auxiliary_health_max, reader) <- result.try(
    bit_stream.read_float32_bits(reader),
  )
  use #(since_start_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(SoldierEventStatus(
    event_id:,
    units:,
    event_unit_id:,
    boss:,
    mode:,
    stage_ms:,
    wave_index:,
    defend_health_max:,
    auxiliary_health_max:,
    since_start_ms:,
  ))
}
