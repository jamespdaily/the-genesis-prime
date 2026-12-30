//// The unit's side of prerequisite types 7 (`Achievement`) and 201 (`Achievement object`): a
//// gate is not read by a checker that holds no achievement entries, a unit's own checker reads
//// them from its copy of the character's, and the spell plan treats both types as not read on
//// the unit side. Expected values come from these places.
//// - `0x14049f770` and `0x14049f810`: both types read the entries the client's own manager holds,
////   which are the ones the server sent in 0x00AE and 0x00AF (`opcode.0xae`); the manager is the
////   character's, and the unit's rules (a cast's CasterCast and TargetCast, a creature's
////   visibility) are asked by the unit, which holds a copy of them.
//// - The server's choice (the cast module's doc): a condition of a type the server does not read
////   refuses a press with the check's result (151 for CasterCast, 281 for TargetCast) and one
////   warning for the spell; the visibility of a creature behind a condition it does not read stays
////   shown (`visibility.hidden`: only a failed prerequisite hides).
//// - The client's rows, as `gleam run -m tools/table_rows -- Prerequisite <id>` prints them:
////   Prerequisite 8943, the visibility of Creature2 26263, is `7, comparison 1, Achievement
////   1386, value 1`.

import character/world_entry_support
import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/spell/spell_plan.{type Spell, CastGate, NoCasterCast}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/player/prerequisite_player
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import shared/quest/prerequisite_support as prerequisites
import support/character_tables
import support/client_tables
import support/fixture_tables
import tools/coverage/gaps
import tools/owned_test
import unit/cast/cast_support as support
import unitest

/// The FILETIME of a completion, a time that is not 0.
const done = 133_800_000_000_000_000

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
      bag: support.gated_bag_index,
      at: 1000,
    )
  let #(_, second) =
    support.press_by(
      plans:,
      state:,
      caster:,
      bag: support.gated_bag_index,
      at: 1100,
    )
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

pub fn a_gate_on_types_7_and_201_is_not_read_without_entries_test() -> Nil {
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
      pressed_twice(spell: support.gated(
        caster_cast: CastGate(prerequisite: gate),
        target_cast: None,
      ))
    assert caster_gate == #([151], 1, [151], 0)
      as "a CasterCast gate on the type refuses 151 with one warning at the first press and none at the second: the caster holds no entries"
    let target_gate =
      pressed_twice(spell: support.gated(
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

pub fn creature_visibility_on_type_7_stays_shown_without_entries_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 26263 shows only while Prerequisite 8943 does not fail. A subject that holds no
  // entries leaves the check not read, which does not hide the creature.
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
    as "a subject without entries reads the type as not read"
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

/// What the plan answers for a spell of the client's tables, and what the unit side's checker
/// answers for the gate the plan names, as the connection holds it for the entered character.
fn plan_and_unit_check(
  spell4_id spell4_id: Int,
  gate_id gate_id: Int,
) -> #(Result(Spell, spell_plan.PlanError), prerequisite.Verdict) {
  let tables = client_tables.shared()
  let planned =
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id:,
      chain: [],
    )
  let #(_, entered) =
    world_entry_support.entry(
      tables: character_tables.shared(),
      character: world_entry_support.character(
        class: 4,
        faction: 166,
        level: 12,
      ),
    )
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(gate_id),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the client's rows hold the gate"
  let subject =
    prerequisite.of_wearer(
      factions: prerequisite.Factions(
        current: entered.unit.tail.faction_id,
        base: entered.unit.tail.base_faction_id,
      ),
      player: prerequisite_player.of(
        tables: character_tables.shared(),
        entered:,
      ),
      checker: prerequisite_player.checker_of(entered:),
    )
  #(planned, prerequisite.check(prerequisite: gate, subject:))
}

pub fn the_plan_refuses_the_spells_behind_a_type_7_apply_gate_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Each effect is a RavelSignal (type 81) behind an apply gate of type 7 that passes while an
  // achievement is not complete (comparison 1, value 0): Spell4 33659 on a target apply gate
  // (Prerequisite 22486, Achievement 3500), 50157 and 54649 on a caster apply gate (22512,
  // Achievement 3505). The unit's checker reads the gate from its copy, where the character
  // holds no such entry, so the check passes. The plan treats type 7 as not read on the unit
  // side, so it plans nothing of the spell.
  let answers =
    list.map(
      [#(33_659, 22_486), #(50_157, 22_512), #(54_649, 22_512)],
      fn(spell) {
        let #(spell4_id, gate_id) = spell
        let #(planned, checked) = plan_and_unit_check(spell4_id:, gate_id:)
        #(spell4_id, checked, result.replace(planned, Nil))
      },
    )
  assert answers
    == [
      #(
        33_659,
        prerequisite.Passes,
        Error(spell_plan.ApplyPrerequisiteNotRead(
          spell4_id: 33_659,
          effect_id: 125_947,
          prerequisite_type: 7,
        )),
      ),
      #(
        50_157,
        prerequisite.Passes,
        Error(spell_plan.ApplyPrerequisiteNotRead(
          spell4_id: 50_157,
          effect_id: 126_267,
          prerequisite_type: 7,
        )),
      ),
      #(
        54_649,
        prerequisite.Passes,
        Error(spell_plan.ApplyPrerequisiteNotRead(
          spell4_id: 54_649,
          effect_id: 129_619,
          prerequisite_type: 7,
        )),
      ),
    ]
    as "the unit's check reads each gate from its copy, and the plan still refuses the spell for the gate"
}

pub fn the_activate_rows_behind_a_type_7_gate_stay_planned_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4 40513 and 40620 hold an Activate row behind a type 7 apply gate. The plan has
  // never read an Activate row's apply gate, so both plan, as they did before types 7 and 201
  // were decoded.
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  list.each([40_513, 40_620], fn(spell4_id) {
    assert result.is_ok(
      spell_plan.spell_alone(tables:, sources:, spell4_id:, chain: []),
    )
      as { "Spell4 " <> int.to_string(spell4_id) <> " plans" }
  })
}

pub fn the_unit_side_gap_is_listed_by_the_measure_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  // The coverage measure counts types 7 and 201 as read, so what the unit side still leaves
  // undone is stated in entries of its own.
  let listed = fn(words: List(String)) {
    list.any(gaps.registry(), fn(entry) {
      list.all(words, string.contains(entry.missing, _))
    })
  }
  assert listed([
    "types 7 and 201 where the spell plan checks a gate",
    "refuses an effect row and a Proxy's press gate",
  ])
    as "the measure lists what the spell plan refuses behind types 7 and 201"
  assert listed([
    "the visibility of a creature behind types 7 or 201 at an entry",
    "shown until the unit's first step",
  ])
    as "the measure lists the creature shown before the unit's first step"
}
