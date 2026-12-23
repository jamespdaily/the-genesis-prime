//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x0112 (public_event_join), server to client: the client takes part
//// in a public event: the event as it stands, with each objective, the places
//// it is shown at and the rewards on offer. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `opcode.0x112` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/public_event_objective_update.{
  type PublicEventObjectiveUpdate,
}
import gleam/result

/// The message's number.
pub const message_id = 0x0112

/// The body of message 0x0112, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PublicEventJoin {
  PublicEventJoin(
    event_id: Int,
    team_id: Int,
    elapsed_ms: Int,
    busy: Int,
    objectives: List(PublicEventObjectiveUpdate),
    world_location_ids: List(Int),
    reward_type: Int,
    bronze_threshold: Int,
    silver_threshold: Int,
    gold_threshold: Int,
    world_socket_id: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PublicEventJoin) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("event_id", message.event_id, 14)
  |> bit_stream.write_unsigned("team_id", message.team_id, 14)
  |> bit_stream.write_unsigned("elapsed_ms", message.elapsed_ms, 32)
  |> bit_stream.write_unsigned("busy", message.busy, 1)
  |> bit_stream.write_array(
    "objectives",
    message.objectives,
    32,
    public_event_objective_update.write,
  )
  |> bit_stream.write_unsigned_array(
    "world_location_ids",
    message.world_location_ids,
    32,
    32,
  )
  |> bit_stream.write_unsigned("reward_type", message.reward_type, 32)
  |> bit_stream.write_unsigned("bronze_threshold", message.bronze_threshold, 32)
  |> bit_stream.write_unsigned("silver_threshold", message.silver_threshold, 32)
  |> bit_stream.write_unsigned("gold_threshold", message.gold_threshold, 32)
  |> bit_stream.write_unsigned("world_socket_id", message.world_socket_id, 14)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PublicEventJoin, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(event_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(team_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(elapsed_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(busy, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(objectives, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    public_event_objective_update.read,
  ))
  use #(world_location_ids, reader) <- result.try(
    bit_stream.read_unsigned_array(reader, 32, 32),
  )
  use #(reward_type, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(bronze_threshold, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(silver_threshold, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(gold_threshold, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(world_socket_id, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    14,
  ))
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PublicEventJoin(
    event_id:,
    team_id:,
    elapsed_ms:,
    busy:,
    objectives:,
    world_location_ids:,
    reward_type:,
    bronze_threshold:,
    silver_threshold:,
    gold_threshold:,
    world_socket_id:,
  ))
}
