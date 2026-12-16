//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A record inside a message body: one challenge of the 0x00C7 list, as the
//// record reader 0x1400aa930 reads it: the id, the type, nine 32-bit words,
//// four 1-bit flags (unlocked, active, in cooldown, left area), six 32-bit
//// times, and the three tier goals as 12 bytes. Its fields are listed in
//// `schema.toml` with the client's evidence, and the fact file's
//// `challenge.record` names the record.

import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}
import gleam/result

/// The record's fields in wire order. A field named `field_N` is the Nth of the
/// record: its own doc names the fact that shows its value is safe, and one
/// with no such doc has no use the client's code shows.
pub type ChallengeRecord {
  ChallengeRecord(
    challenge_id: Int,
    challenge_type: Int,
    /// Open: What does the record's word at offset 0x08 hold? The client stores
    /// it and no function of the saved C reads it, so the server sends 0.
    word_08: Int,
    /// Open: What does the record's word at offset 0x0c hold? The client stores
    /// it and no function of the saved C reads it, so the server sends 0.
    word_0c: Int,
    /// Open: What does the record's word at offset 0x10 hold? The client stores
    /// it and no function of the saved C reads it, so the server sends 0.
    word_10: Int,
    current_count: Int,
    tier_goal: Int,
    objective_percent: Int,
    tiers_achieved: Int,
    last_reward_tier: Int,
    completion_count: Int,
    unlocked: Int,
    active: Int,
    in_cooldown: Int,
    left_area: Int,
    active_remaining_ms: Int,
    active_duration_ms: Int,
    cooldown_remaining_ms: Int,
    /// Open: What does the record's word at offset 0x48 hold? The client stores
    /// it and no reader of the saved C uses it, so the server sends 0.
    cooldown_total_ms: Int,
    left_area_remaining_ms: Int,
    /// Open: What does the record's word at offset 0x50 hold? The client stores
    /// it and no reader of the saved C uses it, so the server sends 0.
    left_area_total_ms: Int,
    first_tier_goal: Int,
    second_tier_goal: Int,
    third_tier_goal: Int,
  )
}

/// Writes the record's fields to the stream.
pub fn write(writer writer: Writer, record record: ChallengeRecord) -> Writer {
  writer
  |> bit_stream.write_unsigned("challenge_id", record.challenge_id, 14)
  |> bit_stream.write_unsigned("challenge_type", record.challenge_type, 4)
  |> bit_stream.write_unsigned("word_08", record.word_08, 32)
  |> bit_stream.write_unsigned("word_0c", record.word_0c, 32)
  |> bit_stream.write_unsigned("word_10", record.word_10, 32)
  |> bit_stream.write_unsigned("current_count", record.current_count, 32)
  |> bit_stream.write_unsigned("tier_goal", record.tier_goal, 32)
  |> bit_stream.write_unsigned(
    "objective_percent",
    record.objective_percent,
    32,
  )
  |> bit_stream.write_unsigned("tiers_achieved", record.tiers_achieved, 32)
  |> bit_stream.write_unsigned("last_reward_tier", record.last_reward_tier, 32)
  |> bit_stream.write_unsigned("completion_count", record.completion_count, 32)
  |> bit_stream.write_unsigned("unlocked", record.unlocked, 1)
  |> bit_stream.write_unsigned("active", record.active, 1)
  |> bit_stream.write_unsigned("in_cooldown", record.in_cooldown, 1)
  |> bit_stream.write_unsigned("left_area", record.left_area, 1)
  |> bit_stream.write_unsigned(
    "active_remaining_ms",
    record.active_remaining_ms,
    32,
  )
  |> bit_stream.write_unsigned(
    "active_duration_ms",
    record.active_duration_ms,
    32,
  )
  |> bit_stream.write_unsigned(
    "cooldown_remaining_ms",
    record.cooldown_remaining_ms,
    32,
  )
  |> bit_stream.write_unsigned(
    "cooldown_total_ms",
    record.cooldown_total_ms,
    32,
  )
  |> bit_stream.write_unsigned(
    "left_area_remaining_ms",
    record.left_area_remaining_ms,
    32,
  )
  |> bit_stream.write_unsigned(
    "left_area_total_ms",
    record.left_area_total_ms,
    32,
  )
  |> bit_stream.write_unsigned("first_tier_goal", record.first_tier_goal, 32)
  |> bit_stream.write_unsigned("second_tier_goal", record.second_tier_goal, 32)
  |> bit_stream.write_unsigned("third_tier_goal", record.third_tier_goal, 32)
}

/// Reads the record from the stream, and the stream after it.
pub fn read(reader: Reader) -> Result(#(ChallengeRecord, Reader), DecodeError) {
  use #(challenge_id, reader) <- result.try(bit_stream.read_unsigned(reader, 14))
  use #(challenge_type, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    4,
  ))
  use #(word_08, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(word_0c, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(word_10, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(current_count, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(tier_goal, reader) <- result.try(bit_stream.read_unsigned(reader, 32))
  use #(objective_percent, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(tiers_achieved, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(last_reward_tier, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(completion_count, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(unlocked, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(active, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(in_cooldown, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(left_area, reader) <- result.try(bit_stream.read_unsigned(reader, 1))
  use #(active_remaining_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(active_duration_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(cooldown_remaining_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(cooldown_total_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(left_area_remaining_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(left_area_total_ms, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(first_tier_goal, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(second_tier_goal, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  use #(third_tier_goal, reader) <- result.try(bit_stream.read_unsigned(
    reader,
    32,
  ))
  Ok(#(
    ChallengeRecord(
      challenge_id:,
      challenge_type:,
      word_08:,
      word_0c:,
      word_10:,
      current_count:,
      tier_goal:,
      objective_percent:,
      tiers_achieved:,
      last_reward_tier:,
      completion_count:,
      unlocked:,
      active:,
      in_cooldown:,
      left_area:,
      active_remaining_ms:,
      active_duration_ms:,
      cooldown_remaining_ms:,
      cooldown_total_ms:,
      left_area_remaining_ms:,
      left_area_total_ms:,
      first_tier_goal:,
      second_tier_goal:,
      third_tier_goal:,
    ),
    reader,
  ))
}
