//// Prerequisite types 118, 47, 27, 30, 76, 142, 167 and 295 (`genesis_prime/shared/quest/prerequisite`):
//// the ones that read state the server holds none of, or that the client never meets.
//// Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.118`: the status of the public event objective in
////   the objectId (0 for an objective the client does not know, and the server holds no
////   public event, so every objective) against the value: comparison 1 equal, 2
////   different, any other fails. The rows: 51502's CasterCast prerequisite 29089 (objective
////   2431 == 1) and the visibility prerequisite 35578 (objective 4382 == 1).
//// - `Prerequisite.prerequisiteTypeId.47`: the client's slot 0x2f8 is 0x140001ba0
////   (`xor eax,eax; ret`), so no comparison ever passes. The rows: 5744 (comparison 2) and
////   13046 (comparison 2).
//// - `Prerequisite.prerequisiteTypeId.27`, `.30`, `.76`, `.142` and `.167`: the same stub
////   slot 0x140001ba0 as type 47, so no comparison ever passes.
//// - `Prerequisite.prerequisiteTypeId.295`: with a first unit, comparison 2 passes, comparison
////   1 fails and any other fails; the value and the objectId are not read. The row: 44550
////   (295 comparison 2 value 18, then 129 comparison 2 objectId 292).

import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/shared/quest/prerequisite.{
  type Subject, Fails, NotRead, Passes, Subject, UnknownUnit,
}
import genesis_prime/shared/spell/lasting
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support
import support/quest_support
import tools/owned_test

/// A subject of each builder the rule has, by name: a caster, a pressed creature, a
/// struck unit, a wearer and a creature's attack.
fn every_builder() -> List(#(String, Subject)) {
  let origin = prerequisite_support.pose(x: 0.0, z: 0.0, yaw: 0.0)
  [
    #(
      "a caster",
      prerequisite_support.holding(held: [], second_unit: None)
        |> prerequisite_support.checked_by(
          items: [],
          book: [],
          world_difficulty: 0,
        ),
    ),
    #(
      "a pressed creature",
      prerequisite.of_target(
        under: [],
        caster_unit: 7,
        in_combat: False,
        target: origin,
        caster: origin,
        quests: quest_support.view_of(rows: []),
        creature_id: 15_727,
        dead: False,
        cc_states: [],
        checker: prerequisite_support.empty_checker(),
      ),
    ),
    #(
      "a struck unit",
      prerequisite_support.struck(
        first: Some(origin),
        second: origin,
        player: prerequisite_support.player(),
        quests: quest_support.view_of(rows: []),
      ),
    ),
    #(
      "a wearer",
      prerequisite.of_wearer(
        factions: prerequisite.Factions(current: 0, base: 0),
        player: prerequisite_support.player(),
        checker: prerequisite_support.empty_checker(),
      ),
    ),
    #("a creature's attack", prerequisite.of_difficulty(difficulty: 1)),
    #(
      "a unit the check cannot name",
      prerequisite_support.of_unit(
        subject: prerequisite_support.holding(held: [], second_unit: None),
        unit: UnknownUnit,
      ),
    ),
  ]
}

pub fn an_objective_condition_reads_every_objective_as_inactive_test() -> Nil {
  use <- owned_test.run(5000)
  // Each case: comparison, value, and whether it passes against status 0.
  let cases = [
    #(1, 0, Passes),
    #(1, 1, Fails),
    #(2, 0, Fails),
    #(2, 1, Passes),
    #(3, 0, Fails),
    #(3, 1, Fails),
  ]
  list.each(every_builder(), fn(builder) {
    let #(name, subject) = builder
    list.each(cases, fn(case_) {
      let #(comparison, value, expected) = case_
      assert prerequisite_support.verdict(
          condition: #(118, comparison, 2431, value),
          subject:,
        )
        == expected
        as {
          "type 118 on "
          <> name
          <> ", comparison "
          <> int.to_string(comparison)
          <> ", value "
          <> int.to_string(value)
          <> " against status 0"
        }
    })
  })
  // The objective is not read: another objective gives the same status.
  assert prerequisite_support.verdict(
      condition: #(118, 1, 4382, 0),
      subject: prerequisite_support.holding(held: [], second_unit: None),
    )
    == Passes
    as "objective 4382 is inactive too"
}

pub fn a_stub_type_condition_never_passes_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([47, 27, 30, 76, 142, 167, 193, 203], fn(type_id) {
    list.each(every_builder(), fn(builder) {
      let #(name, subject) = builder
      list.each([1, 2, 3], fn(comparison) {
        assert prerequisite_support.verdict(
            condition: #(type_id, comparison, 0, 13_046),
            subject:,
          )
          == Fails
          as {
            "type "
            <> int.to_string(type_id)
            <> " on "
            <> name
            <> ", comparison "
            <> int.to_string(comparison)
            <> " fails: the client's slot 0x140001ba0 returns false"
          }
      })
    })
    assert prerequisite_support.verdict(
        condition: #(type_id, 2, 0, 5744),
        subject: prerequisite_support.holding(held: [], second_unit: None),
      )
      != NotRead(prerequisite_type: type_id)
      as { "the server reads type " <> int.to_string(type_id) }
  })
}

pub fn a_constant_answer_type_295_passes_on_comparison_2_and_fails_on_1_and_every_other_test() -> Nil {
  use <- owned_test.run(5000)
  let answers =
    list.flat_map([0, 1, 2, 3, 4, 5, 6, 7], fn(comparison) {
      list.flat_map([18, 0], fn(value) {
        list.map([0, 5], fn(object_id) { #(comparison, value, object_id) })
      })
    })
  list.each(every_builder(), fn(builder) {
    let #(name, subject) = builder
    list.each(answers, fn(answer) {
      let #(comparison, value, object_id) = answer
      let expected = case comparison {
        2 -> Passes
        _ -> Fails
      }
      assert prerequisite_support.verdict(
          condition: #(295, comparison, object_id, value),
          subject:,
        )
        == expected
        as {
          "type 295 on "
          <> name
          <> ", comparison "
          <> int.to_string(comparison)
          <> ", value "
          <> int.to_string(value)
          <> ", objectId "
          <> int.to_string(object_id)
          <> ": the client passes comparison 2 and fails every other"
        }
    })
  })
  // The real Prerequisite 44550: 295 comparison 2 value 18, then 129 comparison 2 of group
  // 292 (`gleam run -m tools/table_rows -- Prerequisite`).
  let row =
    prerequisite_support.loaded(id: 44_550, rows: [
      prerequisite_support.row(id: 44_550, flags: 0, conditions: [
        #(295, 2, 0, 18),
        #(129, 2, 292, 0),
      ]),
    ])
  let free = prerequisite_support.holding(held: [], second_unit: None)
  assert prerequisite.check(prerequisite: row, subject: free) == Passes
    as "Prerequisite 44550 passes for a unit under no cast of group 292"
  let under =
    Subject(..free, under: [
      lasting.Held(spell4_id: Spell4Id(1), caster: 7, count: 0, groups: [292]),
    ])
  assert prerequisite.check(prerequisite: row, subject: under) == Fails
    as "Prerequisite 44550 fails for a unit under a cast of group 292"
}
