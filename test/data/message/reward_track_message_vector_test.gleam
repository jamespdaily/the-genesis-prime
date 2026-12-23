//// The two messages of a reward track milestone claim against the client's own code: the client's
//// claim 0x07CE and the server's restatement of a track 0x07D5. Expected values come from these
//// places.
//// - `opcode.0x7ce`: the client writes the RewardTrackRewards id in 14 bits and the choice index
////   in 32 bits: 46 bits, 6 bytes. The index is 0xFFFFFFFF for a reward with no choices, 0 for one
////   with a single choice, and the picked index otherwise (`opcode.0x7ce.answer`).
//// - `opcode.0x7d5`: the reader takes the track id in 14 bits, the points in 32, the claimed mask
////   in 32, a third 32-bit value (a child track's IsUnlocked reads it) and the active bit: 111
////   bits, 14 bytes.
//// Neither has a vector in the fact file or in a recording of this server (the `vector.opcode.*`
//// records name neither), so the bytes below are the widths of the client's code in its order
//// (`message_support.packed`), and a few bodies are written out byte by byte, so their bytes owe
//// nothing to the codec under test.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/reward_track_claim_request.{
  RewardTrackClaimRequest,
}
import genesis_prime/data/message/reward_track_progress.{RewardTrackProgress}
import gleam/list
import gleam/option
import simplifile
import support/message_support
import tools/message_generator
import tools/message_schema
import tools/owned_test

const largest_14_bit_value = 16_383

const largest_32_bit_value = 4_294_967_295

pub fn a_0x7ce_message_decodes_the_reward_id_and_the_choice_index_test() -> Nil {
  use <- owned_test.run(5000)
  // The widths of the client's writer in its order.
  message_support.assert_codec(
    name: "0x7ce with the choice 1",
    body: message_support.packed([#(14, 291), #(32, 1)]),
    value: RewardTrackClaimRequest(reward_id: 291, choice_index: 1),
    encode: reward_track_claim_request.encode,
    decode: reward_track_claim_request.decode,
  )
  // The index of a reward with no choices.
  message_support.assert_codec(
    name: "0x7ce with no choices",
    body: message_support.packed([#(14, 69), #(32, largest_32_bit_value)]),
    value: RewardTrackClaimRequest(
      reward_id: 69,
      choice_index: largest_32_bit_value,
    ),
    encode: reward_track_claim_request.encode,
    decode: reward_track_claim_request.decode,
  )
  // Written out byte by byte: the id 0x0123 in the low 14 bits (23 01), the index 1 from bit 14
  // (the 0x4000 bit of the second byte), so the bytes are 23 41 00 00 00 00.
  message_support.assert_codec(
    name: "0x7ce written byte by byte",
    body: <<0x23, 0x41, 0, 0, 0, 0>>,
    value: RewardTrackClaimRequest(reward_id: 0x0123, choice_index: 1),
    encode: reward_track_claim_request.encode,
    decode: reward_track_claim_request.decode,
  )
  // The id 69 and the index 0xFFFFFFFF: 45 c0 ff ff ff 3f (the index's low two bits fill the
  // top of the second byte, its other 30 bits the next four bytes).
  message_support.assert_codec(
    name: "0x7ce with the largest index, byte by byte",
    body: <<0x45, 0xC0, 0xFF, 0xFF, 0xFF, 0x3F>>,
    value: RewardTrackClaimRequest(
      reward_id: 69,
      choice_index: largest_32_bit_value,
    ),
    encode: reward_track_claim_request.encode,
    decode: reward_track_claim_request.decode,
  )
  // The widest values of both fields.
  message_support.assert_codec(
    name: "0x7ce at the widest values",
    body: message_support.packed([
      #(14, largest_14_bit_value),
      #(32, largest_32_bit_value),
    ]),
    value: RewardTrackClaimRequest(
      reward_id: largest_14_bit_value,
      choice_index: largest_32_bit_value,
    ),
    encode: reward_track_claim_request.encode,
    decode: reward_track_claim_request.decode,
  )
  // An id past 14 bits is refused by the writer.
  assert reward_track_claim_request.encode(RewardTrackClaimRequest(
      reward_id: largest_14_bit_value + 1,
      choice_index: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "reward_id",
      bits: 14,
      value: 16_384,
    ))
    as "a reward id of 15 bits does not fit the client's 14-bit field"
}

pub fn a_0x7d5_frame_carries_the_track_points_mask_and_active_bit_test() -> Nil {
  use <- owned_test.run(5000)
  // The widths of the client's reader in its order.
  message_support.assert_codec(
    name: "0x7d5 of the PvE track at its last milestone",
    body: message_support.packed([
      #(14, 5),
      #(32, 5000),
      #(32, 31),
      #(32, 0),
      #(1, 1),
    ]),
    value: RewardTrackProgress(
      reward_track_id: 5,
      points: 5000,
      claimed_milestones: 31,
      field_4: 0,
      active: 1,
    ),
    encode: reward_track_progress.encode,
    decode: reward_track_progress.decode,
  )
  // Written out byte by byte: the track 5 and the low bits of the points 5000 (0x1388 from bit
  // 14) give 05 00 e2 04, the mask 31 from bit 46 gives c0 07 00 00 00, the third value 0 and the
  // active bit 1 as the last bit (bit 110) give 00 00 00 00 00 40.
  message_support.assert_codec(
    name: "0x7d5 written byte by byte",
    body: <<
      0x05,
      0x00,
      0xE2,
      0x04,
      0x00,
      0xC0,
      0x07,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x40,
    >>,
    value: RewardTrackProgress(
      reward_track_id: 5,
      points: 5000,
      claimed_milestones: 31,
      field_4: 0,
      active: 1,
    ),
    encode: reward_track_progress.encode,
    decode: reward_track_progress.decode,
  )
  // The widest values, with the active bit clear.
  message_support.assert_codec(
    name: "0x7d5 at the widest values",
    body: message_support.packed([
      #(14, largest_14_bit_value),
      #(32, largest_32_bit_value),
      #(32, largest_32_bit_value),
      #(32, 0),
      #(1, 0),
    ]),
    value: RewardTrackProgress(
      reward_track_id: largest_14_bit_value,
      points: largest_32_bit_value,
      claimed_milestones: largest_32_bit_value,
      field_4: 0,
      active: 0,
    ),
    encode: reward_track_progress.encode,
    decode: reward_track_progress.decode,
  )
  // The third value is marked open with its question, never a silent 0: the schema's field
  // carries an `open` text, and the fields before and after it are traced.
  let assert Ok(text) = simplifile.read(message_generator.schema_path)
    as "the schema file reads"
  let assert Ok(schema) = message_schema.parse(text)
    as "the schema file is a schema"
  let assert Ok(message) =
    list.find(schema.messages, fn(message) { message.id == 0x07D5 })
    as "the schema holds 0x07D5"
  assert list.map(message.fields, fn(field) { field.name })
    == [
      "reward_track_id",
      "points",
      "claimed_milestones",
      "field_4",
      "active",
    ]
    as "the schema lists the client reader's fields in its order"
  let assert Ok(third) =
    list.find(message.fields, fn(field) { field.name == "field_4" })
  assert option.is_some(third.open)
    as "the third value is open with its question"
  assert third.named_by == option.None
    as "the third value is not traced, so it names no record"
}
