//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Message 0x00D6 (public_event_end), server to client: a public event the
//// client takes part in ends: why, the stats, each objective's last status and
//// the reward earned. Its fields are listed in `schema.toml` with the client's
//// evidence, and the fact file's `opcode.0xd6` names the message.

import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/public_event_objective_outcome.{
  type PublicEventObjectiveOutcome,
}
import genesis_prime/data/message/public_event_participant_stats.{
  type PublicEventParticipantStats,
}
import genesis_prime/data/message/public_event_stats.{type PublicEventStats}
import genesis_prime/data/message/public_event_team_stats.{
  type PublicEventTeamStats,
}
import gleam/result

/// The message's number.
pub const message_id = 0x00D6

/// The body of message 0x00D6, its fields in wire order. A field named
/// `field_N` is the Nth of the body: its own doc names the fact that shows its
/// value is safe, and one with no such doc has no use the client's code shows.
pub type PublicEventEnd {
  PublicEventEnd(
    event_id: Int,
    /// Open: Which number does the client read as each way an event ends? The
    /// reason names are not proved; the leave reasons of 0x113 fit
    /// (opcode.0xd6).
    end_reason: Int,
    elapsed_ms: Int,
    own_stats: PublicEventStats,
    teams: List(PublicEventTeamStats),
    participants: List(PublicEventParticipantStats),
    objectives: List(PublicEventObjectiveOutcome),
    reward_tier: Int,
    reward_type: Int,
    bronze_threshold: Int,
    silver_threshold: Int,
    gold_threshold: Int,
  )
}

/// The message as the bytes of its body, or the first field that cannot be
/// written.
pub fn encode(message: PublicEventEnd) -> Result(BitArray, EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_unsigned("event_id", message.event_id, 14)
  |> bit_stream.write_unsigned("end_reason", message.end_reason, 32)
  |> bit_stream.write_unsigned("elapsed_ms", message.elapsed_ms, 32)
  |> public_event_stats.write(message.own_stats)
  |> bit_stream.write_array(
    "teams",
    message.teams,
    32,
    public_event_team_stats.write,
  )
  |> bit_stream.write_array(
    "participants",
    message.participants,
    32,
    public_event_participant_stats.write,
  )
  |> bit_stream.write_array(
    "objectives",
    message.objectives,
    32,
    public_event_objective_outcome.write,
  )
  |> bit_stream.write_unsigned("reward_tier", message.reward_tier, 32)
  |> bit_stream.write_unsigned("reward_type", message.reward_type, 32)
  |> bit_stream.write_unsigned("bronze_threshold", message.bronze_threshold, 32)
  |> bit_stream.write_unsigned("silver_threshold", message.silver_threshold, 32)
  |> bit_stream.write_unsigned("gold_threshold", message.gold_threshold, 32)
  |> bit_stream.finish
}

/// The message read from the bytes of a body, or why they are not one.
pub fn decode(body: BitArray) -> Result(PublicEventEnd, DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(event_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(end_reason, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(elapsed_ms, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(own_stats, reader) <- result.try(public_event_stats.read(reader))
  use #(teams, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    public_event_team_stats.read,
  ))
  use #(participants, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    public_event_participant_stats.read,
  ))
  use #(objectives, reader) <- result.try(bit_stream.read_array(
    reader,
    32,
    public_event_objective_outcome.read,
  ))
  use #(reward_tier, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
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
  use Nil <- result.try(bit_stream.finish_reading(reader))
  Ok(PublicEventEnd(
    event_id:,
    end_reason:,
    elapsed_ms:,
    own_stats:,
    teams:,
    participants:,
    objectives:,
    reward_tier:,
    reward_type:,
    bronze_threshold:,
    silver_threshold:,
    gold_threshold:,
  ))
}
