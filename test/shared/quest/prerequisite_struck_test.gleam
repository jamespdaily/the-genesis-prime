//// Prerequisite checks on a unit the caster struck (`genesis_prime/shared/quest/prerequisite`):
//// what type 39 reads from the first unit, and which types a struck unit's subject cannot
//// read. Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.39`: whether the first unit is a player (unit type
////   20): comparison 1 passes for a player, comparison 2 for any other unit, any other
////   comparison fails.
//// - The struck creature's own subject (`prerequisite.of_creature`) reads its level, class,
////   factions, combat, vitals and difficulty, so the types a struck unit leaves unread are
////   the three that read every caster's casts on it, 15, 59 and 129, which the creature
////   holds only once the casts move into it. Type 50 reads the caster's casts, which
////   the subject holds, and type 37 draws a roll for each test and reads none of the unit's
////   state (`Prerequisite.prerequisiteTypeId.15`, `.59`, `.129`, `.37`).
//// - `Prerequisite.prerequisiteTypeId.40`: the first unit's health as a percentage, read from
////   the client's Prerequisite 13985 (comparison 6, value 30: at most 30) and 13986
////   (comparison 3: above 30).

import genesis_prime/shared/quest/prerequisite.{
  type Subject, Fails, NonPlayer, NotRead, OtherPlayer, Passes, TheChecker,
  UnknownUnit, Vital,
}
import gleam/int
import gleam/list
import gleam/option.{Some}
import shared/quest/prerequisite_support as support
import support/quest_support
import tools/owned_test

fn struck_subject(first_unit first_unit: prerequisite.FirstUnit) -> Subject {
  let origin = support.pose(x: 0.0, z: 0.0, yaw: 0.0)
  support.struck(
    first: Some(origin),
    second: origin,
    player: support.player(),
    quests: quest_support.view_of(rows: []),
  )
  |> support.of_unit(unit: first_unit)
}

pub fn is_player_reads_the_first_unit_test() -> Nil {
  use <- owned_test.run(5000)
  // Each case: the first unit, then the verdicts of comparisons 1 and 2.
  let cases = [
    #(TheChecker, Passes, Fails),
    #(OtherPlayer, Passes, Fails),
    #(NonPlayer(creature2_id: 15_727), Fails, Passes),
    #(
      UnknownUnit,
      NotRead(prerequisite_type: 39),
      NotRead(prerequisite_type: 39),
    ),
  ]
  list.each(cases, fn(case_) {
    let #(first_unit, comparison_one, comparison_two) = case_
    let subject = struck_subject(first_unit:)
    assert support.verdict(condition: #(39, 1, 0, 0), subject:)
      == comparison_one
      as "type 39 comparison 1 passes for a player first unit"
    assert support.verdict(condition: #(39, 2, 0, 0), subject:)
      == comparison_two
      as "type 39 comparison 2 passes for a first unit that is not a player"
  })
  assert support.verdict(
      condition: #(39, 3, 0, 0),
      subject: struck_subject(first_unit: TheChecker),
    )
    == Fails
    as "any other comparison fails"
}

pub fn struck_unread_types_are_casts_only_test() -> Nil {
  use <- owned_test.run(5000)
  let listed = [15, 59, 102, 129]
  list.each(listed, fn(type_id) {
    let direct =
      support.single(id: 1, condition: #(type_id, 1, 1, 1))
      |> prerequisite.struck_unread_types
    assert direct == [type_id]
      as { "type " <> int.to_string(type_id) <> " is unread on a struck unit" }
    let nesting =
      support.loaded(id: 1, rows: [
        support.row(id: 1, flags: 0, conditions: [#(11, 1, 2, 0)]),
        support.row(id: 2, flags: 0, conditions: [#(type_id, 1, 1, 1)]),
      ])
      |> prerequisite.struck_unread_types
    assert nesting == [type_id]
      as {
        "type "
        <> int.to_string(type_id)
        <> " is unread on a struck unit through a nested row"
      }
  })
  let read = [
    130,
    50,
    38,
    108,
    143,
    118,
    47,
    39,
    37,
    1,
    3,
    4,
    28,
    71,
    73,
    179,
    250,
  ]
  list.each(read, fn(type_id) {
    let row = support.row(id: 1, flags: 0, conditions: [#(type_id, 1, 53, 1)])
    let prerequisite =
      support.loaded_with_arcs(id: 1, rows: [row], arcs: [support.behind_arc()])
    assert prerequisite.struck_unread_types(prerequisite) == []
      as { "type " <> int.to_string(type_id) <> " is read on a struck unit" }
  })
}

/// A struck unit the caster's picture holds no health for: neither gate of the pair passes,
/// so neither row lands.
pub fn a_type_40_gate_on_a_unit_of_unknown_health_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  let subject = struck_subject(first_unit: NonPlayer(creature2_id: 15_727))
  list.each([13_985, 13_986], fn(id) {
    assert prerequisite.check(
        prerequisite: support.fixture_row(row: id),
        subject:,
      )
      == NotRead(prerequisite_type: 40)
      as "a gate on health is not read for a unit of unknown health"
  })
}

/// The cast rule checks a struck player's gate itself, from the health its picture holds of
/// that player (`cast_tick.struck_subject`, `prerequisite.with_health`): a player no strike
/// of a creature reaches has no other checker. With no health held the gate is not read.
pub fn a_type_40_gate_on_a_struck_player_is_decided_or_named_unread_test() -> Nil {
  use <- owned_test.run(5000)
  let unknown = struck_subject(first_unit: OtherPlayer)
  let at_most_30 = support.fixture_row(row: 13_985)
  let above_30 = support.fixture_row(row: 13_986)
  assert prerequisite.check(prerequisite: at_most_30, subject: unknown)
    == NotRead(prerequisite_type: 40)
    as "a player the picture holds no health for is not read, and type 40 is named"
  list.each([#(25.0, Passes, Fails), #(80.0, Fails, Passes)], fn(row) {
    let #(health, low, high) = row
    let subject =
      prerequisite.with_health(
        subject: unknown,
        health: Vital(current: health, maximum: 100.0),
      )
    assert prerequisite.check(prerequisite: at_most_30, subject:) == low
    assert prerequisite.check(prerequisite: above_30, subject:) == high
  })
}
