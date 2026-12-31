//// Prerequisite type 12, the unit's death state (`genesis_prime/shared/quest/prerequisite`).
//// Expected values come from these places.
//// - The client's evaluator `0x1404a2100`, case 12, which calls `0x14049c800`
////   (`Prerequisite.prerequisiteTypeId.12`): the flag is 1 when the first unit's word 0x250 or
////   word 0x254 is not zero or its unit type (word 0x80) is 0x17 (a ghost), else 0;
////   comparison 1 passes when the flag equals the condition's value (word 0xc), 2 when it
////   differs, any other fails; the objectId (word 8) is not read; no test of a missing unit.
//// - `SetUnitDead` `0x14045ec90` writes both words, and `Unit:IsDead` (`LuaUnitIsDead`
////   `0x1406535f0`) returns the word 0x250: so a dead unit's flag is 1 and a living one's 0.
////   `InitUnitFromCreate` `0x140457bc5` (stored at `0x140457bce`) sets word 0x250 when a unit
////   is created with no health.
//// - Spell4.spell4ConditionsIdCaster: the client's own dead-caster check reads the same word
////   0x250 (`CheckCastCaster` `0x1403afb10`, `cmp [rsi+0x250]`).
//// - A subject that holds no death state is `NotRead`, which is a guess of the server's: the
////   client fails on a missing unit by reading null, and the server has no such case in the
////   rows it plans.

import genesis_prime/shared/quest/prerequisite.{
  type Subject, Fails, NotRead, Passes, Subject,
}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/sight/player_state.{PlayerState}
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import shared/quest/prerequisite_support as support
import support/player_state_support
import support/quest_support
import tools/owned_test
import unit/cast/cast_support

/// A subject that holds this death state and nothing else.
fn flagged(dead dead: Option(Bool)) -> Subject {
  Subject(..support.holding(held: [], second_unit: None), dead:)
}

/// The condition of type 12 on this relation, objectId and value.
fn condition(
  relation relation: Int,
  object_id object_id: Int,
  value value: Int,
) -> #(Int, Int, Int, Int) {
  #(12, relation, object_id, value)
}

pub fn death_state_compares_the_flag_by_each_relation_test() -> Nil {
  use <- owned_test.run(5000)
  // #(relation, value, verdict for a living unit, verdict for a dead unit)
  [
    #(1, 0, Passes, Fails),
    #(1, 1, Fails, Passes),
    #(2, 0, Fails, Passes),
    #(2, 1, Passes, Fails),
  ]
  |> list.each(fn(row) {
    let #(relation, value, living, dead) = row
    assert support.verdict(
        condition: condition(relation:, object_id: 0, value:),
        subject: flagged(dead: Some(False)),
      )
      == living
      as "a living unit's flag is 0: relation 1 passes a value of 0, relation 2 a value of 1"
    assert support.verdict(
        condition: condition(relation:, object_id: 0, value:),
        subject: flagged(dead: Some(True)),
      )
      == dead
      as "a dead unit's flag is 1: relation 1 passes a value of 1, relation 2 a value of 0"
  })
  // The client fails any other relation, whatever the flag and the value.
  list.each([0, 3, 4, 5, 6, 7], fn(relation) {
    list.each([Some(False), Some(True)], fn(dead) {
      list.each([0, 1], fn(value) {
        assert support.verdict(
            condition: condition(relation:, object_id: 0, value:),
            subject: flagged(dead:),
          )
          == Fails
          as "a relation other than 1 and 2 fails (0x14049c800)"
      })
    })
  })
}

pub fn death_state_ignores_the_object_id_test() -> Nil {
  use <- owned_test.run(5000)
  // The objectIds the client's Prerequisite table holds for type 12 include 0, 1143 and 45585.
  list.each([Some(False), Some(True)], fn(dead) {
    list.each([1, 2], fn(relation) {
      list.each([0, 1], fn(value) {
        let verdicts =
          list.map([0, 1143, 45_585], fn(object_id) {
            support.verdict(
              condition: condition(relation:, object_id:, value:),
              subject: flagged(dead:),
            )
          })
        assert !list.contains(verdicts, NotRead(prerequisite_type: 12))
          as "a held flag decides the condition for every objectId"
        assert list.unique(verdicts)
          == [
            support.verdict(
              condition: condition(relation:, object_id: 0, value:),
              subject: flagged(dead:),
            ),
          ]
          as "the objectId is not read: one verdict for every objectId"
      })
    })
  })
}

pub fn death_state_without_a_held_flag_is_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  assert prerequisite.is_read(type_id: 12)
    as "the server decodes type 12, so the answer below is the missing flag's"
  assert support.verdict(
      condition: condition(relation: 1, object_id: 0, value: 0),
      subject: flagged(dead: None),
    )
    == NotRead(prerequisite_type: 12)
    as "a subject that holds no death state is not decided, which is not a pass"
}

