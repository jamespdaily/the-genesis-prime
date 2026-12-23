//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one objective of a public event's end with
//// the status it ended with. Its fields are listed in `schema.toml` with the
//// client's evidence, and the fact file's `0x14007bb80` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import genesis_prime/data/message/public_event_objective_status.{
  type PublicEventObjectiveStatus,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type PublicEventObjectiveOutcome {
  PublicEventObjectiveOutcome(
    objective_id: Int,
    status: PublicEventObjectiveStatus,
  )
}

/// Writes the record's fields to the stream.
pub fn write(
  writer writer: Writer,
  record record: PublicEventObjectiveOutcome,
) -> Writer {
  writer
  |> bit_stream.write_unsigned("objective_id", record.objective_id, 15)
  |> bit_stream.write_unsigned(
    "status",
    public_event_objective_status.to_value(record.status),
    32,
  )
}

/// Reads the record from the stream, and the stream after it.
pub fn read(
  reader: Reader,
) -> Result(#(PublicEventObjectiveOutcome, Reader), DecodeError) {
  use #(objective_id, reader) <- result.try(bit_stream.read_unsigned(reader, 15))
  use #(status, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  let status = public_event_objective_status.from_value(status)
  Ok(#(PublicEventObjectiveOutcome(objective_id:, status:), reader))
}
