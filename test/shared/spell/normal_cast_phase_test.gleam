//// The phases of the effect rows of a Normal cast (castMethod 0) with no SpellPhase row, as
//// the plans read them (`spell_plan.effects_by_spell`). The client's rows:
//// - Ricochet 41429 (94050, 94051), Bum Rush's buff 58502 (181020, 181022, 181023) and
////   Pulse Blast's tier 8 buff 42277 (95882), each phaseFlags 2 on a Normal cast.
//// - 47328's row 111129, phaseFlags 0.
//// - Pulse Blast 42276, a Multiphase spell (95881, phaseFlags 2), and the channels 48193
////   (113485, 30) and 43316 (187702, 2).
//// A Normal cast has one go, so a mask that names only later goes applies there
//// (`Spell4Effects.phaseFlags.normal`).

import genesis_prime/shared/spell/spell_plan
import gleam/dict
import gleam/list
import support/fixture_tables
import tools/owned_test

pub fn a_normal_cast_applies_every_row_with_a_phase_at_its_one_go_test() -> Nil {
  use <- owned_test.run(60_000)
  let effects = spell_plan.effects_by_spell(tables: fixture_tables.shared())
  let phases = fn(spell4_id, ids) {
    let assert Ok(rows) = dict.get(effects, spell4_id)
      as "the fixture holds the spell's rows"
    list.map(ids, fn(id) {
      let assert Ok(row) = list.find(rows, fn(row) { row.id == id })
        as "the spell holds the row"
      row.phase_flags
    })
  }
  assert phases(41_429, [94_050, 94_051]) == [-1, -1]
    as "Ricochet's damage and bounce rows apply at its one go"
  assert phases(58_502, [181_020, 181_022, 181_023]) == [-1, -1, -1]
    as "so do Bum Rush's three damage-taken rows"
  assert phases(42_277, [95_882]) == [-1] as "and 42277's row"
  assert phases(47_328, [111_129]) == [0] as "a mask of 0 stays unread"
  assert phases(42_276, [95_881]) == [2]
    as "a Multiphase spell keeps its row's go"
  assert phases(48_193, [113_485]) == [30] && phases(43_316, [187_702]) == [2]
    as "a channel's row keeps its pulses"
}
