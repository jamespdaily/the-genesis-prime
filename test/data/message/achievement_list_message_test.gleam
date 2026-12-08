//// The server's message that gives the client the player's achievement entries, 0x00AE, against the
//// client's reader. Expected values come from these places.
//// - `opcode.0xae`, reader `0x14008c4d0` and entry reader `0x14008c450`: a count in 32 bits, then per
////   entry the Achievement id in 15 bits, word A in 32 bits (a counter's progress, or checklist bits 0
////   to 31), word B in 32 bits (checklist bits 32 to 63) and the completion time in 64 bits (a Windows
////   FILETIME; 0 means not complete), 143 bits an entry.
//// - No emulator vector exists for 0xAE (the fact file holds no `vector.opcode.0xae.body`). The
////   bodies below are packed by hand, field by field in the reader's order and widths
////   (`message_support.packed`), sharing no code with the codec under test.
//// - Whole tables: the client keeps an entry only for an id the Achievement table names
////   (`0x140643f00`), and the id is 15 bits wide, so every id the table holds must fit.

import genesis_prime/data/message/achievement_entry.{AchievementEntry}
import genesis_prime/data/message/achievement_list.{
  type AchievementList, AchievementList,
}
import genesis_prime/data/table/achievement
import gleam/int
import gleam/list
import gleam/result
import support/client_tables
import support/message_support
import tools/owned_test
import unitest

/// A completion time above 2^32, a FILETIME of late 2026 (100 ns ticks since 1601), so the rows
/// pin the width of the time at 64 bits.
const a_filetime_of_late_2026 = 134_410_736_000_000_000

/// The largest value the id's 15 bits hold.
const largest_15_bit_id = 32_767

/// The body of a list as the client's reader takes it: the count, then each entry's four fields.
fn body_of(entries: List(#(Int, Int, Int, Int))) -> BitArray {
  message_support.packed(
    list.flatten([
      [#(32, list.length(entries))],
      list.flat_map(entries, fn(entry) {
        let #(id, word_a, word_b, time) = entry
        [#(15, id), #(32, word_a), #(32, word_b), #(64, time)]
      }),
    ]),
  )
}

/// The list the same entries make.
fn list_of(entries: List(#(Int, Int, Int, Int))) -> AchievementList {
  AchievementList(
    entries: list.map(entries, fn(entry) {
      let #(achievement_id, word_a, word_b, completed_filetime) = entry
      AchievementEntry(achievement_id:, word_a:, word_b:, completed_filetime:)
    }),
  )
}

pub fn achievement_list_0xae_round_trips_test() -> Nil {
  use <- owned_test.run(10_000)
  assert achievement_list.message_id == 0x00AE
    as "opcode.0xae: message 0xae (174)"
  let rows = [
    #("an empty list is a count of 0 and no entry", []),
    #("one counter: id 342, progress 7 in word A, word B 0, not complete", [
      #(342, 7, 0, 0),
    ]),
    #(
      "one checklist with bit 31 of word B (checklist slot 63) and bits 0 and 2 of word A",
      [#(1059, 0b101, 0x80000000, 0)],
    ),
    #("one completed entry: the highest id of the table and a FILETIME", [
      #(7203, 1, 0, a_filetime_of_late_2026),
    ]),
    #("two entries in the order given, each its own four fields", [
      #(342, 7, 0, 0),
      #(1059, 0xFFFFFFFF, 0xFFFFFFFF, a_filetime_of_late_2026),
    ]),
  ]
  list.each(rows, fn(row) {
    let #(name, entries) = row
    message_support.assert_codec(
      name: "opcode.0xae: " <> name,
      body: body_of(entries),
      value: list_of(entries),
      encode: achievement_list.encode,
      decode: achievement_list.decode,
    )
  })
}

pub fn every_achievement_id_in_the_table_fits_15_bits_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let ids =
    list.map(achievement.all(client_tables.shared()), fn(row) { row.id })
  assert list.fold(ids, 0, int.max) == 7203
    as "the highest Achievement id of the client's table is 7203"
  assert list.all(ids, fn(id) { id >= 1 && id <= largest_15_bit_id })
    as "every id of the table is 1 to 32767, which the entry's 15 bits hold"
  // Every id goes through the codec as written, in one list (the cut bodies `assert_codec` tries
  // would be 88,000 decodes of up to 88,000 bytes, so the two directions are asserted here).
  let entries = list.map(ids, fn(id) { #(id, 0, 0, 0) })
  assert achievement_list.decode(body_of(entries)) == Ok(list_of(entries))
    as "opcode.0xae: the bytes of one entry of each id decode to those entries"
  assert achievement_list.encode(list_of(entries)) == Ok(body_of(entries))
    as "opcode.0xae: those entries encode back to the same bytes"
  assert result.is_error(
    achievement_list.encode(list_of([#(largest_15_bit_id + 1, 0, 0, 0)])),
  )
    as "an id of 16 bits is no entry: the client's reader takes 15"
}
