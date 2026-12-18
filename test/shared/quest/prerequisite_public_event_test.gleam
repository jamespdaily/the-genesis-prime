//// Prerequisite type 117 (`genesis_prime/shared/quest/prerequisite`): a public event being
//// active. Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.117`: case 0x75 of `0x1404a2100` calls slot 0x538 with
////   the comparison and the objectId, and `0x1404a0540` asks the public event manager whether
////   the `PublicEvent` row of the objectId is active. Comparison 1 passes when it is active,
////   comparison 2 passes when it is not, any other comparison fails; the value and the
////   units are not read.
//// - The server holds no public event, so none is ever active (a marked guess, the same
////   stand-in as type 118): comparison 1 fails, comparison 2 passes. The rows: Prerequisite
////   7127 (comparison 2, object 49) and 39049 (comparison 1, object 822).

import genesis_prime/shared/quest/prerequisite.{Fails, Passes}
import gleam/int
import gleam/list
import gleam/option.{None}
import shared/quest/prerequisite_support
import tools/owned_test

/// Every subject the rule can be asked about, and one that holds no unit and no checker.
fn every_subject() -> List(#(String, prerequisite.Subject)) {
  [
    #(
      "a subject with no unit and no checker",
      prerequisite_support.holding(held: [], second_unit: None),
    ),
    ..prerequisite_support.every_builder()
  ]
}

fn check_each_subject(
  condition condition: #(Int, Int, Int, Int),
  expected expected: prerequisite.Verdict,
  why why: String,
) -> Nil {
  list.each(every_subject(), fn(builder) {
    let #(name, subject) = builder
    assert prerequisite_support.verdict(condition:, subject:) == expected
      as {
        "type 117 on "
        <> name
        <> ", comparison "
        <> int.to_string(condition.1)
        <> ", value "
        <> int.to_string(condition.3)
        <> ": "
        <> why
      }
  })
}

pub fn type_117_public_event_active_is_false_for_comparison_1_test() -> Nil {
  use <- owned_test.run(5000)
  check_each_subject(
    condition: #(117, 1, 822, 0),
    expected: Fails,
    why: "comparison 1 wants the event active and none is",
  )
}

pub fn type_117_public_event_active_is_true_for_comparison_2_test() -> Nil {
  use <- owned_test.run(5000)
  check_each_subject(
    condition: #(117, 2, 49, 0),
    expected: Passes,
    why: "comparison 2 wants the event not active and none is",
  )
}

pub fn type_117_other_comparisons_are_false_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0, 3, 4, 5, 6, 7], fn(comparison) {
    check_each_subject(
      condition: #(117, comparison, 49, 0),
      expected: Fails,
      why: "the client's slot passes only comparisons 1 and 2",
    )
  })
}

pub fn type_117_does_not_read_the_value_or_the_units_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0, 5], fn(value) {
    list.each(
      prerequisite_support.verdicts_by_comparison(satisfied: False),
      fn(case_) {
        let #(comparison, expected) = case_
        check_each_subject(
          condition: #(117, comparison, 49, value),
          expected:,
          why: "the value and the units do not change the answer",
        )
      },
    )
  })
}
