//// The server's message that gives the client the change of its achievement entries, 0x00AF, against
//// the client's reader. Expected values come from these places.
//// - `opcode.0xaf`, reader `0x14008c590`: one bit `remove`, a count in 32 bits, then per entry the
////   same four fields as an entry of 0xAE: the Achievement id in 15 bits, word A in 32 bits, word B in
////   32 bits and the completion time in 64 bits (a Windows FILETIME; 0 means not complete).
//// - No emulator vector exists for 0xAF (the fact file holds no `vector.opcode.0xaf.body`). The
////   bodies below are packed by hand, field by field in the reader's order and widths
////   (`message_support.packed`), sharing no code with the codec under test.

import genesis_prime/data/message/achievement_entry.{AchievementEntry}
import genesis_prime/data/message/achievement_update.{
  type AchievementUpdate, AchievementUpdate,
}
import gleam/list
import support/message_support
import tools/owned_test

/// A completion time above 2^32, a FILETIME of late 2026 (100 ns ticks since 1601), so the rows
/// pin the width of the time at 64 bits.
const a_filetime_of_late_2026 = 134_410_736_000_000_000

/// The body of an update as the client's reader takes it: the remove bit, the count, then each
/// entry's four fields.
fn body_of(remove: Int, entries: List(#(Int, Int, Int, Int))) -> BitArray {
  message_support.packed(
    list.flatten([
      [#(1, remove), #(32, list.length(entries))],
      list.flat_map(entries, fn(entry) {
        let #(id, word_a, word_b, time) = entry
        [#(15, id), #(32, word_a), #(32, word_b), #(64, time)]
      }),
    ]),
  )
}

/// The update the same remove bit and entries make.
fn update_of(
  remove: Int,
  entries: List(#(Int, Int, Int, Int)),
) -> AchievementUpdate {
  AchievementUpdate(
    remove:,
    entries: list.map(entries, fn(entry) {
      let #(achievement_id, word_a, word_b, completed_filetime) = entry
      AchievementEntry(achievement_id:, word_a:, word_b:, completed_filetime:)
    }),
  )
}

pub fn achievement_update_0xaf_round_trips_test() -> Nil {
  use <- owned_test.run(10_000)
  assert achievement_update.message_id == 0x00AF
    as "opcode.0xaf: message 0xaf (175)"
  let rows = [
    #("an empty list with remove 0 is the bit and a count of 0", 0, []),
    #("one entry: id 2353, bit 0 set in word A, not complete", 0, [
      #(2353, 1, 0, 0),
    ]),
    #("remove 1 with one entry", 1, [
      #(2353, 0b111, 0, a_filetime_of_late_2026),
    ]),
    #("two entries in the order given, each its own four fields", 0, [
      #(2353, 0b111, 0, a_filetime_of_late_2026),
      #(7203, 0xFFFFFFFF, 0x80000000, 0),
    ]),
    #("a completion time past 2^32 keeps all 64 bits", 0, [
      #(1059, 0, 0, a_filetime_of_late_2026),
    ]),
  ]
  list.each(rows, fn(row) {
    let #(name, remove, entries) = row
    message_support.assert_codec(
      name: "opcode.0xaf: " <> name,
      body: body_of(remove, entries),
      value: update_of(remove, entries),
      encode: achievement_update.encode,
      decode: achievement_update.decode,
    )
  })
}

pub fn achievement_update_0xaf_matches_a_hand_packed_body_test() -> Nil {
  use <- owned_test.run(10_000)
  // One entry of the update the quest turn-in sends: achievement 2353, the bits 0 and 1 of word A,
  // not complete. The bytes are written out here bit by bit and share nothing with the codec:
  // remove 0 (1 bit), count 1 (32 bits), id 2353 (15 bits), word A 3 (32 bits), word B 0 (32 bits),
  // time 0 (64 bits).
  let expected =
    message_support.packed([
      #(1, 0),
      #(32, 1),
      #(15, 2353),
      #(32, 3),
      #(32, 0),
      #(64, 0),
    ])
  let update = update_of(0, [#(2353, 3, 0, 0)])
  assert achievement_update.encode(update) == Ok(expected)
    as "opcode.0xaf: the update encodes to the reader's bits in its order and widths"
  assert achievement_update.decode(expected) == Ok(update)
    as "opcode.0xaf: the hand-packed bytes decode to the update"
  assert achievement_update.encode(update_of(1, [#(2353, 3, 0, 0)]))
    == Ok(
      message_support.packed([
        #(1, 1),
        #(32, 1),
        #(15, 2353),
        #(32, 3),
        #(32, 0),
        #(64, 0),
      ]),
    )
    as "opcode.0xaf: remove 1 is the first bit of the first byte"
}

pub fn achievement_update_codec_check_can_fail_test() -> Nil {
  use <- owned_test.run(10_000)
  let entries = [#(2353, 3, 0, a_filetime_of_late_2026)]
  let expected = body_of(0, entries)
  // The positive control: the codec's body is the expected body.
  assert achievement_update.encode(update_of(0, entries)) == Ok(expected)
    as "opcode.0xaf: the control: the codec's body for remove 0 is the expected body"
  // Both remove values are valid, so decoding the flipped body does not fail: the comparison with
  // the expected body is what detects it.
  let flipped = message_support.set_bits(body: expected, at: 0, width: 1, to: 1)
  assert flipped != expected
    as "the body with the remove bit flipped differs from the expected body"
  assert achievement_update.decode(flipped) == Ok(update_of(1, entries))
    as "the flipped body still decodes (remove 1 is valid), so only the comparison finds it"
  assert achievement_update.encode(update_of(1, entries)) != Ok(expected)
    as "the codec's body for remove 1 is not the expected body for remove 0"
}
