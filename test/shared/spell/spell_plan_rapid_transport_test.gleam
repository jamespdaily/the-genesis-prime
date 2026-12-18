//// The plan's reading of effect type 139. Expected values come from these places.
//// - `Spell4Effects.effectType.139` (the client's effect switch): the rapid transport. Its rows
////   are Spell4Effects 218293 (Spell4 82922, GameFormula 1307's dataint0) and 218429 (Spell4
////   82956, its dataint01), aimed at the caster (targetFlags 1), with no delay, duration or data:
////   the cast's last go carries the ride, which the character pays and moves to, so no effect
////   row plays at a strike.

import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_plan.{ReadByActivation}
import gleam/list
import support/fixture_tables
import support/spell_tables
import tools/owned_test

pub fn effect_139_reads_as_rapid_transport_test() -> Nil {
  use <- owned_test.run(10_000)
  assert effect_kind.kind_of(effect_type: 139) == effect_kind.RapidTransport
    as "Spell4Effects.effectType.139 is the rapid transport"
  assert effect_kind.is_read(effect_type: 139)
    as "a rule of the server reads it, so the coverage measure counts it handled"
  assert !effect_kind.is_played_by_press(effect_type: 139)
    as "no strike plays it: the cast's last go carries the ride"
  // Each of the client's two rows is read by the activation, not planned as a strike row.
  [218_293, 218_429]
  |> list.each(fn(id) {
    let assert Ok(row) =
      spell4_effects.get(
        tables: fixture_tables.shared(),
        id: Spell4EffectsId(id),
      )
      as "the fixture holds the client's row"
    assert row.effect_type == 139 as "the row is of type 139"
    assert spell_tables.read_row(
        effect: row,
        place: spell_tables.pressed_hitting_foes,
      )
      == Ok(ReadByActivation)
      as "the plan leaves the row to the activation"
  })
}
