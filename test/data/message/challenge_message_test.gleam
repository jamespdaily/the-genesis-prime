//// The five challenge messages (0x00C5, 0x00C6, 0x00C7, 0x00A9 and 0x00AA) against the client's own
//// readers and writers, and the fact records that name them. Expected values come from these places.
//// - `vector.opcode.0xc6.body`, `vector.opcode.0xc7.body`, `vector.opcode.0xa9.body` and
////   `vector.opcode.0xaa.body`: the client's reader of each message (0x14008ecb0, 0x1400aacb0 with
////   the record reader 0x1400aa930, 0x14007a220 and 0x14007a530) was run under the emulator on
////   these bytes and accepted the whole body. The emulator confirms widths and total bits, not
////   what each word means; the meaning of each field is the fact `challenge.record` and the
////   message's own.
//// - `opcode.0xc5`: the client's writer 0x14008a210 writes the challenge id in 14 bits, the choice
////   in 5 and the value in 32; the four senders write 1, 2, 14 and 15 and always 0 for the value.
////   The client has no reader of 0xC5, so the bytes below are the widths of its writer in order,
////   and owe nothing to the codec under test.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/challenge_choice.{ChallengeChoice}
import genesis_prime/data/message/challenge_event.{ChallengeEvent}
import genesis_prime/data/message/challenge_record.{ChallengeRecord}
import genesis_prime/data/message/challenge_records.{ChallengeRecords}
import genesis_prime/data/message/challenge_share_expired.{ChallengeShareExpired}
import genesis_prime/data/message/challenge_shared.{ChallengeShared}
import genesis_prime/data/message/reward_track_entry.{RewardTrackEntry}
import genesis_prime/data/message/reward_track_update.{RewardTrackUpdate}
import genesis_prime/data/message/reward_tracks_reload.{RewardTracksReload}
import gleam/int
import gleam/list
import support/message_support
import tools/owned_test

pub fn the_challenge_messages_match_the_clients_readers_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0xC6: challenge 4000, kind 9 (tier achieved), value 1 (the 0-based tier index).
  message_support.assert_vector(
    name: "vector.opcode.0xc6.body",
    body: <<0xa0, 0x4f, 0x0a, 0x00, 0x00, 0x00, 0x00>>,
    value: ChallengeEvent(challenge_id: 4000, kind: 9, value: 1),
    encode: challenge_event.encode,
    decode: challenge_event.decode,
  )
  // 0xC7: an empty list is a count of 0, and the client lists nothing for it.
  message_support.assert_vector(
    name: "vector.opcode.0xc7.body",
    body: <<0, 0, 0, 0>>,
    value: ChallengeRecords(records: []),
    encode: challenge_records.encode,
    decode: challenge_records.decode,
  )
  // 0xC7: one record whose nine words are 1 to 9, flags unlocked and active, six times 10 to 60
  // and the three tier goals 5, 10 and 15, in the order of the reader 0x1400aa930.
  message_support.assert_vector(
    name: "vector.opcode.0xc7.body",
    body: <<
      0x01, 0x00, 0x00, 0x00, 0xa0, 0x0f, 0x04, 0x00, 0x00, 0x00, 0x08, 0x00,
      0x00, 0x00, 0x0c, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x14, 0x00,
      0x00, 0x00, 0x18, 0x00, 0x00, 0x00, 0x1c, 0x00, 0x00, 0x00, 0x20, 0x00,
      0x00, 0x00, 0x24, 0x00, 0x00, 0x00, 0x8c, 0x02, 0x00, 0x00, 0x00, 0x05,
      0x00, 0x00, 0x80, 0x07, 0x00, 0x00, 0x00, 0x0a, 0x00, 0x00, 0x80, 0x0c,
      0x00, 0x00, 0x00, 0x0f, 0x00, 0x00, 0x40, 0x01, 0x00, 0x00, 0x80, 0x02,
      0x00, 0x00, 0xc0, 0x03, 0x00, 0x00, 0x00,
    >>,
    value: ChallengeRecords(records: [
      ChallengeRecord(
        challenge_id: 4000,
        challenge_type: 0,
        word_08: 1,
        word_0c: 2,
        word_10: 3,
        current_count: 4,
        tier_goal: 5,
        objective_percent: 6,
        tiers_achieved: 7,
        last_reward_tier: 8,
        completion_count: 9,
        unlocked: 1,
        active: 1,
        in_cooldown: 0,
        left_area: 0,
        active_remaining_ms: 10,
        active_duration_ms: 20,
        cooldown_remaining_ms: 30,
        cooldown_total_ms: 40,
        left_area_remaining_ms: 50,
        left_area_total_ms: 60,
        first_tier_goal: 5,
        second_tier_goal: 10,
        third_tier_goal: 15,
      ),
    ]),
    encode: challenge_records.encode,
    decode: challenge_records.decode,
  )
  // 0xA9: challenge 4000 and the 32-bit value 7.
  message_support.assert_vector(
    name: "vector.opcode.0xa9.body",
    body: <<0xa0, 0xcf, 0x01, 0x00, 0x00, 0x00>>,
    value: ChallengeShared(challenge_id: 4000, sharer_id: 7),
    encode: challenge_shared.encode,
    decode: challenge_shared.decode,
  )
  // 0xAA: challenge 4000.
  message_support.assert_vector(
    name: "vector.opcode.0xaa.body",
    body: <<0xa0, 0x0f>>,
    value: ChallengeShareExpired(challenge_id: 4000),
    encode: challenge_share_expired.encode,
    decode: challenge_share_expired.decode,
  )
  // 0xC5: the four choices the client's senders write, each with the value 0.
  list.each([1, 2, 14, 15], fn(choice) {
    message_support.assert_codec(
      name: "opcode.0xc5 choice " <> int.to_string(choice),
      body: message_support.packed([#(14, 4000), #(5, choice), #(32, 0)]),
      value: ChallengeChoice(challenge_id: 4000, choice:),
      encode: challenge_choice.encode,
      decode: challenge_choice.decode,
    )
  })
  assert challenge_choice.decode(
      message_support.packed([#(14, 4000), #(5, 1), #(32, 1)]),
    )
    == Error(bit_stream.UnexpectedValue("value", 1))
    as "opcode.0xc5: the client's senders write the value 0, so a 1 is not the client's message"
  // 0x7CD: one reward track entry, written as each entry of the reload 0x7D3 is, whose layout is
  // checked against the client's vector in contract_message_vector_test. The reload's body is a
  // 32-bit count and then its entries, so one entry's bytes follow the count.
  let entry =
    RewardTrackEntry(
      reward_track_id: 21,
      points: 100,
      claimed_milestones: 0,
      field_5: 0,
      reward_ids: [7, 8, 9],
      active: 1,
    )
  let assert Ok(<<_count:size(32), one:bits>>) =
    reward_tracks_reload.encode(RewardTracksReload(tracks: [entry]))
  assert reward_track_update.encode(RewardTrackUpdate(entry:)) == Ok(one)
    as "opcode.0x7cd: the body is one entry as opcode.0x7d3 writes each of its entries"
  assert reward_track_update.decode(one) == Ok(RewardTrackUpdate(entry:))
    as "opcode.0x7cd: the body reads back"
}
