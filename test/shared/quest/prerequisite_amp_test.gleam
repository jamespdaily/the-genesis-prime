//// Prerequisite type 231 (`genesis_prime/shared/quest/prerequisite`): whether the AMP of an
//// EldanAugmentation row is already unlocked. Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.231` (`0x14049d7b0`, slot 0x1a0 of the prerequisite class):
////   the first unit must be the player; the objectId is searched in the player's list of
////   unlocked AMP ids; comparison 1 passes when it is found, comparison 2 when it is not, any
////   other comparison fails, and a unit that is not the player fails. The value and the type
////   words are not read.
//// - The server never sends an unlocked AMP (`unlocked_amps` is empty in the only message it
////   builds), so the client's list is empty and no AMP is ever found: a marked guess.
//// - Prerequisite 28321 (`table_rows -- Prerequisite 28321`): one condition, type 231,
////   comparison 2, objectId 30 (EldanAugmentation 30), value 0; it is the CasterCast of
////   Spell4 51515.

import genesis_prime/data/gap
import genesis_prime/shared/column_reading.{Reads}
import genesis_prime/shared/quest/prerequisite.{
  type Verdict, Fails, NonPlayer, NotRead, OtherPlayer, Passes, TheChecker,
  UnknownUnit,
}
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/string
import qcheck
import shared/quest/prerequisite_support
import tools/owned_test
import unitest

pub fn type_231_is_in_the_read_list_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  assert prerequisite.is_read(type_id: 231)
    as "the server decides type 231, as the client's check does"
  assert prerequisite.prerequisite_type_reading(prerequisite_type: 231) == Reads
    as "type 231 is decoded, so it reads and leaves no question open"
  let entries =
    list.filter(prerequisite.gaps(), fn(entry) {
      let gap.Entry(missing:, ..) = entry
      string.contains(missing, "type 231")
    })
  let assert [gap.Entry(area:, missing:)] = entries
    as "one entry names type 231"
  assert area == "Prerequisites"
  list.each(
    [
      #("the server grants no AMP", "it names what the server does not do"),
      #("empty", "it says the client's list is empty"),
      #("slot 0x1a0", "it names the open point about a subclass override"),
    ],
    fn(word) {
      let #(text, why) = word
      assert string.contains(missing, text) as why
    },
  )
  list.each(["now", "yet", "no longer", "used to", "so far", "still"], fn(word) {
    assert !list.contains(string.split(string.lowercase(missing), " "), word)
      as "the sentence states the gap with no word of time"
  })
  assert !string.contains(missing, "#") as "the sentence names no issue"
}

pub fn an_amp_condition_reads_the_clients_unlocked_list_test() -> Nil {
  use <- owned_test.run(5000)
  let creature = NonPlayer(creature2_id: 73_334)
  // Each case: first unit, comparison, the verdict, and why.
  let cases = [
    #(
      TheChecker,
      1,
      Fails,
      "comparison 1 asks for an unlocked AMP, and none is",
    ),
    #(TheChecker, 2, Passes, "comparison 2 passes when the AMP is not unlocked"),
    #(TheChecker, 0, Fails, "comparison 0 is neither 1 nor 2"),
    #(TheChecker, 3, Fails, "comparison 3 is neither 1 nor 2"),
    #(TheChecker, 4, Fails, "comparison 4 is neither 1 nor 2"),
    #(TheChecker, 5, Fails, "comparison 5 is neither 1 nor 2"),
    #(TheChecker, 6, Fails, "comparison 6 is neither 1 nor 2"),
    #(OtherPlayer, 1, Fails, "a player's list is empty as well"),
    #(OtherPlayer, 2, Passes, "a player's list is empty as well"),
    #(OtherPlayer, 3, Fails, "comparison 3 is neither 1 nor 2"),
    #(creature, 1, Fails, "a unit that is no player fails"),
    #(
      creature,
      2,
      Fails,
      "a unit that is no player fails whatever the comparison",
    ),
    #(
      UnknownUnit,
      1,
      NotRead(prerequisite_type: 231),
      "its unit type is unknown",
    ),
    #(
      UnknownUnit,
      2,
      NotRead(prerequisite_type: 231),
      "its unit type is unknown",
    ),
  ]
  list.each(cases, fn(case_) {
    let #(unit, comparison, expected, reason) = case_
    // The list is not the checker's: an item, a spell and a difficulty with the AMP's number
    // change nothing, and neither does the value or the AMP asked for.
    let subjects = [
      prerequisite_support.holding(held: [], second_unit: None),
      prerequisite_support.holding(held: [], second_unit: None)
        |> prerequisite_support.checked_by(
          items: [#(30, 0)],
          book: [30],
          world_difficulty: 30,
        ),
    ]
    list.each(subjects, fn(subject) {
      list.each([#(30, 0), #(13, 7), #(936, 100)], fn(asked) {
        assert verdict_of(
            subject: prerequisite_support.of_unit(subject:, unit:),
            comparison:,
            object_id: asked.0,
            value: asked.1,
          )
          == expected
          as {
            reason
            <> " (objectId "
            <> int.to_string(asked.0)
            <> ", value "
            <> int.to_string(asked.1)
            <> ")"
          }
      })
    })
  })
}

