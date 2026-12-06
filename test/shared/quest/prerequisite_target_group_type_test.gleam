//// Prerequisite type 44, the first unit's membership in a TargetGroup
//// (`genesis_prime/shared/quest/prerequisite`). Rows are held in memory. Expected values
//// come from these places:
//// - `Prerequisite.prerequisiteTypeId.44` (`0x1404a2100` case 44, `0x14049ee40`): false
////   when the unit or the value is 0; otherwise `0x1403b4a20` gives a member or a
////   non-member (a group with no row is a non-member), and comparison 1 passes a member,
////   comparison 2 a non-member and any other comparison fails. The objectId is not read.
//// - `0x1403b4a20` and its tester `0x140b66440`: types 1 and 2 test the first unit's
////   Creature2 id (0 for a player) against the non-zero data words, types 3 and 4 its
////   current faction, types 10 and 11 the groups the words name (not the group's own id),
////   all and any; types 5 to 9, 12 and 13 read a unit's race, class, creature set or
////   UnitRace, which the server does not hold for the unit a gate is tested on.
//// - The client's rows (`gleam run -m tools/table_rows -- Prerequisite 31022 TargetGroup
////   10538 1879 307 1808`): Prerequisite 31022 is type 44 on group 10538, type 1 naming
////   Creature2 62550 and 62554; group 1879 is type 3 naming Faction2 876 and 994; group
////   307 is type 1 naming 5006 and 5007; group 1808 is type 11 holding a type 9 group.
//// - The server's choice (the design of the step): a tree that reads a creature set or a
////   UnitRace stays an undecoded type 44 until the server holds that value of the unit.

import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/data/table/target_group as target_group_table
import genesis_prime/shared/quest/prerequisite.{
  type FirstUnit, type Prerequisite, type Subject, type Verdict, Factions, Fails,
  NonPlayer, NotRead, OtherPlayer, Passes, Subject, TheChecker, UnknownUnit,
}
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support as support
import tools/owned_test

/// A subject whose first unit is this one and which holds no faction.
fn unit(first first: FirstUnit) -> Subject {
  Subject(..support.holding(held: [], second_unit: None), first_unit: first)
}

/// A subject whose first unit is this creature and holds this current faction (and
/// another base faction, so the current one is told from it).
fn creature_in_faction(
  creature creature: Int,
  current current: Int,
) -> Subject {
  Subject(
    ..unit(first: NonPlayer(creature2_id: creature)),
    factions: Some(Factions(current:, base: 7)),
  )
}

fn group(
  id id: Int,
  type_ type_: Int,
  words words: List(Int),
) -> target_group_table.TargetGroup {
  support.group_row(id:, type_:, words:)
}