pub fn the_casters_subject_carries_the_casters_death_flag_test() -> Nil {
  use <- owned_test.run(5000)
  let living = cast_support.caster()
  let dead = cast_state.Caster(..living, dead: True)
  let living_subject =
    cast_tick.subject_of(cast: cast_state.new(), caster: living)
  let dead_subject = cast_tick.subject_of(cast: cast_state.new(), caster: dead)
  assert living_subject.dead == Some(False)
    as "a living caster's subject holds a flag of 0"
  assert dead_subject.dead == Some(True)
    as "a dead caster's subject holds a flag of 1"
  let must_be_dead = support.single(id: 1, condition: #(12, 1, 0, 1))
  let must_be_living = support.single(id: 2, condition: #(12, 1, 0, 0))
  assert prerequisite.check(prerequisite: must_be_dead, subject: dead_subject)
    == Passes
    as "a gate of value 1 passes the dead caster"
  assert prerequisite.check(prerequisite: must_be_dead, subject: living_subject)
    == Fails
    as "a gate of value 1 fails the living caster"
  assert prerequisite.check(
      prerequisite: must_be_living,
      subject: living_subject,
    )
    == Passes
    as "a gate of value 0 passes the living caster"
  assert prerequisite.check(prerequisite: must_be_living, subject: dead_subject)
    == Fails
    as "a gate of value 0 fails the dead caster"
}

pub fn a_struck_players_subject_carries_the_players_alive_flag_test() -> Nil {
  use <- owned_test.run(5000)
  // The caster's picture holds player 9 dead and player 10 alive (`PlayerState.alive`).
  let caster =
    cast_state.Caster(
      ..cast_support.caster(),
      other_players: dict.from_list([
        #(9, PlayerState(..player_state_support.a_player(), alive: False)),
        #(10, player_state_support.a_player()),
      ]),
    )
  let struck = fn(unit_id) {
    cast_tick.struck_subject(
      cast: cast_state.new(),
      caster:,
      primary_target: unit_id,
      poses: dict.new(),
      indexes: dict.new(),
      units: dict.new(),
    )
  }
  assert struck(9).dead == Some(True)
    as "a struck player whose alive flag is False holds a flag of 1"
  assert struck(10).dead == Some(False)
    as "a struck player whose alive flag is True holds a flag of 0"
  assert struck(11).dead == None
    as "a unit the caster's picture holds no player for holds no flag"
  let must_be_dead = support.single(id: 1, condition: #(12, 1, 0, 1))
  assert prerequisite.check(prerequisite: must_be_dead, subject: struck(9))
    == Passes
    as "the gate is decided from the player's flag, not left unread for a player known by its place"
  assert prerequisite.check(prerequisite: must_be_dead, subject: struck(11))
    == NotRead(prerequisite_type: 12)
    as "a unit with no held flag leaves the gate unread"
}

pub fn a_struck_creatures_subject_carries_the_creatures_dead_flag_test() -> Nil {
  use <- owned_test.run(5000)
  // The caster's picture holds creature 20 dead and creature 21 alive (`ShownCreature.alive`).
  let caster =
    cast_state.Caster(
      ..cast_support.caster(),
      creatures_dead: dict.from_list([#(20, True), #(21, False)]),
    )
  let struck = fn(unit_id) {
    cast_tick.struck_subject(
      cast: cast_state.new(),
      caster:,
      primary_target: unit_id,
      poses: dict.new(),
      indexes: dict.new(),
      units: dict.new(),
    )
  }
  assert struck(20).dead == Some(True)
    as "a struck creature the picture shows dead holds a flag of 1"
  assert struck(21).dead == Some(False)
    as "a struck creature the picture shows alive holds a flag of 0"
  assert struck(22).dead == None
    as "a unit the picture holds no creature or player for holds no flag"
  let must_be_living = support.single(id: 1, condition: #(12, 1, 0, 0))
  assert prerequisite.check(prerequisite: must_be_living, subject: struck(21))
    == Passes
    as "a gate of value 0 passes a living creature"
  assert prerequisite.check(prerequisite: must_be_living, subject: struck(20))
    == Fails
    as "a gate of value 0 fails a dead creature"
  assert prerequisite.check(prerequisite: must_be_living, subject: struck(22))
    == NotRead(prerequisite_type: 12)
    as "a unit with no held flag leaves the gate unread"
}

pub fn a_pressed_units_subject_carries_the_units_dead_flag_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = cast_support.caster()
  let pressed = fn(dead) {
    cast_tick.target_subject_of(
      cast: cast_state.new(),
      caster:,
      unit_id: 20,
      creature_id: 15_727,
      faction_id: 0,
      checklist_index: 0,
      in_combat: False,
      dead:,
      cc_states: [],
      place: caster.place,
    )
  }
  assert pressed(False).dead == Some(False)
    as "a press on a living unit holds a flag of 0"
  assert pressed(True).dead == Some(True)
    as "a press on a dead unit holds a flag of 1"
  let must_be_living = support.single(id: 1, condition: #(12, 1, 0, 0))
  let must_be_dead = support.single(id: 2, condition: #(12, 1, 0, 1))
  assert prerequisite.check(
      prerequisite: must_be_living,
      subject: pressed(False),
    )
    == Passes
    as "a press on a living target passes a gate of value 0"
  assert prerequisite.check(prerequisite: must_be_dead, subject: pressed(False))
    == Fails
    as "a press on a living target fails a gate of value 1"
  assert prerequisite.check(prerequisite: must_be_dead, subject: pressed(True))
    == Passes
    as "a press on a dead target passes a gate of value 1"
}

pub fn a_held_flag_decides_the_gate_of_a_subject_known_by_its_place_test() -> Nil {
  use <- owned_test.run(5000)
  // `with_death` alone, with no health set before it: the flag is held, so the gate is decided.
  let origin = support.pose(x: 0.0, z: 0.0, yaw: 0.0)
  let struck =
    support.struck(
      first: Some(origin),
      second: origin,
      player: support.player(),
      quests: quest_support.view_of(rows: []),
    )
  let must_be_dead = support.single(id: 1, condition: #(12, 1, 0, 1))
  assert prerequisite.check(
      prerequisite: must_be_dead,
      subject: prerequisite.with_death(subject: struck, dead: True),
    )
    == Passes
    as "a held flag decides the gate whether or not the subject holds a health"
  assert prerequisite.check(prerequisite: must_be_dead, subject: struck)
    == NotRead(prerequisite_type: 12)
    as "a subject known by its place alone, with no flag, leaves the gate unread"
}