pub fn comparisons_1_and_2_are_opposite_for_any_amp_test() -> Nil {
  use <- owned_test.run(30_000)
  qcheck.given(
    qcheck.tuple3(
      qcheck.bounded_int(from: 0, to: 2000),
      qcheck.bounded_int(from: 0, to: 1000),
      qcheck.bounded_int(from: 3, to: 12),
    ),
    fn(drawn) {
      let #(object_id, value, other) = drawn
      list.each([TheChecker, OtherPlayer], fn(unit) {
        let subject =
          prerequisite_support.of_unit(
            subject: prerequisite_support.holding(held: [], second_unit: None),
            unit:,
          )
        let found = verdict_of(subject:, comparison: 1, object_id:, value:)
        let not_found = verdict_of(subject:, comparison: 2, object_id:, value:)
        assert found != not_found
          as "comparison 1 and comparison 2 give opposite verdicts"
        assert [found, not_found] == [Fails, Passes]
          as "the list is empty, so no AMP is found"
        assert verdict_of(subject:, comparison: other, object_id:, value:)
          == Fails
          as "any other comparison fails"
      })
    },
  )
}

pub fn an_amp_row_loads_without_an_unread_type_test() -> Nil {
  use <- owned_test.run(5000)
  let row_28321 =
    prerequisite_support.prerequisite_of(
      row: prerequisite_support.row(id: 28_321, flags: 0, conditions: [
        #(231, 2, 30, 0),
      ]),
    )
  assert prerequisite.unread_types(prerequisite: row_28321) == []
    as "Prerequisite 28321 holds no condition the server leaves unread"
  assert prerequisite.check(
      prerequisite: row_28321,
      subject: prerequisite_support.empty_handed_caster(),
    )
    == Passes
    as "comparison 2 on AMP 30 passes for a character whose list is empty"
}

pub fn an_amp_row_with_another_unread_type_stays_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  let unread = prerequisite_support.unread_type()
  let rows = fn(comparison) {
    prerequisite_support.prerequisite_of(
      row: prerequisite_support.row(id: 1, flags: 0, conditions: [
        #(231, comparison, 30, 0),
        #(unread, 1, 0, 0),
      ]),
    )
  }
  assert prerequisite.unread_types(prerequisite: rows(2)) == [unread]
    as "type 231 is read, so only the other type is unread"
  assert prerequisite.check(
      prerequisite: rows(2),
      subject: prerequisite_support.empty_handed_caster(),
    )
    == NotRead(unread)
    as "the AMP condition passes, and the other type gives no verdict"
  assert prerequisite.check(
      prerequisite: rows(1),
      subject: prerequisite_support.empty_handed_caster(),
    )
    == Fails
    as "comparison 1 fails, which decides before the unread type"
}

fn verdict_of(
  subject subject: prerequisite.Subject,
  comparison comparison: Int,
  object_id object_id: Int,
  value value: Int,
) -> Verdict {
  prerequisite_support.verdict(
    condition: #(231, comparison, object_id, value),
    subject:,
  )
}
