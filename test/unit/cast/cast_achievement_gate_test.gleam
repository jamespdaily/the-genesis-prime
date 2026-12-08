//// The unit's side of prerequisite types 7 (`Achievement`) and 201 (`Achievement object`): the
//// unit holds no achievement entries, so a gate the unit rules ask on them stays not read, and the
//// character's rule that reads the entries does not change it. Expected values come from these
//// places.
//// - `0x14049f770` and `0x14049f810`: both types read the entries the client's own manager holds,
////   which are the ones the server sent in 0x00AE and 0x00AF (`opcode.0xae`); the manager is the
////   character's, and the unit's rules (a cast's CasterCast and TargetCast, a creature's
////   visibility) are asked by the unit, which holds none.
//// - The server's choice (the cast module's doc): a condition of a type the server does not read
////   refuses a press with the check's result (151 for CasterCast, 281 for TargetCast) and one
////   warning for the spell; the visibility of a creature behind a condition it does not read stays
////   shown (`visibility.hidden`: only a failed prerequisite hides).
//// - The client's rows, as `gleam run -m tools/table_rows -- Prerequisite <id>` prints them:
////   Prerequisite 8943, the visibility of Creature2 26263, is `7, comparison 1, Achievement
////   1386, value 1`.

import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/spell/spell_plan.{
  type Spell, CastGate, NoCasterCast, Spell,
}
import genesis_prime/unit/cast/state as cast_state
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import shared/quest/prerequisite_support as prerequisites
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support

/// The bag index of base 1 (`cast_support.abilities`).
const gated_bag = 8

/// The FILETIME of a completion, a time that is not 0.
const done = 133_800_000_000_000_000

/// A spell of base 1 with these cast conditions.
fn gated(
  caster_cast caster_cast: spell_plan.CasterCast,
  target_cast target_cast: option.Option(Prerequisite),
) -> Spell {
  Spell(..support.child(spell4_id: 5001, base: 1), caster_cast:, target_cast:)
}

/// What a press of the spell by a caster in combat writes, and a second press at a later moment:
/// the refusal results of each, the warnings of the first and the lines of the second.
fn pressed_twice(spell spell: Spell) -> #(List(Int), Int, List(Int), Int) {
  let plans = support.plans_with(spell:)
  let caster = support.caster_in_combat(in_combat: True)
  let #(state, first) =
    support.press_by(
      plans:,
      state: cast_state.new(),
      caster:,
      bag: gated_bag,
      at: 1000,
    )
  let #(_, second) =
    support.press_by(plans:, state:, caster:, bag: gated_bag, at: 1100)
  #(
    support.refusal_results(effects: first),
    list.length(
      list.filter(support.logs(effects: first), fn(line) {
        line.0 == LogWarning
      }),
    ),
    support.refusal_results(effects: second),
    list.length(support.logs(effects: second)),
  )
}

pub fn unit_side_types_7_and_201_stay_not_read_test() -> Nil {
  use <- owned_test.run(60_000)
  // Prerequisite 4585 stands for one row of type 7 on Achievement 1126 and one of type 201 on its
  // bit 0, each a gate the unit asks.
  let rows = [
    #(7, prerequisites.single(id: 4585, condition: #(7, 1, 1126, 1))),
    #(201, prerequisites.single(id: 4586, condition: #(201, 1, 1126, 0))),
  ]
  list.each(rows, fn(row) {
    let #(type_id, gate) = row
    let caster_gate =
      pressed_twice(spell: gated(
        caster_cast: CastGate(prerequisite: gate),
        target_cast: None,
      ))
    assert caster_gate == #([151], 1, [151], 0)
      as "a CasterCast gate on the type refuses 151 with one warning at the first press and none at the second: the unit holds no entries"
    let target_gate =
      pressed_twice(spell: gated(
        caster_cast: NoCasterCast,
        target_cast: Some(gate),
      ))
    assert target_gate == #([281], 1, [281], 0)
      as "and a TargetCast gate refuses 281 in the same way"
    // The character's rule asks the same row of the entries it holds and decides it.
    let entries = [#(1126, 1, 0, done)]
    assert prerequisite.check(
        prerequisite: gate,
        subject: prerequisites.with_achievements(
          subject: prerequisites.holding(held: [], second_unit: None),
          entries:,
        ),
      )
      == prerequisite.Passes
      as {
        "the character that holds Achievement 1126 complete passes the type "
        <> int.to_string(type_id)
        <> " row"
      }
  })
}

pub fn creature_visibility_on_type_7_is_unchanged_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 26263 shows only while Prerequisite 8943 does not fail. The unit's subject holds no
  // entries, so the check is not read, which does not hide the creature.
  let tables = fixture_tables.shared()
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(8943),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the client's rows hold Prerequisite 8943"
  let unit = prerequisites.holding(held: [], second_unit: None)
  assert prerequisite.check_for_visibility(prerequisite: gate, subject: unit)
    == prerequisite.NotRead(prerequisite_type: 7)
    as "a unit subject reads the type as not read"
  assert visibility.hidden([gate], unit) == set.new()
    as "so the creature stays shown"
  // The character's rule decides the same row from the entries it holds.
  let character =
    prerequisites.with_achievements(subject: unit, entries: [
      #(1386, 0, 0, 0),
    ])
  assert prerequisite.check(prerequisite: gate, subject: character)
    == prerequisite.Fails
    as "a character that does not hold Achievement 1386 complete fails the row"
}
