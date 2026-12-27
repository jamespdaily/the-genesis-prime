//// Which rows of the sweep fail the part: a planned ability the server refused with a result its
//// raw rows do not explain, and an ability the plans leave out that was answered by something
//// else than the refusal as an unknown spell (SpellUnknown 4).

import bots/spell_sweep/answer.{type Answer}
import bots/spell_sweep/expect.{type Expected, Expected}
import bots/spell_sweep/flag.{CastUnplanned, UnexplainedRefusal}
import genesis_prime/shared/spell/target_mechanic
import gleam/option.{None, Some}
import tools/owned_test

/// An ability with no prerequisite, no resource and no cast method to refuse it.
fn plain() -> Expected {
  Expected(
    class_id: 1,
    level: 50,
    spell4_base_id: 5000,
    spell4_id: 6000,
    name: "plain",
    cast_time_ms: 0,
    cooldown_ms: 0,
    channel_ms: 0,
    threshold_ms: 0,
    kind: target_mechanic.Caster,
    effect_types: [],
    caster_prerequisite_id: 0,
    target_prerequisite_id: 0,
    resource_gated: False,
    surges: False,
    cast_method: 0,
    second_press: None,
    at_ally: False,
  )
}

fn cast() -> Answer {
  answer.Cast(went_rows: Some(1), finished: True)
}

/// Each case of the plan and the answer: a planned cast is no flag; a planned refusal 4 is a
/// flag (a planned ability is never an unknown spell); a planned refusal 51 of an ability that
/// costs a resource is explained by its raw rows; a planned refusal 91 that no row explains is a
/// flag; an unplanned refusal 4 is the expected answer; an unplanned cast is a flag; a planned
/// press that got no answer is no flag (the baseline holds it).
pub fn a_row_is_flagged_by_its_plan_and_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  let gated = Expected(..plain(), resource_gated: True)
  assert flag.of_answer(row: plain(), tier: 1, planned: True, answer: cast())
    == None
    as "a planned ability that cast is no flag"
  assert flag.of_answer(
      row: plain(),
      tier: 1,
      planned: True,
      answer: answer.Refused(result: 4),
    )
    == Some(UnexplainedRefusal(result: 4))
    as "a planned ability refused as an unknown spell is flagged"
  assert flag.of_answer(
      row: gated,
      tier: 1,
      planned: True,
      answer: answer.Refused(result: 51),
    )
    == None
    as "a planned ability refused 51 is explained by the resource its rows hold"
  assert flag.of_answer(
      row: plain(),
      tier: 1,
      planned: True,
      answer: answer.Refused(result: 91),
    )
    == Some(UnexplainedRefusal(result: 91))
    as "a planned ability refused 91 that no raw row explains is flagged"
  assert flag.of_answer(
      row: plain(),
      tier: 1,
      planned: False,
      answer: answer.Refused(result: 4),
    )
    == None
    as "an ability the plans leave out is refused as an unknown spell, which is no flag"
  assert flag.of_answer(row: plain(), tier: 1, planned: False, answer: cast())
    == Some(CastUnplanned)
    as "an ability the plans leave out that cast is flagged"
  assert flag.of_answer(
      row: plain(),
      tier: 1,
      planned: True,
      answer: answer.NoAnswer,
    )
    == None
    as "a planned press that got no answer is held by the baseline, not flagged"
}
