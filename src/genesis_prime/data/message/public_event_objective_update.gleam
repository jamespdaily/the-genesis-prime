//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one objective of a public event as it
//// stands: its state block, the time since it opened and where it is shown.
//// Its fields are listed in `schema.toml` with the client's evidence, and the
//// fact file's `0x14007b490` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus,
}
import genesis_prime/data/message/public_event_socket.{type PublicEventSocket}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type PublicEventObjectiveUpdate {
  PublicEventObjectiveUpdate(
    objective_id: Int,
    status: PublicEventObjectiveStatus,
    count: Int,
    dynamic_required: Int,
    ratio: Int,
    resource_pool: Int,
    value: Int,
    busy: Int,
    elapsed_ms: Int,
    notification_mode: Int,
    world_location_ids: List(Int),
    sockets: List(PublicEventSocket),
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: PublicEventObjectiveUpdate,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("objective_id", record.objective_id, 15)
  |> bit_stream.write_unsigned(
    "status",
    public_event_objective_status.to_value(record.status),
    32,
  )
  |> bit_stream.write_unsigned("count", record.count, 32)
  |> bit_stream.write_unsigned("dynamic_required", record.dynamic_required, 32)
  |> bit_stream.write_float32_bits("ratio", record.ratio)
  |> bit_stream.write_unsigned("resource_pool", record.resource_pool, 32)
  |> bit_stream.write_constant("value_kind", 0, 3)
  |> bit_stream.write_unsigned("value", record.value, 8)
  |> bit_stream.write_unsigned("busy", record.busy, 1)
  |> bit_stream.write_unsigned("elapsed_ms", record.elapsed_ms, 32)
  |> bit_stream.write_unsigned(
    "notification_mode",
    record.notification_mode,
    32,
  )
  |> bit_stream.write_unsigned_array(
    "world_location_ids",
    record.world_location_ids,
    32,
    32,
  )
  |> bit_stream.write_array(
    "sockets",
    record.sockets,
    32,
    public_event_socket.write,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(PublicEventObjectiveUpdate, Reader), DecodeError) {
  use #(objective_id, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(status, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let status = public_event_objective_status.from_value(status)
  use #(count, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(dynamic_required, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(ratio, reader) <- result.try(bit_stream.read_float32_bits(reader))
  use #(resource_pool, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use reader <- result.try(bit_stream.read_constant(reader, "value_kind", 3, 0))
  use #(value, reader) <- result.try(bit_stream.read_unsigned(reader, 8))
  use #(busy, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(elapsed_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(notification_mode, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(world_location_ids, reader) <- result.try(
    bit_stream.read_unsigned_array(reader, 32, 32),
  )
  use #(sockets, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    public_event_socket.read,
  ))
  Ok(#(
    PublicEventObjectiveUpdate(
      objective_id:,
      status:,
      count:,
      dynamic_required:,
      ratio:,
      resource_pool:,
      value:,
      busy:,
      elapsed_ms:,
      notification_mode:,
      world_location_ids:,
      sockets:,
    ),
    reader,
  ))
}
