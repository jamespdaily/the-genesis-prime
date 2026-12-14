//// The reward rotation 0x07CA (server to client) and its request 0x07CC (client to server)
//// against the client's own readers. Expected values come from these places.
//// - `opcode.0x7ca` (reader `0x1400a1e20`): a count in 32 bits, then per entry the entry id in
////   32 bits, the RewardRotationContent id in 14, the days as a float in 32, the list kind in 8
////   and the row id in 32. `vector.opcode.0x7ca.body` holds 34 bytes that decode to two entries.
//// - `opcode.0x7cc` (message 1996): one content type in 32 bits, 0 to 6; the client sends all
////   seven when the MatchMaker window opens. The committed recording
////   `2026-12-03-select-gear-session` holds 14 such requests of 4 bytes each (7 at sequence 132
////   and 7 at 194, connection 27).
//// - A float's bits are written by hand from the IEEE 754 single layout, so they owe nothing to
////   the codec under test: 1.0 is 0x3F800000, 0.5 is 0x3F000000, 1.5 is 0x3FC00000, 0.25 is
////   0x3E800000 and 0.0416667 is 0x3D2AAAB4.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/reward_rotation.{RewardRotation}
import genesis_prime/data/message/reward_rotation_entry.{
  type RewardRotationEntry, RewardRotationEntry,
}
import genesis_prime/data/message/reward_rotation_request.{RewardRotationRequest}
import gleam/int
import gleam/list
import support/message_support
import tools/owned_test

const one_day = 0x3F800000

const half_a_day = 0x3F000000

const one_and_a_half_days = 0x3FC00000

const quarter_of_a_day = 0x3E800000

const one_twenty_fourth_of_a_day = 0x3D2AAAB4

pub fn message_0x7ca_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  assert reward_rotation.message_id == 0x07CA as "opcode.0x7ca: message 1994"
  message_support.assert_vector(
    name: "vector.opcode.0x7ca.body",
    body: <<
      0x02, 0x00, 0x00, 0x00, 0xe9, 0x03, 0x00, 0x00, 0x29, 0x00, 0x00, 0x00,
      0xf0, 0x8f, 0x40, 0x01, 0x00, 0x00, 0x80, 0xf4, 0x01, 0x00, 0x40, 0x03,
      0x00, 0x00, 0x00, 0xe8, 0x33, 0xc0, 0x00, 0x00, 0x00, 0x00,
    >>,
    value: RewardRotation(entries: [
      RewardRotationEntry(
        entry_id: 1001,
        content_id: 41,
        days: one_and_a_half_days,
        kind: 2,
        row_id: 5,
      ),
      RewardRotationEntry(
        entry_id: 2002,
        content_id: 13,
        days: quarter_of_a_day,
        kind: 3,
        row_id: 12,
      ),
    ]),
    encode: reward_rotation.encode,
    decode: reward_rotation.decode,
  )
}

