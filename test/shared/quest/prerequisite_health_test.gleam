//// A health condition on the target of a press (`genesis_prime/shared/quest/prerequisite`
//// `of_target`). Expected values come from the client's Prerequisite 17071, the TargetCast
//// of Spell4 43164 (the tool of quest 8604): flags 0, so both conditions must hold, type
//// 71 comparison 6 (at most) on Vital 1 (Health) with value 50, and type 15 comparison 2
//// (not under) Spell4 43164.

import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/shared/combat/area.{type Pose}
import genesis_prime/shared/public_event/goals
import genesis_prime/shared/quest/prerequisite.{
  type Subject, type Vital, Fails, NotRead, Passes, Vital,
}
import genesis_prime/shared/spell/lasting
import gleam/list
import gleam/option.{type Option, None, Some}
import shared/quest/prerequisite_support
import support/quest_support
import tools/owned_test

const defiled_protector = 41_884

const the_tool_spell = 43_164

fn origin() -> Pose {
  area.Pose(at: area.Point(x: 0.0, z: 0.0), yaw: 0.0)
}

/// The subject of a press on a Defiled Protector of which the player was told this health,
/// holding these casts of the player's.
fn pressed(
  health health: Option(Vital),
  under under: List(lasting.Held),
) -> Subject {
  prerequisite.of_target(
    under:,
    caster_unit: 7,
    in_combat: True,
    target: origin(),
    caster: origin(),
    quests: quest_support.view_of(rows: []),
    creature_id: defiled_protector,
    factions: prerequisite.Factions(current: 0, base: 0),
    dead: False,
    cc_states: [],
    health:,
    checker: prerequisite_support.empty_checker(),
    goals: goals.none(),
  )
}

pub fn a_health_condition_on_the_target_reads_the_creatures_health_test() -> Nil {
  use <- owned_test.run(10_000)
  let gate = prerequisite_support.fixture_row(row: 17_071)
  let under_the_tool = [
    lasting.Held(
      spell4_id: Spell4Id(the_tool_spell),
      caster: 7,
      count: 1,
      groups: [],
    ),
  ]
  // #(health of 100, the player's casts on the unit, the verdict, the case)
  let rows = [
    #(51.0, [], Fails, "51 % is above the limit"),
    #(50.0, [], Passes, "50 % is at the limit"),
    #(1.0, [], Passes, "1 % is below the limit"),
    #(50.0, under_the_tool, Fails, "already under Spell4 43164"),
  ]
  use #(current, under, verdict, why) <- list.each(rows)
  let subject = pressed(health: Some(Vital(current:, maximum: 100.0)), under:)
  assert prerequisite.check(prerequisite: gate, subject:) == verdict as why
}

pub fn a_target_with_no_known_maximum_health_is_not_read_test() -> Nil {
  use <- owned_test.run(10_000)
  let gate = prerequisite_support.fixture_row(row: 17_071)
  assert prerequisite.check(
      prerequisite: gate,
      subject: pressed(health: None, under: []),
    )
    == NotRead(prerequisite_type: 71)
    as "a unit whose maximum is not known is neither at 0 nor full: type 71 is not read"
  assert prerequisite.check(
      prerequisite: gate,
      subject: pressed(
        health: Some(Vital(current: 50.0, maximum: 100.0)),
        under: [],
      ),
    )
    == Passes
    as "the same unit with its maximum known is read"
}