/// A prerequisite of these conditions, id 1, over these TargetGroup rows.
fn loaded(
  conditions conditions: List(#(Int, Int, Int, Int)),
  groups groups: List(target_group_table.TargetGroup),
) -> Prerequisite {
  let rows = [support.row(id: 1, flags: 0, conditions:)]
  let assert Ok(loaded) = support.load_with_groups(id: 1, rows:, groups:)
    as "the rows held in memory load: every id they name has a row"
  loaded
}

/// What a type 44 condition over this group gives for the subject, with comparison 1.
fn member_verdict(
  group group: Int,
  groups groups: List(target_group_table.TargetGroup),
  subject subject: Subject,
) -> Verdict {
  prerequisite.check(
    prerequisite: loaded(conditions: [#(44, 1, 0, group)], groups:),
    subject:,
  )
}

fn creature_member(
  group group: Int,
  groups groups: List(target_group_table.TargetGroup),
  creature creature: Int,
) -> Verdict {
  member_verdict(
    group:,
    groups:,
    subject: unit(first: NonPlayer(creature2_id: creature)),
  )
}

pub fn type_44_passes_comparison_1_for_a_member_and_2_for_a_non_member_and_fails_any_other_test() -> Nil {
  use <- owned_test.run(5000)
  let groups = [group(id: 307, type_: 1, words: [5006, 5007])]
  let across = fn(value, creature, object) {
    list.map([0, 1, 2, 3, 4, 5, 6, 7], fn(comparison) {
      prerequisite.check(
        prerequisite: loaded(
          conditions: [#(44, comparison, object, value)],
          groups:,
        ),
        subject: unit(first: NonPlayer(creature2_id: creature)),
      )
    })
  }
  assert across(307, 5006, 0)
    == [Fails, Passes, Fails, Fails, Fails, Fails, Fails, Fails]
    as "0x14049ee40: comparison 1 passes a member and every other comparison but 2 fails it"
  assert across(307, 100, 0)
    == [Fails, Fails, Passes, Fails, Fails, Fails, Fails, Fails]
    as "comparison 2 passes a non-member and no other does"
  assert across(0, 5006, 0)
    == [Fails, Fails, Fails, Fails, Fails, Fails, Fails, Fails]
    as "a value of 0 fails every comparison, comparison 2 too (0x14049ee40 returns false before it tests)"
  assert across(99_999, 5006, 0)
    == [Fails, Fails, Passes, Fails, Fails, Fails, Fails, Fails]
    as "a value that names no row is a non-member (0x1403b4a20 gives 0x59), so comparison 2 passes it"
  assert across(307, 5006, 17_926) == across(307, 5006, 0)
    as "the objectId is not read: 17926, the one the table holds, gives the verdicts of 0 for a member"
  assert across(307, 100, 17_926) == across(307, 100, 0)
    as "and for a non-member"
}

pub fn type_44_on_a_creature_group_is_decided_by_the_creature_id_of_the_first_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let groups = [
    group(id: 10_538, type_: 1, words: [62_550, 62_554]),
    group(id: 100, type_: 2, words: [100]),
    group(id: 101, type_: 1, words: [0, 62_550]),
  ]
  let in_10538 = creature_member(group: 10_538, groups:, creature: _)
  assert list.map([62_550, 62_554, 62_551, 100], in_10538)
    == [Passes, Passes, Fails, Fails]
    as "a type 1 group is a member for a creature one of its words names: group 10538 names 62550 and 62554"
  assert member_verdict(
      group: 10_538,
      groups:,
      subject: unit(first: TheChecker),
    )
    == Fails
    as "a player is creature 0, which no word of a type 1 group names"
  assert member_verdict(
      group: 10_538,
      groups:,
      subject: unit(first: OtherPlayer),
    )
    == Fails
    as "another player is creature 0 too"
  assert member_verdict(group: 101, groups:, subject: unit(first: TheChecker))
    == Fails
    as "a zero word is skipped, not equal to a player's creature 0"
  assert member_verdict(group: 100, groups:, subject: unit(first: TheChecker))
    == Passes
    as "a type 2 group naming 100 holds the checker: creature 0 is not 100"
  assert member_verdict(group: 100, groups:, subject: unit(first: OtherPlayer))
    == Passes
    as "and another player"
  assert creature_member(group: 100, groups:, creature: 100) == Fails
    as "and not creature 100"
  assert member_verdict(
      group: 10_538,
      groups:,
      subject: unit(first: UnknownUnit),
    )
    == NotRead(prerequisite_type: 44)
    as "a unit the check cannot name is not read: the client would test its creature"
}

pub fn type_44_on_a_faction_group_reads_the_current_faction_the_subject_holds_test() -> Nil {
  use <- owned_test.run(5000)
  let groups = [
    group(id: 1879, type_: 3, words: [876, 994]),
    group(id: 1880, type_: 4, words: [876, 994]),
  ]
  let in_group = fn(group, current) {
    member_verdict(
      group:,
      groups:,
      subject: creature_in_faction(creature: 5006, current:),
    )
  }
  assert list.map([876, 994, 1, 0], in_group(1879, _))
    == [Passes, Passes, Fails, Fails]
    as "a type 3 group is a member for a current faction one of its words names: group 1879 names 876 and 994"
  assert list.map([876, 994, 1, 0], in_group(1880, _))
    == [Fails, Fails, Passes, Passes]
    as "a type 4 group is the opposite"
  assert member_verdict(
      group: 1879,
      groups:,
      subject: Subject(
        ..creature_in_faction(creature: 5006, current: 1),
        factions: Some(Factions(current: 1, base: 876)),
      ),
    )
    == Fails
    as "the base faction 876 does not make the unit a member: the current faction is read"
  assert member_verdict(
      group: 1879,
      groups:,
      subject: unit(first: NonPlayer(creature2_id: 5006)),
    )
    == NotRead(prerequisite_type: 44)
    as "a subject that holds no faction cannot tell: a faction group is not read for it"
}

pub fn type_44_walks_types_10_and_11_as_the_client_does_and_skips_the_groups_own_id_test() -> Nil {
  use <- owned_test.run(5000)
  let groups = [
    group(id: 1, type_: 1, words: [5]),
    group(id: 2, type_: 1, words: [6]),
    group(id: 3, type_: 3, words: [200]),
    // Any of two creature groups, all of a creature group and a faction group.
    group(id: 11, type_: 11, words: [1, 2]),
    group(id: 10, type_: 10, words: [1, 3]),
    // The group's own id among its words.
    group(id: 12, type_: 10, words: [12, 1]),
    group(id: 13, type_: 11, words: [13]),
    group(id: 14, type_: 11, words: [14, 2]),
    // A sub-group with no row.
    group(id: 15, type_: 10, words: [1, 99_999]),
    group(id: 16, type_: 11, words: [99_999, 1]),
    // Five groups deep: any, all, any, all, then a creature group.
    group(id: 21, type_: 11, words: [22]),
    group(id: 22, type_: 10, words: [23]),
    group(id: 23, type_: 11, words: [24]),
    group(id: 24, type_: 10, words: [1]),
    // A group that names itself through another.
    group(id: 31, type_: 11, words: [32]),
    group(id: 32, type_: 11, words: [31]),
    group(id: 33, type_: 11, words: [34, 1]),
    group(id: 34, type_: 11, words: [33]),
  ]
  let creature_in = fn(group, creature) {
    creature_member(group:, groups:, creature:)
  }
  assert list.map([5, 6, 7], creature_in(11, _)) == [Passes, Passes, Fails]
    as "type 11 is a member when any sub-group names the unit"
  assert member_verdict(
      group: 10,
      groups:,
      subject: creature_in_faction(creature: 5, current: 200),
    )
    == Passes
    as "type 10 is a member when every sub-group names the unit"
  assert member_verdict(
      group: 10,
      groups:,
      subject: creature_in_faction(creature: 5, current: 1),
    )
    == Fails
    as "and not when one does not: the faction group"
  assert member_verdict(
      group: 10,
      groups:,
      subject: creature_in_faction(creature: 6, current: 200),
    )
    == Fails
    as "and not when the other does not: the creature group"
  assert creature_in(12, 5) == Passes
    as "type 10 skips its own id among its words, and the one sub-group names the unit"
  assert creature_in(12, 6) == Fails as "and the sub-group decides alone"
  assert creature_in(13, 5) == Fails
    as "type 11 with only its own id has no sub-group, so it is no member"
  assert list.map([5, 6, 7], creature_in(14, _)) == [Fails, Passes, Fails]
    as "type 11 skips its own id and finds the other sub-group"
  assert creature_in(15, 5) == Fails
    as "type 10 over a sub-group with no row is no member: a missing row is a non-member"
  assert creature_in(16, 5) == Passes
    as "type 11 over a missing row and a sub-group that names the unit is a member"
  assert list.map([5, 6], creature_in(21, _)) == [Passes, Fails]
    as "five groups deep, the leaf decides"
  assert creature_in(31, 5) == Fails
    as "a group that names itself through another ends as no member (the client would not return)"
  assert creature_in(33, 5) == Passes
    as "a group on a path that names itself still holds a unit another of its words names"
}

pub fn a_type_44_gate_is_loaded_with_the_group_tree_it_names_and_through_a_type_11_nest_test() -> Nil {
  use <- owned_test.run(5000)
  let groups = [group(id: 307, type_: 1, words: [5006, 5007])]
  let direct = [support.row(id: 1, flags: 0, conditions: [#(44, 1, 0, 307)])]
  let verdicts = fn(rows, id, creature) {
    let assert Ok(loaded) = support.load_with_groups(id:, rows:, groups:)
      as "the rows held in memory load"
    prerequisite.check(
      prerequisite: loaded,
      subject: unit(first: NonPlayer(creature2_id: creature)),
    )
  }
  assert list.map([5006, 5007, 100], verdicts(direct, 1, _))
    == [Passes, Passes, Fails]
    as "the row (44, 1, 0, 307) loads with group 307's tree: creatures 5006 and 5007 are members"
  let nested = [
    support.row(id: 2, flags: 0, conditions: [#(11, 1, 1, 0)]),
    ..direct
  ]
  assert list.map([5006, 5007, 100], verdicts(nested, 2, _))
    == [Passes, Passes, Fails]
    as "the same row behind a type 11 nest loads with its tree too"
  let negated = [
    support.row(id: 2, flags: 0, conditions: [#(11, 2, 1, 0)]),
    ..direct
  ]
  assert list.map([5006, 100], verdicts(negated, 2, _)) == [Fails, Passes]
    as "and under comparison 2 of the nest the verdict is negated"
  let unnamed = [
    support.row(id: 1, flags: 0, conditions: [#(44, 1, 0, 99_999)]),
    support.row(id: 3, flags: 0, conditions: [#(44, 2, 0, 99_999)]),
  ]
  assert verdicts(unnamed, 1, 5006) == Fails
    as "a value that names no TargetGroup row loads, as a non-member: comparison 1 fails"
  assert verdicts(unnamed, 3, 5006) == Passes as "and comparison 2 passes"
  assert support.load_with_groups(id: 9, rows: direct, groups:)
    == Error(prerequisite.NoPrerequisiteRow(id: PrerequisiteId(9)))
    as "a row the table lacks is still the load's error"
  let nesting_a_missing_row = [
    support.row(id: 4, flags: 0, conditions: [#(11, 1, 777, 0)]),
  ]
  assert verdicts(nesting_a_missing_row, 4, 5006) == Fails
    as "and a nested id with no row still fails the check without failing the load, as before"
}

pub fn a_type_44_tree_that_reads_a_creature_set_or_a_unit_race_stays_unread_with_its_type_test() -> Nil {
  use <- owned_test.run(5000)
  let groups = [
    group(id: 1, type_: 1, words: [5006]),
    group(id: 1808, type_: 11, words: [1809, 1]),
    group(id: 1809, type_: 9, words: [22_680]),
    group(id: 12_512, type_: 12, words: [170]),
    group(id: 12_513, type_: 13, words: [170]),
    group(id: 5, type_: 5, words: [3]),
    group(id: 6, type_: 6, words: [3]),
    group(id: 7, type_: 7, words: [5]),
    group(id: 8, type_: 8, words: [5]),
    group(id: 90, type_: 11, words: [12_512]),
    group(id: 91, type_: 10, words: [1, 1809]),
    group(id: 3, type_: 3, words: [876]),
  ]
  let gate = fn(group) { loaded(conditions: [#(44, 1, 0, group)], groups:) }
  // A type 4 condition on the same row reads the unit's own state, so the row is the
  // creature's to check when the type 44 beside it reads only who the unit is.
  let with_state = fn(group) {
    loaded(conditions: [#(44, 1, 0, group), #(4, 1, 0, 876)], groups:)
  }
  list.each([1809, 12_512, 12_513, 5, 6, 7, 8, 1808, 90, 91], fn(group) {
    assert prerequisite.unread_types(prerequisite: gate(group)) == [44]
      as "a tree that reads a creature set, a UnitRace, a race or a class stays unread with its type"
    assert !prerequisite.checked_by_creature(prerequisite: with_state(group))
      as "and the creature does not check it: it is left to the caster"
  })
  assert prerequisite.unread_types(prerequisite: gate(1)) == []
    as "a tree of creature words is read"
  assert prerequisite.unread_types(prerequisite: gate(3)) == []
    as "and so is a tree of faction words"
  assert prerequisite.unread_types(prerequisite: gate(99_999)) == []
    as "and a value that names no row, which is no member"
  assert prerequisite.checked_by_creature(prerequisite: with_state(1))
    as "a type 44 of creature words reads who the unit is: the type 4 beside it is the state the creature holds"
  assert !prerequisite.checked_by_creature(prerequisite: gate(1))
    as "a gate of who the unit is alone stays with the caster"
  assert prerequisite.checked_by_creature(prerequisite: gate(3))
    as "a type 44 of faction words reads the unit's own faction, so the creature checks it"
  assert prerequisite.checked_by_creature(prerequisite: with_state(3))
    as "and beside a type 4"
}