/// The bytes of a 0x07CA body as the client's reader takes it: each entry's fields at the
/// widths of `opcode.0x7ca`.
fn body_of(entries: List(#(Int, Int, Int, Int, Int))) -> BitArray {
  message_support.counted(
    count_bits: 32,
    entries: list.map(entries, fn(entry) {
      let #(entry_id, content_id, days, kind, row_id) = entry
      [
        #(32, entry_id),
        #(14, content_id),
        #(32, days),
        #(8, kind),
        #(32, row_id),
      ]
    }),
  )
}

fn entry_of(entry: #(Int, Int, Int, Int, Int)) -> RewardRotationEntry {
  let #(entry_id, content_id, days, kind, row_id) = entry
  RewardRotationEntry(entry_id:, content_id:, days:, kind:, row_id:)
}

pub fn a_rotation_entry_carries_each_field_at_its_width_and_a_value_too_wide_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [
    #("count 0: opcode.0x7ca (a count of 32 bits, no entry after it)", []),
    #(
      "content id 16383, the largest of 14 bits: opcode.0x7ca (the id is read in 14 bits)",
      [#(7, 16_383, one_day, 2, 5)],
    ),
    #("entry id 0: opcode.0x7ca (the id is read in 32 bits)", [
      #(0, 41, one_day, 2, 5),
    ]),
    #("entry id 4294967295, the largest of 32 bits: opcode.0x7ca", [
      #(0xFFFF_FFFF, 41, one_day, 2, 5),
    ]),
    #("kind 1: opcode.0x7ca (a RewardRotationItem row)", [
      #(7, 41, one_day, 1, 5),
    ]),
    #("kind 2: opcode.0x7ca (a RewardRotationEssence row)", [
      #(7, 41, one_day, 2, 5),
    ]),
    #("kind 3: opcode.0x7ca (a RewardRotationModifier row)", [
      #(7, 41, one_day, 3, 5),
    ]),
    #(
      "kind 255, the largest of 8 bits: opcode.0x7ca (the client skips a kind it does not file)",
      [#(7, 41, one_day, 255, 5)],
    ),
    #("row id 24, the last RewardRotationEssence row: opcode.0x7ca", [
      #(7, 41, one_day, 2, 24),
    ]),
    #("days 1.0: opcode.0x7ca.expiry (the end is the time now plus the days)", [
      #(7, 41, one_day, 2, 5),
    ]),
    #("days 0.5: opcode.0x7ca.expiry", [#(7, 41, half_a_day, 2, 5)]),
    #("days 0.0416667, one hour of a day: opcode.0x7ca.expiry", [
      #(7, 41, one_twenty_fourth_of_a_day, 2, 5),
    ]),
    #(
      "four entries in order, one for each content 41 to 44: the client files each under its own content",
      [
        #(9, 41, one_day, 2, 5),
        #(9, 42, one_day, 2, 5),
        #(9, 43, one_day, 2, 5),
        #(9, 44, one_day, 2, 5),
      ],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, entries) = row
    message_support.assert_codec(
      name:,
      body: body_of(entries),
      value: RewardRotation(entries: list.map(entries, entry_of)),
      encode: reward_rotation.encode,
      decode: reward_rotation.decode,
    )
  })
  assert reward_rotation.encode(
      RewardRotation(entries: [entry_of(#(7, 16_384, one_day, 2, 5))]),
    )
    == Error(bit_stream.ValueDoesNotFit(
      field: "content_id",
      bits: 14,
      value: 16_384,
    ))
    as "opcode.0x7ca: a content id of 16384 needs 15 bits, and the client reads 14"
}

pub fn a_rotation_request_reads_one_content_type_below_seven_test() -> Nil {
  use <- owned_test.run(10_000)
  assert reward_rotation_request.message_id == 0x07CC
    as "opcode.0x7cc: message 1996"
  list.each([0, 1, 2, 3, 4, 5, 6], fn(content_type) {
    message_support.assert_codec(
      name: "opcode.0x7cc: type "
        <> int.to_string(content_type)
        <> ", one of the seven the window sends, in 32 bits",
      body: <<content_type:size(32)-little>>,
      value: RewardRotationRequest(content_type:),
      encode: reward_rotation_request.encode,
      decode: reward_rotation_request.decode,
    )
  })
  list.each([7, 8, 0xFFFF_FFFF], fn(content_type) {
    assert reward_rotation_request.decode(<<content_type:size(32)-little>>)
      == Error(bit_stream.UnexpectedValue(
        field: "content_type",
        value: content_type,
      ))
      as "opcode.0x7cc: the client sends 0 to 6 only, so a larger type is refused by the reader"
    assert reward_rotation_request.encode(RewardRotationRequest(content_type:))
      == Error(bit_stream.ValueAtOrAboveLimit(
        field: "content_type",
        limit: 7,
        value: content_type,
      ))
      as "the encoder refuses the same values"
  })
  assert reward_rotation_request.decode(<<1, 0, 0>>)
    == Error(bit_stream.EndOfData)
    as "a 3-byte body ends inside the 32-bit type"
}
