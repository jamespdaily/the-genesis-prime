//// Prerequisite type 227 (`genesis_prime/shared/quest/prerequisite`): whether the player holds
//// the AMP of an EldanAugmentation row in the active action set. Expected values come from
//// these places:
//// - `Prerequisite.prerequisiteTypeId.227` (evaluator `0x14049d760` into `0x1403cdf50`,
////   EvaluatePrerequisiteCondition `0x1404a2100` case 0xe3): the first unit must be the player;
////   the objectId is searched in the active set's AMP list; comparison 1 passes when it is
////   found, comparison 2 when it is not, any other comparison fails, and a unit that is not
////   the player fails. The value and the type words are not read.
//// - Prerequisite 24735 (`table_rows -- Prerequisite 24735`): one condition, type 227,
////   comparison 1, objectId 937 (EldanAugmentation 937); it gates SpellLevel 1159, a
////   Stalker's level 16 ability.
//// - The server reads a check with no copy of the AMPs, or a first unit it cannot name, as
////   not read, as it does for the other conditions of a unit (214, 221): its own choice.

import genesis_prime/shared/column_reading.{Reads}
import genesis_prime/shared/quest/prerequisite.{
  Fails, NonPlayer, NotRead, OtherPlayer, Passes, TheChecker, UnknownUnit,
}
import gleam/list
import gleam/option.{None}
import shared/quest/prerequisite_support
import tools/owned_test

/// The AMP of Prerequisite 24735 and one the checks hold in no list.
const asked_amp = 937

const other_amp = 938

/// The verdict of a type 227 condition for a subject of this first unit that holds these AMPs.
fn verdict_of(
  comparison comparison: Int,
  unit unit: prerequisite.FirstUnit,
  held held: List(Int),
) -> prerequisite.Verdict {
  prerequisite_support.verdict(
    condition: #(227, comparison, asked_amp, 0),
    subject: prerequisite_support.of_unit(
      subject: prerequisite_support.amped(
        subject: prerequisite_support.holding(held: [], second_unit: None),
        amps: held,
      ),
      unit:,
    ),
  )
}

pub fn type_227_passes_when_the_amp_is_in_the_held_list_test() -> Nil {
  use <- owned_test.run(5000)
  assert prerequisite.is_read(type_id: 227)
    as "the server decides type 227, as the client's check does"
  assert prerequisite.prerequisite_type_reading(prerequisite_type: 227) == Reads
    as "type 227 is decoded, so it reads and leaves no question open"
  assert verdict_of(comparison: 1, unit: TheChecker, held: [asked_amp])
    == Passes
    as "comparison 1 passes when the AMP is the only one held"
  assert verdict_of(comparison: 1, unit: TheChecker, held: [
      other_amp,
      asked_amp,
      7,
    ])
    == Passes
    as "comparison 1 passes when the AMP is among others"
  assert verdict_of(comparison: 1, unit: TheChecker, held: []) == Fails
    as "comparison 1 fails when no AMP is held"
  assert verdict_of(comparison: 1, unit: TheChecker, held: [other_amp]) == Fails
    as "comparison 1 fails when only another AMP is held"
  let row_24735 =
    prerequisite_support.prerequisite_of(
      row: prerequisite_support.row(id: 24_735, flags: 0, conditions: [
        #(227, 1, asked_amp, 0),
      ]),
    )
  assert prerequisite.unread_types(prerequisite: row_24735) == []
    as "Prerequisite 24735 holds no condition the server leaves unread"
}

pub fn type_227_comparison_2_passes_only_when_the_amp_is_not_held_test() -> Nil {
  use <- owned_test.run(5000)
  assert verdict_of(comparison: 2, unit: TheChecker, held: []) == Passes
    as "comparison 2 passes when no AMP is held"
  assert verdict_of(comparison: 2, unit: TheChecker, held: [other_amp])
    == Passes
    as "comparison 2 passes when only another AMP is held"
  assert verdict_of(comparison: 2, unit: TheChecker, held: [asked_amp]) == Fails
    as "comparison 2 fails when the AMP is held"
}

pub fn type_227_with_any_other_comparison_fails_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0, 3, 4, 5, 6, 12], fn(comparison) {
    list.each([[], [asked_amp], [other_amp]], fn(held) {
      assert verdict_of(comparison:, unit: TheChecker, held:) == Fails
        as "a comparison other than 1 and 2 fails whether or not the AMP is held"
    })
  })
}

pub fn type_227_fails_for_a_first_unit_that_is_not_the_player_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([OtherPlayer, NonPlayer(creature2_id: 73_334)], fn(unit) {
    list.each([1, 2], fn(comparison) {
      assert verdict_of(comparison:, unit:, held: [asked_amp]) == Fails
        as "a unit that is not the player fails, whatever the comparison"
      assert verdict_of(comparison:, unit:, held: []) == Fails
        as "and whatever the list holds"
    })
  })
  assert verdict_of(comparison: 1, unit: UnknownUnit, held: [asked_amp])
    == NotRead(prerequisite_type: 227)
    as "a unit the check cannot name is not read"
}

pub fn type_227_is_not_read_when_the_checker_has_no_amp_copy_test() -> Nil {
  use <- owned_test.run(5000)
  let no_copy =
    prerequisite_support.of_unit(
      subject: prerequisite_support.holding(held: [], second_unit: None),
      unit: TheChecker,
    )
  let with_other_copies =
    prerequisite_support.barred(subject: no_copy, bar: [asked_amp])
  list.each([no_copy, with_other_copies], fn(subject) {
    list.each([1, 2], fn(comparison) {
      assert prerequisite_support.verdict(
          condition: #(227, comparison, asked_amp, 0),
          subject:,
        )
        == NotRead(prerequisite_type: 227)
        as "a checker with no copy of the AMPs, or a subject with none of its own, is not read"
    })
  })
  assert verdict_of(comparison: 1, unit: TheChecker, held: [asked_amp])
    != NotRead(prerequisite_type: 227)
    as "a checker with a copy of the AMPs, even an empty one, is read: the copy is what makes the difference"
  assert verdict_of(comparison: 1, unit: TheChecker, held: [])
    != NotRead(prerequisite_type: 227)
    as "an empty copy is a copy"
}
