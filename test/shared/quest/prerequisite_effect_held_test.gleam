//// Prerequisite type 102, the first unit holds a listed effect (`genesis_prime/shared/quest/prerequisite`).
//// Expected values come from these places.
//// - The client's evaluator `0x1404a2100`, case 102 (`Prerequisite.prerequisiteTypeId.102`):
////   it calls `0x1404a4fe0` with the first unit, the comparison and the objectId (word 8),
////   which walks the unit's effect list (word 0x15d0) and asks each entry's slot 6
////   (`0x1405da910`) for its effect row's Spell4Effects id (word 0 of the row). Comparison 1
////   passes when an entry's id is the objectId, 2 when none is, any other comparison fails,
////   and a check with no first unit fails. The value (word 0xc) is not read.
//// - The objectId is matched as a Spell4Effects id and never as a Spell4 id: the client's
////   table holds 226 of its 290 distinct objectIds as effect ids, 14 as Spell4 ids only
////   and 50 as neither.
//// - A subject that holds no effect list is `NotRead`, which is a guess of the server's: the
////   client fails on a missing unit by reading null, and the server has no such case in
////   the rows it plans.

import genesis_prime/shared/quest/prerequisite.{
  type Subject, type Verdict, Fails, NotRead, Passes, Subject,
}
import gleam/list
import gleam/option.{type Option, None, Some}
import shared/quest/prerequisite_support as support
import tools/owned_test

/// A subject that holds this effect list and nothing else.
fn holding(effects effects: Option(List(Int))) -> Subject {
  Subject(..support.holding(held: [], second_unit: None), effects_held: effects)
}

/// The condition of type 102 on this comparison, objectId and value.
fn effect(
  comparison comparison: Int,
  object_id object_id: Int,
  value value: Int,
) -> #(Int, Int, Int, Int) {
  #(102, comparison, object_id, value)
}

/// The verdict each comparison gives for an effect that is held or not: 1 passes a held
/// effect, 2 an effect not held, and every other comparison fails.
fn by_comparison(held held: Bool) -> List(#(Int, Verdict)) {
  [
    #(0, Fails),
    #(1, case held {
      True -> Passes
      False -> Fails
    }),
    #(2, case held {
      True -> Fails
      False -> Passes
    }),
    #(3, Fails),
    #(4, Fails),
    #(5, Fails),
    #(6, Fails),
    #(7, Fails),
  ]
}

pub fn a_gate_on_102_decodes_the_object_id_as_the_effect_id_test() -> Nil {
  use <- owned_test.run(5000)
  assert prerequisite.is_read(type_id: 102)
    as "the server decodes type 102, so the answers below are the list's"
  let subject = holding(effects: Some([98_472, 183_651]))
  assert support.verdict(condition: effect(1, 183_651, 0), subject:) == Passes
    as "the objectId names an effect the unit holds"
  assert support.verdict(condition: effect(1, 183_650, 0), subject:) == Fails
    as "an objectId the unit does not hold fails"
  assert support.verdict(condition: effect(1, 0, 183_651), subject:) == Fails
    as "the value column is not the effect id: the effect named there is not matched"
  assert support.verdict(condition: effect(1, 0, 0), subject:) == Fails
    as "objectId 0 names no effect"
}

pub fn comparison_1_passes_when_the_effect_is_held_test() -> Nil {
  use <- owned_test.run(5000)
  // #(held list, objectId, whether the effect is held)
  [
    #([], 98_472, False),
    #([98_473], 98_472, False),
    #([98_472], 98_472, True),
    #([1, 98_472, 224_968], 98_472, True),
    #([1, 224_968], 98_472, False),
  ]
  |> list.each(fn(row) {
    let #(held, object_id, is_held) = row
    let expected = case is_held {
      True -> Passes
      False -> Fails
    }
    assert support.verdict(
        condition: effect(1, object_id, 0),
        subject: holding(effects: Some(held)),
      )
      == expected
      as "comparison 1 passes a held effect and fails one that is not held (0x1404a4fe0)"
  })
}

pub fn comparison_2_passes_when_the_effect_is_not_held_test() -> Nil {
  use <- owned_test.run(5000)
  // #(held list, objectId, whether the effect is held)
  [
    #([], 98_472, False),
    #([98_473], 98_472, False),
    #([98_472], 98_472, True),
    #([1, 98_472, 224_968], 98_472, True),
    #([1, 224_968], 98_472, False),
  ]
  |> list.each(fn(row) {
    let #(held, object_id, is_held) = row
    let expected = case is_held {
      True -> Fails
      False -> Passes
    }
    assert support.verdict(
        condition: effect(2, object_id, 0),
        subject: holding(effects: Some(held)),
      )
      == expected
      as "comparison 2 passes an effect that is not held and fails a held one (0x1404a4fe0)"
  })
}

