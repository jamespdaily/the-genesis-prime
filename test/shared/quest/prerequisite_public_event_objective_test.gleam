//// Prerequisite type 123 (`genesis_prime/shared/quest/prerequisite`): how many of a public
//// event objective are counted. Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.123`: case 0x7b of `0x1404a2100` calls slot 0x568
////   (`0x1404a09d0`) with the comparison, the value and the objectId. The count is the
////   objective's count while its event is active, else 0 (an objective the client does not
////   hold counts 0), and `ComparePrerequisiteValue` `0x1404a2090` compares it with the value:
////   1 equal, 2 not equal, 3 greater, 4 at least, 5 less, 6 at most, both unsigned 32-bit,
////   any other code false. The units are not read.
//// - The server holds no public event, so every objective counts 0 (a marked guess, the same
////   stand-in as types 117 and 118), and the public event manager exists in every session
////   (a marked guess, read from the client's start-up and not yet recorded). The rows:
////   Prerequisite 12836 (comparison 4, objective 952, value 1), 37856 and 37855 (comparison
////   3, objectives 4864 and 4865, value 0) and 24643 (flags 1: objective 565 equal to 2 or
////   to 4).

import genesis_prime/shared/quest/prerequisite.{Fails, Passes}
import gleam/int
import gleam/list
import gleam/option.{None}
import shared/quest/prerequisite_support
import tools/owned_test

fn caster() -> prerequisite.Subject {
  prerequisite_support.holding(held: [], second_unit: None)
}

fn check_each_subject(
  condition condition: #(Int, Int, Int, Int),
  expected expected: prerequisite.Verdict,
  why why: String,
) -> Nil {
  list.each(prerequisite_support.every_subject(), fn(builder) {
    let #(name, subject) = builder
    assert prerequisite_support.verdict(condition:, subject:) == expected
      as {
        "type 123 on "
        <> name
        <> ", comparison "
        <> int.to_string(condition.1)
        <> ", objective "
        <> int.to_string(condition.2)
        <> ", value "
        <> int.to_string(condition.3)
        <> ": "
        <> why
      }
  })
}

/// Each case: comparison, objectId, value, and whether it passes against a count of 0.
fn check_cases(
  cases cases: List(#(Int, Int, Int, prerequisite.Verdict)),
) -> Nil {
  list.each(cases, fn(case_) {
    let #(comparison, objective, value, expected) = case_
    check_each_subject(
      condition: #(123, comparison, objective, value),
      expected:,
      why: "the objective counts 0 against the value",
    )
  })
}

pub fn type_123_every_objective_counts_zero_for_equal_and_not_equal_test() -> Nil {
  use <- owned_test.run(5000)
  // 2620 and 952 are PublicEventObjective rows the table's conditions name, 4864 the
  // objective of Prerequisite 37856, 99999 an id no row holds: the lookup misses, which
  // counts 0 as well (`0x1404a09d0`).
  list.each([2620, 952, 4864, 99_999], fn(objective) {
    check_cases(cases: [
      #(1, objective, 0, Passes),
      #(1, objective, 1, Fails),
      #(2, objective, 0, Fails),
      #(2, objective, 1, Passes),
    ])
  })
}

pub fn type_123_at_least_fails_for_one_and_passes_for_zero_test() -> Nil {
  use <- owned_test.run(5000)
  // Prerequisite 12836: objective 952, comparison 4, value 1.
  check_cases(cases: [
    #(4, 952, 1, Fails),
    #(4, 952, 0, Passes),
    #(4, 2620, 2, Fails),
    #(4, 2622, 0, Passes),
  ])
}

pub fn type_123_greater_than_never_passes_test() -> Nil {
  use <- owned_test.run(5000)
  // Prerequisite 37856 (objective 4864) and 37855 (objective 4865): comparison 3, value 0.
  check_cases(cases: [
    #(3, 4864, 0, Fails),
    #(3, 4865, 0, Fails),
    #(3, 4865, 1, Fails),
  ])
}

pub fn type_123_less_than_and_at_most_pass_for_a_positive_value_test() -> Nil {
  use <- owned_test.run(5000)
  check_cases(cases: [
    #(5, 2620, 1, Passes),
    #(5, 2620, 0, Fails),
    #(6, 2620, 0, Passes),
    #(6, 2620, 1, Passes),
  ])
}

pub fn type_123_other_comparisons_are_false_test() -> Nil {
  use <- owned_test.run(5000)
  // The comparison function fails every code but 1 to 6 (`0x1404a2090`), whatever the value.
  list.each([0, 7, 8, 255], fn(comparison) {
    list.each([0, 1, 5], fn(value) {
      check_each_subject(
        condition: #(123, comparison, 2620, value),
        expected: Fails,
        why: "the client's comparison names no relation for this code",
      )
    })
  })
}

pub fn type_123_compares_unsigned_test() -> Nil {
  use <- owned_test.run(5000)
  // 0xFFFFFFFF read unsigned is above the count 0; read signed it is -1, below it, which
  // would invert comparisons 3 and 5 (and 4 and 6).
  list.each([0xFFFFFFFF, -1], fn(value) {
    check_cases(cases: [
      #(1, 2620, value, Fails),
      #(2, 2620, value, Passes),
      #(3, 2620, value, Fails),
      #(4, 2620, value, Fails),
      #(5, 2620, value, Passes),
      #(6, 2620, value, Passes),
    ])
  })
}

pub fn type_123_does_not_read_the_units_test() -> Nil {
  use <- owned_test.run(5000)
  // Every builder's subject and one that holds no unit and no checker give the count-0
  // answer to each comparison: the count does not come from a unit.
  let by_value = [
    #(0, [Passes, Fails, Fails, Passes, Fails, Passes, Fails]),
    #(1, [Fails, Passes, Fails, Fails, Passes, Passes, Fails]),
  ]
  list.each(by_value, fn(case_) {
    let #(value, verdicts) = case_
    list.each(list.zip([1, 2, 3, 4, 5, 6, 7], verdicts), fn(expected) {
      let #(comparison, verdict) = expected
      check_each_subject(
        condition: #(123, comparison, 2620, value),
        expected: verdict,
        why: "the units are not read, so no subject changes the answer",
      )
    })
  })
}

pub fn type_123_in_an_or_row_passes_when_any_condition_passes_test() -> Nil {
  use <- owned_test.run(5000)
  // Prerequisite 24643: flags 1 (OR), objective 565 equal to 2 or equal to 4; both fail.
  let row_24643 =
    prerequisite_support.row(id: 24_643, flags: 1, conditions: [
      #(123, 1, 565, 2),
      #(123, 1, 565, 4),
    ])
  assert prerequisite_support.check(row: row_24643, subject: caster()) == Fails
    as "an OR row of two failing conditions fails"
  let passing_beside_failing =
    prerequisite_support.row(id: 1, flags: 1, conditions: [
      #(123, 1, 565, 2),
      #(123, 4, 565, 0),
    ])
  assert prerequisite_support.check(
      row: passing_beside_failing,
      subject: caster(),
    )
    == Passes
    as "an OR row passes when one condition passes, a count of 0 being at least 0"
  let same_under_and =
    prerequisite_support.row(id: 1, flags: 0, conditions: [
      #(123, 1, 565, 2),
      #(123, 4, 565, 0),
    ])
  assert prerequisite_support.check(row: same_under_and, subject: caster())
    == Fails
    as "the same two conditions under AND fail: type 123 has no rule of its own"
}
