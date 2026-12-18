//// Prerequisite types 56 and 77, the unit's crowd-control states (`genesis_prime/shared/quest/prerequisite`).
//// Expected values come from these places.
//// - The client's evaluator `0x1404a2100`, cases 56 and 77 (`Prerequisite.prerequisiteTypeId.56`
////   and `.77`): the first unit has a 28-entry table (`0x14045d440.count`: an entry is the count
////   of effects that hold the state, set while it is above 0). Type 56 asks whether entry `value`
////   is set, a value of 28 or more counting as not set; type 77 asks whether any entry is set and
////   reads neither the value nor the objectId. Comparison 1 passes when set, 2 when not set, any
////   other fails; the objectId (word 8) is not read.
//// - A subject that holds no table is `NotRead`, which is a guess of the server's: the client
////   fails on a missing unit by reading null, and the server has no such case in the rows it
////   plans.
//// - What the table holds is the server's list of state numbers (`Unit.CodeEnumCCState`); a
////   picture's `held` list is the viewer's own list of 0x87f without a later 0x880
////   (`0x14045d9c0` lowers the count).

import genesis_prime/data/message/crowd_control_state
import genesis_prime/shared/quest/prerequisite.{
  type Subject, Fails, NotRead, Passes, Subject,
}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/sight/held_state
import genesis_prime/unit/sight/player_state.{PlayerState}
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import shared/quest/prerequisite_support as support
import support/player_state_support
import tools/owned_test
import unit/cast/cast_support

/// A subject that holds this crowd-control table and nothing else.
fn holding(states states: Option(List(Int))) -> Subject {
  Subject(..support.holding(held: [], second_unit: None), cc_states: states)
}

/// The condition of type 56 on this comparison, objectId and value.
fn entry(
  comparison comparison: Int,
  object_id object_id: Int,
  value value: Int,
) -> #(Int, Int, Int, Int) {
  #(56, comparison, object_id, value)
}

/// The condition of type 77 on this comparison, objectId and value.
fn any_entry(
  comparison comparison: Int,
  object_id object_id: Int,
  value value: Int,
) -> #(Int, Int, Int, Int) {
  #(77, comparison, object_id, value)
}

/// The verdict a table of states gives for each comparison, given whether the entry
/// (or, for type 77, any entry) is set: 1 passes a set entry, 2 passes an unset one, and
/// every other comparison fails.
fn by_comparison(set set: Bool) -> List(#(Int, prerequisite.Verdict)) {
  [
    #(0, Fails),
    #(1, case set {
      True -> Passes
      False -> Fails
    }),
    #(2, case set {
      True -> Fails
      False -> Passes
    }),
    #(3, Fails),
    #(4, Fails),
    #(7, Fails),
  ]
}

pub fn cc_state_compares_the_entry_by_each_comparison_test() -> Nil {
  use <- owned_test.run(5000)
  // #(held states, value, whether entry `value` is set)
  [
    #([], 0, False),
    #([], 2, False),
    #([], 27, False),
    #([2], 1, False),
    #([2], 2, True),
    #([2], 3, False),
    #([2], 27, False),
    #([27], 26, False),
    #([27], 27, True),
    #([0, 21], 21, True),
    #([0, 21], 0, True),
    #([0, 21], 2, False),
  ]
  |> list.each(fn(row) {
    let #(held, value, set) = row
    list.each(by_comparison(set:), fn(expected) {
      let #(comparison, verdict) = expected
      assert support.verdict(
          condition: entry(comparison:, object_id: 0, value:),
          subject: holding(states: Some(held)),
        )
        == verdict
        as "comparison 1 passes a held entry, 2 an entry not held, any other fails (0x1404a2100 case 56)"
    })
  })
}

pub fn cc_state_of_28_or_more_is_not_set_test() -> Nil {
  use <- owned_test.run(5000)
  // The client counts a value of 28 or more as an unset entry, so a table that holds
  // every state still reads not set there.
  let every_state =
    list.index_map(list.repeat(0, times: 28), fn(_, index) { index })
  list.each([28, 29, 255], fn(value) {
    assert support.verdict(
        condition: entry(comparison: 1, object_id: 0, value:),
        subject: holding(states: Some(every_state)),
      )
      == Fails
      as "comparison 1 fails for a value of 28 or more"
    assert support.verdict(
        condition: entry(comparison: 2, object_id: 0, value:),
        subject: holding(states: Some(every_state)),
      )
      == Passes
      as "comparison 2 passes for a value of 28 or more"
  })
}

pub fn cc_state_ignores_the_object_id_test() -> Nil {
  use <- owned_test.run(5000)
  // The objectIds the client's Prerequisite table holds for type 56 include 0, 38 and 15159.
  list.each([Some([]), Some([2])], fn(held) {
    list.each([1, 2], fn(comparison) {
      let verdicts =
        list.map([0, 38, 15_159], fn(object_id) {
          support.verdict(
            condition: entry(comparison:, object_id:, value: 2),
            subject: holding(states: held),
          )
        })
      assert !list.contains(verdicts, NotRead(prerequisite_type: 56))
        as "a held table decides the condition for every objectId"
      assert list.unique(verdicts) == [Passes]
        || list.unique(verdicts) == [Fails]
        as "the objectId is not read: one verdict for every objectId"
    })
  })
}

