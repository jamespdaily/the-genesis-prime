//// Prerequisite types 118 and 119 (`genesis_prime/shared/quest/prerequisite`), which read the
//// goals of the public events the player is told of. Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.118`: the goal's status (0 Inactive, 1 Active,
////   2 Succeeded, 3 Failed; 0 for a goal not held) against the value: comparison 1 equal,
////   2 different, any other fails (`0x1404a0590`).
//// - `Prerequisite.prerequisiteTypeId.119`: whether the goal's count word holds bit (index and
////   31) of the creature's checklist index, when the goal is held and the index is 0 or more:
////   comparison 1 passes when counted, 2 when not, any other fails. With no creature,
////   comparison 2 passes and any other fails. The word is read for a goal of any type
////   (`0x1404a0650`, `0x1405f6b70`).
//// - `Prerequisite.7393`: what Infestation's vent (Creature2 22493, row 7393), hull breach
////   (36844, row 14337) and medical supplies (22489, row 7404) ask before the client offers
////   them.

import genesis_prime/data/message/public_event_objective_status.{
  Active, Failed, Inactive, Succeeded,
}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/shared/combat/area
import genesis_prime/shared/quest/prerequisite.{Fails, Passes}
import genesis_prime/unit/cast/state.{type Caster, Caster} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import shared/quest/prerequisite_support
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support

/// A player that holds no goal.
fn player() -> prerequisite.Subject {
  prerequisite_support.holding(held: [], second_unit: None)
}

pub fn a_goal_status_condition_reads_the_goals_told_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [#(Inactive, 0), #(Active, 1), #(Succeeded, 2), #(Failed, 3)],
    fn(told) {
      let #(status, number) = told
      let subject =
        prerequisite_support.told_of(subject: player(), objectives: [
          prerequisite_support.goal(id: 228, status:, count: 0),
        ])
      list.each([0, 1, 2, 3], fn(value) {
        list.each(
          prerequisite_support.verdicts_by_comparison(
            satisfied: value == number,
          ),
          fn(expected) {
            let #(comparison, verdict) = expected
            assert prerequisite_support.verdict(
                condition: #(118, comparison, 228, value),
                subject:,
              )
              == verdict
              as {
                "status "
                <> int.to_string(number)
                <> " against value "
                <> int.to_string(value)
                <> ", comparison "
                <> int.to_string(comparison)
              }
          },
        )
      })
    },
  )
  let subject =
    prerequisite_support.told_of(subject: player(), objectives: [
      prerequisite_support.goal(id: 228, status: Active, count: 0),
    ])
  assert prerequisite_support.verdict(condition: #(118, 1, 230, 0), subject:)
    == Passes
    as "goal 230 is not told, so it has status 0"
}

pub fn a_checklist_bit_condition_reads_the_creatures_bit_test() -> Nil {
  use <- owned_test.run(5000)
  let check = fn(subject, counted, why) {
    list.each(
      prerequisite_support.verdicts_by_comparison(satisfied: counted),
      fn(expected) {
        let #(comparison, verdict) = expected
        assert prerequisite_support.verdict(
            condition: #(119, comparison, 228, 7),
            subject:,
          )
          == verdict
          as { why <> ", comparison " <> int.to_string(comparison) }
      },
    )
  }
  let holding = fn(count) {
    prerequisite_support.told_of(subject: player(), objectives: [
      prerequisite_support.goal(id: 228, status: Active, count:),
    ])
  }
  let at = fn(subject, index) {
    prerequisite.counting(subject:, checklist_index: index)
  }
  // Bits 0 and 31.
  let ends = holding(0x8000_0001)
  list.each(
    [
      #(0, True),
      #(1, False),
      #(31, True),
      #(32, True),
      #(33, False),
      #(-1, False),
    ],
    fn(row) {
      let #(index, counted) = row
      check(at(ends, index), counted, "index " <> int.to_string(index))
    },
  )
  // A kill goal's count of 3 is read as the bits 0 and 1.
  check(at(holding(3), 1), True, "count 3, index 1")
  check(at(holding(3), 2), False, "count 3, index 2")
  check(holding(0xFFFF_FFFF), False, "no creature")
  check(at(player(), 0), False, "no event held")
}