pub fn any_other_comparison_fails_whether_held_or_not_test() -> Nil {
  use <- owned_test.run(5000)
  [#([98_472], True), #([], False), #([5], False)]
  |> list.each(fn(row) {
    let #(held, is_held) = row
    list.each(by_comparison(held: is_held), fn(expected) {
      let #(comparison, verdict) = expected
      case comparison {
        1 | 2 -> Nil
        _ -> {
          assert support.verdict(
              condition: effect(comparison, 98_472, 0),
              subject: holding(effects: Some(held)),
            )
            == verdict
            as "a comparison other than 1 and 2 fails, held or not"
        }
      }
    })
  })
}

pub fn no_list_is_not_read_never_a_pass_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0, 1, 2, 3, 4, 5, 6, 7], fn(comparison) {
    assert support.verdict(
        condition: effect(comparison, 98_472, 0),
        subject: holding(effects: None),
      )
      == NotRead(prerequisite_type: 102)
      as "a subject that holds no list is not decided for type 102, which is not a pass"
  })
  assert support.verdict(
      condition: effect(2, 98_472, 0),
      subject: holding(effects: Some([])),
    )
    == Passes
    as "while a subject that holds an empty list is decided"
}

pub fn the_value_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  // The values the client's table holds for type 102 include 0, 1 and the Spell4 ids
  // near 100000; the client does not read word 0xc.
  list.each([Some([]), Some([98_472])], fn(held) {
    list.each([1, 2], fn(comparison) {
      let verdicts =
        list.map([0, 1, 99_999], fn(value) {
          support.verdict(
            condition: effect(comparison, 98_472, value),
            subject: holding(effects: held),
          )
        })
      assert !list.contains(verdicts, NotRead(prerequisite_type: 102))
        as "a held list decides the condition for every value"
      assert list.unique(verdicts) == [Passes]
        || list.unique(verdicts) == [Fails]
        as "the value is not read: one verdict for every value"
    })
  })
}

pub fn an_id_that_is_a_spell4_id_and_not_an_effect_id_is_not_held_test() -> Nil {
  use <- owned_test.run(5000)
  // Spell4 34448 is a spell whose effect rows have other ids (`Spell4Effects.spellId`): a
  // unit holds the effects of its casts, so the objectId 34448 is matched against effect
  // ids and a unit that holds one of that spell's effects does not hold "34448".
  let subject = holding(effects: Some([224_968, 224_969]))
  assert support.verdict(condition: effect(1, 34_448, 0), subject:) == Fails
    as "comparison 1 fails for an objectId that is a Spell4 id"
  assert support.verdict(condition: effect(2, 34_448, 0), subject:) == Passes
    as "comparison 2 passes for it"
}

pub fn a_nested_gate_row_reads_the_held_effects_test() -> Nil {
  use <- owned_test.run(5000)
  let nesting = support.row(id: 1, flags: 0, conditions: [#(11, 1, 2, 0)])
  let holder = support.row(id: 2, flags: 0, conditions: [effect(1, 500, 0)])
  let verdict = fn(held) {
    prerequisite.check(
      prerequisite: support.loaded(id: 1, rows: [nesting, holder]),
      subject: holding(effects: held),
    )
  }
  assert verdict(Some([500])) == Passes
    as "the nested row's type 102 condition is decided by the list the subject holds"
  assert verdict(Some([501])) == Fails
    as "and fails when the effect is not held"
  assert verdict(None) == NotRead(prerequisite_type: 102)
    as "a nested condition of a subject with no list is not read"
  let negated = support.row(id: 1, flags: 0, conditions: [#(11, 2, 2, 0)])
  assert prerequisite.check(
      prerequisite: support.loaded(id: 1, rows: [negated, holder]),
      subject: holding(effects: Some([500])),
    )
    == Fails
    as "comparison 2 on the nested row negates the nested row's passing"
}

pub fn the_gate_is_neither_a_roll_nor_an_objective_link_test() -> Nil {
  use <- owned_test.run(5000)
  let gate = support.single(id: 1, condition: effect(1, 98_472, 0))
  assert prerequisite.rolls_needed(prerequisite: gate) == 0
    as "a type 102 condition takes no roll"
  assert prerequisite.objective_links(prerequisite: gate) == []
    as "and links no quest objective"
  assert prerequisite.unread_types(prerequisite: gate) == []
    as "the type is in no list of unread types"
}