pub fn cc_state_without_a_held_table_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  assert prerequisite.is_read(type_id: 56) && prerequisite.is_read(type_id: 77)
    as "the server decodes types 56 and 77, so the answers below are the missing table's"
  assert support.verdict(
      condition: entry(comparison: 1, object_id: 0, value: 2),
      subject: holding(states: None),
    )
    == NotRead(prerequisite_type: 56)
    as "a subject that holds no table is not decided for type 56, which is not a pass"
  assert support.verdict(
      condition: any_entry(comparison: 2, object_id: 0, value: 0),
      subject: holding(states: None),
    )
    == NotRead(prerequisite_type: 77)
    as "and not for type 77"
}

pub fn any_cc_state_is_set_by_any_held_entry_test() -> Nil {
  use <- owned_test.run(5000)
  // #(held states, whether any entry is set)
  [#([], False), #([0], True), #([27], True), #([2, 21], True)]
  |> list.each(fn(row) {
    let #(held, any_set) = row
    list.each(by_comparison(set: any_set), fn(expected) {
      let #(comparison, verdict) = expected
      // The value and the objectId are not read: the table's own values are 0, 2 and 9, and
      // its objectIds 0 and 15159.
      list.each([0, 2, 9], fn(value) {
        list.each([0, 15_159], fn(object_id) {
          assert support.verdict(
              condition: any_entry(comparison:, object_id:, value:),
              subject: holding(states: Some(held)),
            )
            == verdict
            as "comparison 1 passes when any entry is set, 2 when none is, any other fails (0x1404a2100 case 77)"
        })
      })
    })
  })
}

/// The unit ids and the verdicts a gate of type 56 gives for a struck unit.
fn struck(caster caster: cast_state.Caster, unit_id unit_id: Int) -> Subject {
  cast_tick.struck_subject(
    cast: cast_state.new(),
    caster:,
    primary_target: unit_id,
    poses: dict.new(),
    indexes: dict.new(),
    units: dict.new(),
  )
}

pub fn a_struck_creatures_subject_carries_the_states_the_picture_holds_test() -> Nil {
  use <- owned_test.run(5000)
  // The caster's picture holds creature 20 under Snare (21) and Root (2), and creature 21
  // under no state (`shown.held_creatures_of`).
  let caster =
    cast_state.Caster(
      ..cast_support.caster(),
      creatures_held: dict.from_list([#(20, [21, 2]), #(21, [])]),
    )
  let snared = support.single(id: 1, condition: entry(1, 0, 21))
  let not_snared = support.single(id: 2, condition: entry(2, 0, 21))
  assert struck(caster:, unit_id: 20).cc_states == Some([21, 2])
    as "a struck creature the picture holds states for carries them"
  assert struck(caster:, unit_id: 21).cc_states == Some([])
    as "a struck creature the picture shows free holds an empty table"
  assert struck(caster:, unit_id: 22).cc_states == None
    as "a unit the picture holds no creature or player for holds no table"
  assert prerequisite.check(
      prerequisite: snared,
      subject: struck(caster:, unit_id: 20),
    )
    == Passes
    as "value 21 is set on the snared creature"
  assert prerequisite.check(
      prerequisite: not_snared,
      subject: struck(caster:, unit_id: 20),
    )
    == Fails
    as "and comparison 2 reverses it"
  assert prerequisite.check(
      prerequisite: snared,
      subject: struck(caster:, unit_id: 21),
    )
    == Fails
    as "value 21 is not set on the free creature"
  assert prerequisite.check(
      prerequisite: snared,
      subject: struck(caster:, unit_id: 22),
    )
    == NotRead(prerequisite_type: 56)
    as "a unit with no table leaves the gate unread"
}

pub fn a_struck_players_subject_carries_the_states_the_picture_holds_test() -> Nil {
  use <- owned_test.run(5000)
  // The caster's picture holds player 9 under Snare (21) and player 10 under no state
  // (`PlayerState.held`).
  let caster =
    cast_state.Caster(
      ..cast_support.caster(),
      other_players: dict.from_list([
        #(
          9,
          PlayerState(
            ..player_state_support.a_player(),
            held: held_state.applied(
              held: [],
              state: crowd_control_state.Snare,
              instance_id: 1,
            ),
          ),
        ),
        #(10, player_state_support.a_player()),
      ]),
    )
  let snared = support.single(id: 1, condition: entry(1, 0, 21))
  let any_state = support.single(id: 2, condition: any_entry(1, 0, 0))
  assert struck(caster:, unit_id: 9).cc_states == Some([21])
    as "a struck player whose picture holds a Snare carries its number"
  assert struck(caster:, unit_id: 10).cc_states == Some([])
    as "a struck player whose picture holds no state carries an empty table"
  assert prerequisite.check(
      prerequisite: snared,
      subject: struck(caster:, unit_id: 9),
    )
    == Passes
    as "value 21 is set on the snared player"
  assert prerequisite.check(
      prerequisite: any_state,
      subject: struck(caster:, unit_id: 10),
    )
    == Fails
    as "type 77 comparison 1 fails a player that holds no state"
  assert prerequisite.check(
      prerequisite: snared,
      subject: struck(caster:, unit_id: 11),
    )
    == NotRead(prerequisite_type: 56)
    as "a unit with no table leaves the gate unread"
}
