//// Prerequisite types 7 (`Achievement`, completed) and 201 (`Achievement object`, a checklist
//// bit) (`genesis_prime/shared/quest/prerequisite`): decided from the achievement entries the
//// character's client holds, which are the ones the server sent in 0x00AE and 0x00AF. Rows are
//// held in memory except where a test names a committed row. Expected values come from these
//// places:
//// - `0x14049f770` (`Prerequisite.prerequisiteTypeId.7`, case 7 of `0x1404a2100`): the measured
////   number is 1 when the entry of the Achievement id in objectId is held and its 64-bit
////   completion time (entry + 0x20) is not 0, else 0; comparison 1 passes when the measured
////   number equals the value, comparison 2 when it differs, any other comparison fails; the
////   manager is not checked for null.
//// - `0x14049f810` and `0x140642a00` (`Prerequisite.prerequisiteTypeId.201`, case 0xc9): the
////   value is a bit number, 0 to 31 in the entry's first word (entry + 0x14) and 32 to 63 in
////   its second (entry + 0x18); 64 and above asserts and reads 0; a manager that is null or an
////   entry that is not held reads 0; comparison 1 gives the masked bit, comparison 2 gives
////   whether the bit is 0, any other comparison gives 0.
//// - `0x1404a1ca0` (the caller): it tests the whole 32-bit answer for 0, so bit 31 set counts as
////   set.
//// - The 0x00AE list (`opcode.0xae`): the client's tree holds the entries the server sent and
////   nothing else, so an id it was not sent measures 0.
//// - The client's Prerequisite rows 2239 (`7 = 367, value 3`) and 22591 to 22594 (22591 nests
////   three rows, each `7, comparison 1, value 0` on three Achievement ids), copied as
////   `table_rows -- Prerequisite <id>` prints them.

import genesis_prime/shared/column_reading.{Reads}
import genesis_prime/shared/quest/prerequisite.{
  type Subject, Fails, NotRead, Passes,
}
import gleam/int
import gleam/list
import gleam/option.{None}
import shared/quest/prerequisite_support as support
import tools/owned_test

/// A completion FILETIME that is not 0.
const done = 133_800_000_000_000_000

/// An entry of Achievement 5421 with these words and completion time.
fn entry(
  word_a word_a: Int,
  word_b word_b: Int,
  time time: Int,
) -> #(Int, Int, Int, Int) {
  #(5421, word_a, word_b, time)
}

