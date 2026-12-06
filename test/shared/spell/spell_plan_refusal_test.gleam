//// What a refusal of the plan says (`genesis_prime/shared/spell/spell_plan` `refusal_of`): whether the
//// ability that holds it is left out or the load fails, and why the server refuses the value.
//// Expected values come from `plan_error_samples`, whose rows name their sources: the
//// outcomes are what the plan did before the refusal was one decision, and each basis
//// is the fact file's record (its grade and a phrase of its gap) or the code that raises the
//// error. No client files are read.

import code_rule/source.{SourceFile}
import code_rule/syntax
import genesis_prime/data/table/target_group
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/spell_plan.{
  type Basis, FailsLoad, LeavesOut, OpenQuestion, Unexplained,
}
import gleam/int
import gleam/list
import gleam/string
import shared/quest/prerequisite_support as support
import shared/spell/plan_error_samples.{type Sample, Sample}
import simplifile
import support/fact_file
import tools/coverage_support
import tools/owned_test

/// The names of the variants of `PlanError`, read from the module that declares it.
fn declared_variants() -> List(String) {
  let path = "src/genesis_prime/shared/spell/spell_plan.gleam"
  let assert Ok(text) = simplifile.read(path)
    as "the plan's source is in the repository"
  let declared =
    syntax.variants_of(file: SourceFile(path:, text:), type_names: [
      "PlanError",
    ])
  assert declared != [] as "spell_plan declares PlanError"
  declared
}

/// Checks a basis against the fact file: a question's record holds it, an unexplained value's
/// record exists.
fn assert_basis_recorded(basis basis: Basis, label label: String) -> Nil {
  case basis {
    OpenQuestion(question:) ->
      coverage_support.assert_question_recorded(question:, label:)
    Unexplained(fact:) -> {
      assert coverage_support.has_record(facts: fact_file.records(), key: fact)
        as { label <> ": the fact file holds no record " <> fact }
    }
    spell_plan.Unbuilt | spell_plan.Structure -> Nil
  }
}

pub fn every_plan_error_has_the_outcome_it_had_and_a_basis_whose_question_is_in_its_record_test() -> Nil {
  use <- owned_test.run(10_000)
  assert !prerequisite.is_read(
    type_id: plan_error_samples.undecoded_prerequisite_with_a_record,
  )
    as "type 102 is undecoded, so a gate on it is refused"
  assert !prerequisite.is_read(type_id: 56)
    as "type 56 is undecoded, so a gate on it is refused"
  let assert Ok(sample_source) =
    simplifile.read("test/shared/spell/plan_error_samples.gleam")
    as "the samples' source is in the repository"
  list.each(declared_variants(), fn(variant) {
    assert string.contains(sample_source, "spell_plan." <> variant <> "(")
      as { "the samples hold a row for the variant " <> variant }
  })
  list.each(plan_error_samples.samples(), fn(sample: Sample) {
    let Sample(error:, leaves_out:, basis:) = sample
    let label = spell_plan.describe(error:)
    let refusal = spell_plan.refusal_of(error:)
    assert refusal.outcome
      == case leaves_out {
        True -> LeavesOut
        False -> FailsLoad
      }
      as { label <> ": the outcome it had" }
    assert refusal.basis == basis
      as { label <> ": the basis the sample states" }
    assert_basis_recorded(basis: refusal.basis, label:)
  })
}

pub fn refusal_of_names_the_record_of_a_refused_prerequisite_type_test() -> Nil {
  use <- owned_test.run(10_000)
  let refused = fn(type_id) {
    spell_plan.refusal_of(error: spell_plan.ApplyPrerequisiteNotRead(
      spell4_id: 1,
      effect_id: 2,
      prerequisite_type: type_id,
    ))
  }
  [plan_error_samples.undecoded_prerequisite_with_a_record, 56]
  |> list.each(fn(type_id) {
    let label = "prerequisite type " <> int.to_string(type_id)
    let refusal = refused(type_id)
    assert refusal.outcome == LeavesOut
      as { label <> ": a gate the plan cannot read leaves the ability out" }
    let assert OpenQuestion(question:) = refusal.basis
      as { label <> " is the open question of its own record" }
    assert question.fact
      == "Prerequisite.prerequisiteTypeId." <> int.to_string(type_id)
      as { label <> ": the question is in the type's record" }
    assert question.marker != ""
      as { label <> ": the question names the phrase of the gap it asks" }
    coverage_support.assert_question_recorded(question:, label:)
  })
  let unexplained = refused(plan_error_samples.prerequisite_no_record_explains)
  assert unexplained.outcome == LeavesOut
    as "a number no record explains leaves the ability out"
  assert unexplained.basis
    == Unexplained(fact: "Prerequisite.prerequisiteTypeId")
    as "a number no record explains names the column's record, not a type's"
  assert_basis_recorded(
    basis: unexplained.basis,
    label: "a number no record explains",
  )
}