pub fn the_offer_of_an_events_object_follows_its_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let offer = fn(creature_id, row_id, objectives) {
    let assert Ok(creature) =
      creature2.get(tables:, id: Creature2Id(creature_id))
      as "the rows hold the creature"
    assert creature.prerequisite_id_anim_state == row_id
      as "the creature's offer asks the row"
    let assert Ok(gate) = prerequisite_support.from_tables(tables:, row: row_id)
      as "the row loads"
    prerequisite.check(
      prerequisite: gate,
      subject: prerequisite.counting(
        subject: prerequisite_support.told_of(subject: player(), objectives:),
        checklist_index: 3,
      ),
    )
  }
  list.each([#(22_493, 7393, 228), #(36_844, 14_337, 1007)], fn(object) {
    let #(creature_id, row_id, objective) = object
    list.each(
      [
        #("the goal not open", Inactive, 0, Fails),
        #("open", Active, 0, Passes),
        #("another creature's bit set", Active, 0b100, Passes),
        #("its bit set", Active, 0b1000, Fails),
        #("done", Succeeded, 0, Fails),
      ],
      fn(row) {
        let #(name, status, count, expected) = row
        assert offer(creature_id, row_id, [
            prerequisite_support.goal(id: objective, status:, count:),
          ])
          == expected
          as { int.to_string(creature_id) <> ": " <> name }
      },
    )
    assert offer(creature_id, row_id, []) == Fails
      as { int.to_string(creature_id) <> ": the goal not told" }
  })
  list.each(
    [
      #("goal 230 not open", Inactive, Inactive, Fails),
      #("goal 230 open", Active, Inactive, Passes),
      #("goal 4698 open too", Active, Active, Fails),
      #("goal 4698 done", Active, Succeeded, Passes),
    ],
    fn(row) {
      let #(name, supplies, closing, expected) = row
      assert offer(22_489, 7404, [
          prerequisite_support.goal(id: 230, status: supplies, count: 0),
          prerequisite_support.goal(id: 4698, status: closing, count: 0),
        ])
        == expected
        as { "the supplies: " <> name }
    },
  )
}

pub fn a_check_on_a_creature_reads_the_casters_goals_test() -> Nil {
  use <- owned_test.run(5000)
  // The client asks its one event manager whatever unit is checked (`0x1404a0590`), and the
  // bit is the checked creature's own.
  let caster = fn(objectives) {
    Caster(
      ..cast_support.caster(),
      goals: prerequisite_support.goals_held(
        event_id: prerequisite_support.infestation,
        objectives:,
      ),
    )
  }
  let pressed = fn(caster: Caster, index) {
    cast_tick.target_subject_of(
      cast: cast_state.new(),
      caster:,
      unit_id: 20,
      creature_id: 22_493,
      faction_id: 0,
      checklist_index: index,
      in_combat: False,
      dead: False,
      cc_states: [],
      place: caster.place,
    )
  }
  let struck = fn(caster: Caster, index) {
    cast_tick.struck_subject(
      cast: cast_state.new(),
      caster:,
      primary_target: 20,
      poses: dict.from_list([#(20, area.pose_of(place: caster.place))]),
      indexes: dict.from_list([#(20, index)]),
      units: dict.new(),
    )
  }
  let open =
    caster([prerequisite_support.goal(id: 228, status: Active, count: 0b100)])
  list.each([#("pressed", pressed), #("struck", struck)], fn(row) {
    let #(name, subject_of) = row
    let verdict = fn(caster, index, condition) {
      prerequisite_support.verdict(
        condition:,
        subject: subject_of(caster, index),
      )
    }
    let is_active = #(118, 1, 228, 1)
    let not_counted = #(119, 2, 228, 0)
    assert verdict(open, 2, is_active) == Passes as { name <> ": open" }
    assert verdict(caster([]), 2, is_active) == Fails
      as { name <> ": not told" }
    assert verdict(open, 2, not_counted) == Fails
      as { name <> ": its own bit set" }
    assert verdict(open, 3, not_counted) == Passes
      as { name <> ": another creature's bit set" }
  })
}