fn holding(entries entries: List(#(Int, Int, Int, Int))) -> Subject {
  support.holding(held: [], second_unit: None)
  |> support.with_achievements(entries:)
}

fn type_7(
  comparison comparison: Int,
  value value: Int,
  entries entries: List(#(Int, Int, Int, Int)),
) -> prerequisite.Verdict {
  support.verdict(
    condition: #(7, comparison, 5421, value),
    subject: holding(entries:),
  )
}

fn type_201(
  comparison comparison: Int,
  bit bit: Int,
  entries entries: List(#(Int, Int, Int, Int)),
) -> prerequisite.Verdict {
  support.verdict(
    condition: #(201, comparison, 5421, bit),
    subject: holding(entries:),
  )
}

pub fn type_7_complete_entry_is_done_test() -> Nil {
  use <- owned_test.run(5000)
  // Only the completion time is read: an entry with both words 0 and a time is done.
  let complete = [entry(word_a: 0, word_b: 0, time: done)]
  assert type_7(comparison: 1, value: 1, entries: complete) == Passes
    as "0x14049f770: a held entry with a completion time measures 1, equal to the value 1"
  assert type_7(comparison: 1, value: 0, entries: complete) == Fails
    as "and 1 is not equal to the value 0"
  assert type_7(comparison: 2, value: 0, entries: complete) == Passes
    as "comparison 2: 1 differs from 0"
  assert type_7(comparison: 2, value: 1, entries: complete) == Fails
    as "comparison 2: 1 does not differ from 1"
}

pub fn type_7_partial_entry_is_not_done_test() -> Nil {
  use <- owned_test.run(5000)
  // Both words full but no completion time: progress and checklist bits do not count.
  let partial = [entry(word_a: 4_294_967_295, word_b: 4_294_967_295, time: 0)]
  assert type_7(comparison: 1, value: 1, entries: partial) == Fails
    as "0x14049f770 reads only the completion time (entry + 0x20): 0 means not complete, whatever the words hold"
  assert type_7(comparison: 1, value: 0, entries: partial) == Passes
    as "so the entry measures 0, equal to the value 0"
  assert type_7(comparison: 2, value: 1, entries: partial) == Passes
    as "comparison 2: 0 differs from 1"
}

pub fn type_7_comparisons_test() -> Nil {
  use <- owned_test.run(5000)
  // Measured 1 for a complete entry, 0 for a partial one and for an entry not held. Each case:
  // comparison and value, then the verdicts for complete, partial and not held.
  let cases = [
    #(1, 0, [Fails, Passes, Passes]),
    #(1, 1, [Passes, Fails, Fails]),
    #(1, 2, [Fails, Fails, Fails]),
    #(2, 0, [Passes, Fails, Fails]),
    #(2, 1, [Fails, Passes, Passes]),
    #(2, 2, [Passes, Passes, Passes]),
  ]
  let states = [
    [entry(word_a: 0, word_b: 0, time: done)],
    [entry(word_a: 7, word_b: 0, time: 0)],
    [],
  ]
  list.each(cases, fn(case_) {
    let #(comparison, value, expected) = case_
    list.each(list.zip(states, expected), fn(state_and_verdict) {
      let #(entries, verdict) = state_and_verdict
      assert type_7(comparison:, value:, entries:) == verdict
        as {
          "type 7, comparison "
          <> int.to_string(comparison)
          <> ", value "
          <> int.to_string(value)
          <> " against "
          <> string_of(entries:)
        }
    })
  })
  // Any other comparison is false whatever is measured.
  list.each([0, 3, 4, 5, 6, 7, 255], fn(comparison) {
    list.each([0, 1], fn(value) {
      list.each(states, fn(entries) {
        assert type_7(comparison:, value:, entries:) == Fails
          as {
            "0x1404a2100: type 7 with comparison "
            <> int.to_string(comparison)
            <> " is false"
          }
      })
    })
  })
}

fn string_of(entries entries: List(#(Int, Int, Int, Int))) -> String {
  case entries {
    [] -> "an entry not held"
    [#(_, _, _, 0)] -> "an entry not complete"
    _ -> "a complete entry"
  }
}

pub fn type_7_value_3_never_matches_test() -> Nil {
  use <- owned_test.run(5000)
  // Prerequisite 2239 is `7, comparison 1, objectId 367, value 3`: the measured number is 0 or
  // 1, so it never equals 3, whatever the character holds.
  let row = support.fixture_row(row: 2239)
  let states = [
    [#(367, 0, 0, done)],
    [#(367, 9, 9, 0)],
    [],
  ]
  list.each(states, fn(entries) {
    assert prerequisite.check(
        prerequisite: row,
        subject: support.with_achievements(
          subject: support.holding(held: [], second_unit: None),
          entries:,
        ),
      )
      == Fails
      as "Prerequisite 2239 compares the measured 0 or 1 with 3 under comparison 1: it never passes"
  })
  assert support.verdict(
      condition: #(7, 2, 367, 3),
      subject: holding(entries: []),
    )
    == Passes
    as "comparison 2 on the value 3 differs from every measured number"
}

pub fn type_7_unsent_id_measures_0_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's tree holds only what 0x00AE and 0x00AF sent; the entry of Achievement 1151 is
  // not among them (it may have no Achievement row, or be a guild one), whatever else is held.
  let subject = holding(entries: [#(5421, 0, 0, done), #(1172, 0, 0, done)])
  assert support.verdict(condition: #(7, 1, 1151, 0), subject:) == Passes
    as "an id never sent measures 0, equal to the value 0"
  assert support.verdict(condition: #(7, 1, 1151, 1), subject:) == Fails
    as "and is not complete"
  assert support.verdict(condition: #(7, 1, 5421, 1), subject:) == Passes
    as "an entry held for another id changes nothing"
}

/// The words with only this bit of the checklist set, as the entry holds them.
fn only_bit(bit bit: Int) -> #(Int, Int) {
  case bit {
    0 -> #(1, 0)
    1 -> #(2, 0)
    11 -> #(2048, 0)
    30 -> #(1_073_741_824, 0)
    31 -> #(2_147_483_648, 0)
    32 -> #(0, 1)
    33 -> #(0, 2)
    43 -> #(0, 2048)
    62 -> #(0, 1_073_741_824)
    63 -> #(0, 2_147_483_648)
    _ -> panic as "a bit the test does not list"
  }
}

const listed_bits = [0, 1, 11, 30, 31, 32, 33, 43, 62, 63]

pub fn type_201_reads_word_a_and_word_b_bits_test() -> Nil {
  use <- owned_test.run(5000)
  // `0x140642a00`: bits 0 to 31 are the first word's, 32 to 63 the second's. Each entry holds one
  // bit and no completion time: only that bit reads set, and the completion time is not read.
  list.each(listed_bits, fn(set) {
    let #(word_a, word_b) = only_bit(bit: set)
    let entries = [entry(word_a:, word_b:, time: 0)]
    list.each(listed_bits, fn(asked) {
      let expected = case asked == set {
        True -> Passes
        False -> Fails
      }
      assert type_201(comparison: 1, bit: asked, entries:) == expected
        as {
          "bit "
          <> int.to_string(set)
          <> " is set: asking bit "
          <> int.to_string(asked)
          <> " under comparison 1"
        }
    })
  })
  // Bit 31 is the sign of the first word: 0x1404a1ca0 tests the whole answer, so it counts.
  assert type_201(comparison: 1, bit: 31, entries: [
      entry(word_a: 2_147_483_648, word_b: 0, time: 0),
    ])
    == Passes
    as "a set bit 31 is set"
  // A complete entry with no bit set reads clear.
  assert type_201(comparison: 1, bit: 0, entries: [
      entry(word_a: 0, word_b: 0, time: done),
    ])
    == Fails
    as "a completion time sets no checklist bit"
}

pub fn type_201_bit_64_is_clear_test() -> Nil {
  use <- owned_test.run(5000)
  // Bit numbers from 64 up are asserted by the client and read 0, even where both words are full.
  let full = [entry(word_a: 4_294_967_295, word_b: 4_294_967_295, time: done)]
  list.each([64, 65, 100, 255], fn(bit) {
    assert type_201(comparison: 1, bit:, entries: full) == Fails
      as {
        "bit " <> int.to_string(bit) <> " is outside the two words and reads 0"
      }
    assert type_201(comparison: 2, bit:, entries: full) == Passes
      as {
        "bit " <> int.to_string(bit) <> " reads 0, which comparison 2 accepts"
      }
  })
}

pub fn type_201_other_comparisons_fail_test() -> Nil {
  use <- owned_test.run(5000)
  // Comparisons other than 1 and 2 give 0 at `0x14049f810`, whether the bit is set or not.
  let set = [entry(word_a: 1, word_b: 0, time: 0)]
  let clear = [entry(word_a: 0, word_b: 0, time: 0)]
  list.each([0, 3, 4, 5, 6, 7, 255], fn(comparison) {
    assert type_201(comparison:, bit: 0, entries: set) == Fails
      as {
        "type 201, comparison "
        <> int.to_string(comparison)
        <> ", bit set: false"
      }
    assert type_201(comparison:, bit: 0, entries: clear) == Fails
      as {
        "type 201, comparison "
        <> int.to_string(comparison)
        <> ", bit clear: false"
      }
  })
  assert type_201(comparison: 2, bit: 0, entries: set) == Fails
    as "comparison 2 gives whether the bit is 0: a set bit fails"
  assert type_201(comparison: 2, bit: 0, entries: clear) == Passes
    as "and a clear bit passes"
}

pub fn type_201_missing_entry_is_clear_test() -> Nil {
  use <- owned_test.run(5000)
  // `0x140642a00`: an entry that is not held reads 0, so every bit is clear.
  list.each([0, 11, 31, 32, 63], fn(bit) {
    assert type_201(comparison: 1, bit:, entries: []) == Fails
      as { "bit " <> int.to_string(bit) <> " of an entry not held is clear" }
    assert type_201(comparison: 2, bit:, entries: []) == Passes
      as {
        "bit "
        <> int.to_string(bit)
        <> " of an entry not held is clear, which comparison 2 accepts"
      }
  })
  let elsewhere = [#(1172, 4_294_967_295, 4_294_967_295, done)]
  assert type_201(comparison: 1, bit: 0, entries: elsewhere) == Fails
    as "an entry held for another id does not set a bit of this one"
}

pub fn without_a_view_types_7_and_201_are_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  // A subject with no checker, or a checker holding no copy of the entries, is a check the
  // server cannot decide: the creature's side and a world entry hold no list.
  let none = support.holding(held: [], second_unit: None)
  let checker_without_list =
    support.checked_by(subject: none, items: [], book: [], world_difficulty: 0)
  let with_empty_view = holding(entries: [])
  assert support.verdict(condition: #(7, 1, 5421, 0), subject: with_empty_view)
    == Passes
    as "a view that holds nothing decides: nothing complete is held"
  assert support.verdict(
      condition: #(201, 2, 5421, 0),
      subject: with_empty_view,
    )
    == Passes
    as "and bit 0 reads clear"
  list.each([none, checker_without_list], fn(subject) {
    assert support.verdict(condition: #(7, 1, 5421, 0), subject:)
      == NotRead(prerequisite_type: 7)
      as "with no view the client would decide type 7 and the server cannot"
    assert support.verdict(condition: #(201, 2, 5421, 0), subject:)
      == NotRead(prerequisite_type: 201)
      as "with no view the client would decide type 201 and the server cannot"
  })
}

pub fn nested_row_22591_decides_from_the_view_test() -> Nil {
  use <- owned_test.run(5000)
  // Row 22591 nests 22592, 22593 and 22594, each three conditions "type 7, comparison 1, value
  // 0": none of the nine Achievements is complete.
  let row = support.fixture_row(row: 22_591)
  let verdict = fn(entries) {
    prerequisite.check(
      prerequisite: row,
      subject: support.with_achievements(
        subject: support.holding(held: [], second_unit: None),
        entries:,
      ),
    )
  }
  assert verdict([]) == Passes
    as "nothing held: every Achievement of the nine measures 0, so every nested row holds"
  assert verdict([#(1151, 0, 0, done)]) == Fails
    as "one of the nine complete, in the first nested row, fails the whole row"
  assert verdict([#(3545, 0, 0, done)]) == Fails
    as "one in the last nested row fails it too"
  assert verdict([#(1151, 12, 12, 0), #(3544, 1, 0, 0)]) == Passes
    as "an entry in progress is not complete, so it does not fail the row"
  assert verdict([#(5421, 0, 0, done)]) == Passes
    as "an Achievement outside the nine changes nothing"
}

pub fn types_7_and_201_read_as_reads_test() -> Nil {
  use <- owned_test.run(5000)
  [7, 201]
  |> list.each(fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    assert prerequisite.is_read(type_id:)
      as { label <> " is decoded by the server" }
    assert prerequisite.prerequisite_type_reading(prerequisite_type: type_id)
      == Reads
      as { label <> " is decoded, so no question is open" }
  })
  // A row of the type is read whole: it names no type the server does not read.
  assert prerequisite.unread_types(
      prerequisite: support.single(id: 1, condition: #(7, 1, 5421, 1)),
    )
    == []
    as "a row of type 7 holds no type the server does not read"
  assert prerequisite.unread_types(
      prerequisite: support.single(id: 1, condition: #(201, 1, 5421, 1)),
    )
    == []
    as "a row of type 201 holds no type the server does not read"
}

pub fn a_check_on_the_unit_side_cannot_decide_types_7_201_and_273_test() -> Nil {
  use <- owned_test.run(5000)
  // The unit holds none of the character's achievement entries and none of its account's
  // entitlement counts, so a gate of any of these types is one its side cannot decide, for a
  // spell's gate and for a press, though the server decodes all three.
  [#(7, 1, 5421, 1), #(201, 1, 5421, 1), #(273, 1, 75, 1)]
  |> list.each(fn(condition) {
    let #(type_id, _, _, _) = condition
    let label = "type " <> int.to_string(type_id)
    let row = support.single(id: 1, condition:)
    assert prerequisite.unit_unread_types(prerequisite: row) == [type_id]
      as { label <> " is not decided on the unit side" }
    assert prerequisite.press_unread_types(prerequisite: row) == [type_id]
      as { label <> " is not decided for a press" }
  })
}
