//// Prerequisite type 177, the unit's true level (`genesis_prime/shared/quest/prerequisite`).
//// Expected values come from these places.
//// - The client's evaluator `0x1404a2100`, case 0xb1 (`Prerequisite.prerequisiteTypeId.177`,
////   listing at `0x1404a21d9`): it fails when the check has no first unit, else compares the
////   unit's level word at 0x38, with no test of the override at 0x3c, against the condition's
////   value (word 0xc) with the condition's comparison (word 4). Type 1 (`0x1404a2157`) reads
////   word 0x3c instead, falling back to 0x38 when it is 0.
//// - The comparison `0x1404a2090`: 1 equal, 2 not equal, 3 greater, 4 at least, 5 less, 6 at
////   most, any other fails.
//// - The creature's level: `CreatureFacts.player`, the level its spawn row gives.

import genesis_prime/shared/quest/prerequisite.{
  type Verdict, Fails, NotRead, Passes, Player, Subject,
}
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support as support
import tools/owned_test

/// A subject that is a player of this level (the formula level, override folded in) and this
/// true level.
fn player_at(
  level level: Int,
  true_level true_level: Int,
) -> prerequisite.Subject {
  Subject(
    ..support.holding(held: [], second_unit: None),
    player: Some(Player(..support.player(), level:, true_level:)),
  )
}

/// The verdicts of comparisons 1 to 6 of this type on this value for the subject.
fn comparisons(
  type_id type_id: Int,
  value value: Int,
  subject subject: prerequisite.Subject,
) -> List(Verdict) {
  list.map([1, 2, 3, 4, 5, 6], fn(code) {
    support.verdict(condition: #(type_id, code, 0, value), subject:)
  })
}

pub fn true_level_compares_by_each_relation_test() -> Nil {
  use <- owned_test.run(5000)
  let subject = player_at(level: 10, true_level: 10)
  assert comparisons(type_id: 177, value: 9, subject:)
    == [Fails, Passes, Passes, Passes, Fails, Fails]
    as "level 10 is not 9, above 9 and at least 9"
  assert comparisons(type_id: 177, value: 10, subject:)
    == [Passes, Fails, Fails, Passes, Fails, Passes]
    as "level 10 is 10, at least 10 and at most 10"
  assert comparisons(type_id: 177, value: 11, subject:)
    == [Fails, Passes, Fails, Fails, Passes, Passes]
    as "level 10 is not 11, below 11 and at most 11"
  assert support.verdict(condition: #(177, 4, 9999, 10), subject:) == Passes
    as "the objectId is not read"
  assert support.verdict(condition: #(177, 0, 0, 10), subject:) == Fails
    as "comparison 0 fails (0x1404a2090)"
  assert support.verdict(condition: #(177, 7, 0, 10), subject:) == Fails
    as "a comparison above 6 fails, as type 1's does"
  assert support.verdict(condition: #(177, 3, 0, 0xFFFFFFFF), subject:) == Fails
    as "the comparison is unsigned 32-bit: 0xFFFFFFFF is beyond 10"
}

pub fn true_level_ignores_the_level_override_test() -> Nil {
  use <- owned_test.run(5000)
  // The unit's level is 20 and its level override stat is 50, so the formula level is 50.
  let subject = player_at(level: 50, true_level: 20)
  assert comparisons(type_id: 177, value: 20, subject:)
    == [Passes, Fails, Fails, Passes, Fails, Passes]
    as "type 177 reads the true level, 20"
  assert comparisons(type_id: 177, value: 50, subject:)
    == [Fails, Passes, Fails, Fails, Passes, Passes]
    as "type 177 does not read the override, 50"
  assert comparisons(type_id: 1, value: 50, subject:)
    == [Passes, Fails, Fails, Passes, Fails, Passes]
    as "type 1 reads the formula level, 50"
  assert comparisons(type_id: 1, value: 20, subject:)
    == [Fails, Passes, Passes, Passes, Fails, Fails]
    as "type 1 does not read the true level, 20"
}

pub fn true_level_without_a_first_unit_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  assert prerequisite.is_read(type_id: 177)
    as "the server decodes type 177, so the answer below is the missing unit's"
  let subject = support.holding(held: [], second_unit: None)
  assert subject.player == None as "the subject has no first unit"
  assert support.verdict(condition: #(177, 4, 0, 30), subject:)
    == NotRead(prerequisite_type: 177)
    as "no first unit to read: not decided, which is not a pass"
}

pub fn true_level_of_a_creature_caster_is_its_level_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature of `support.creature_facts` is level 9.
  let subject = prerequisite.of_creature(facts: support.creature_facts())
  assert comparisons(type_id: 177, value: 9, subject:)
    == [Passes, Fails, Fails, Passes, Fails, Passes]
    as "a creature's true level is the level of its facts, 9"
  assert comparisons(type_id: 177, value: 8, subject:)
    == [Fails, Passes, Passes, Passes, Fails, Fails]
    as "9 is above 8"
}