/// A prerequisite with one condition of this type, as the client's row holds it.
fn gate_of(
  type_id type_id: Int,
  comparison comparison: Int,
  object_id object_id: Int,
  value value: Int,
) -> prerequisite.Prerequisite {
  support.loaded_with_arcs(
    id: 1,
    rows: [
      support.row(id: 1, flags: 0, conditions: [
        #(type_id, comparison, object_id, value),
      ]),
    ],
    arcs: [support.behind_arc()],
  )
}

pub fn a_press_gate_on_a_decoded_type_the_press_cannot_check_is_unbuilt_not_a_question_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each gate is the condition the press refuses, as the client's rows hold them:
  // 37 a roll against 50, 50 under a cast of Spell4 1, 60 two stacks of Spell4 1 by the
  // second unit's caster, 108 the arc of PositionalRequirement 53, 130 spell group 3, 44 the
  // creature-set groups of TargetGroup 1808 (a type 11 group over the type 9 groups 1805 to
  // 1807; `table_rows -- TargetGroup 1808`), whose value the server holds of no unit.
  [
    #(37, gate_of(type_id: 37, comparison: 4, object_id: 0, value: 50)),
    #(50, gate_of(type_id: 50, comparison: 1, object_id: 0, value: 1)),
    #(60, gate_of(type_id: 60, comparison: 4, object_id: 1, value: 2)),
    #(108, gate_of(type_id: 108, comparison: 1, object_id: 53, value: 0)),
    #(130, gate_of(type_id: 130, comparison: 1, object_id: 3, value: 0)),
    #(44, type_44_gate(group: 1808, groups: creature_set_groups())),
  ]
  |> list.each(fn(case_) {
    let #(type_id, gate) = case_
    let label = "prerequisite type " <> int.to_string(type_id)
    assert prerequisite.press_unread_types(gate) == [type_id]
      as { label <> ": the press cannot check this decoded type" }
    let refusal =
      spell_plan.refusal_of(error: spell_plan.ApplyPrerequisiteNotRead(
        spell4_id: 1,
        effect_id: 2,
        prerequisite_type: type_id,
      ))
    assert refusal.outcome == LeavesOut
      as { label <> ": the gate still leaves the ability out" }
    assert refusal.basis == spell_plan.Unbuilt
      as {
        label
        <> ": the check is decoded, so the press not building it is no open question"
      }
  })
  assert prerequisite.press_unread_types(
      type_44_gate(group: 10_538, groups: [
        support.group_row(id: 10_538, type_: 1, words: [62_550, 62_554]),
      ]),
    )
    == []
    as "type 44 over a creature group is checked by the press: the caster is the unit, whose Creature2 id is 0"
}

/// A prerequisite of one type 44 condition, comparison 1, on this group of these rows.
fn type_44_gate(
  group group: Int,
  groups groups: List(target_group.TargetGroup),
) -> prerequisite.Prerequisite {
  let assert Ok(gate) =
    support.load_with_groups(
      id: 1,
      rows: [support.row(id: 1, flags: 0, conditions: [#(44, 1, 0, group)])],
      groups:,
    )
    as "the planted rows load"
  gate
}

/// TargetGroup 1808 and the three type 9 groups it holds, as the client's table does.
fn creature_set_groups() -> List(target_group.TargetGroup) {
  [
    support.group_row(id: 1808, type_: 11, words: [1805, 1806, 1807]),
    support.group_row(id: 1805, type_: 9, words: [
      17_762,
      17_763,
      17_870,
      17_871,
    ]),
    support.group_row(id: 1806, type_: 9, words: [
      17_764,
      17_765,
      17_766,
      17_872,
      17_873,
      17_874,
    ]),
    support.group_row(id: 1807, type_: 9, words: [
      17_767,
      17_768,
      17_875,
      17_876,
    ]),
  ]
}
