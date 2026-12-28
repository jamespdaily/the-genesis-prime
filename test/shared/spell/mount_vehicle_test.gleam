//// The UnitVehicle a mount's spell gives its mount (`spell_plan.read_row`), on single named
//// rows of the client's Spell4Effects and Creature2, some with one column changed.

import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/spell/spell_plan.{type LeftOutReason, LeftOut}
import gleam/int
import gleam/list
import support/fixture_tables
import support/spell_tables
import tools/owned_test

/// What the plan makes of the SummonMount row `effect_id` with this mount creature and this
/// UnitVehicle (dataBits01) in it: the vehicle of its mount, or why it is left out.
fn vehicle_of_row(
  effect_id effect_id: Int,
  creature_id creature_id: Int,
  names names: Int,
) -> Result(Int, LeftOutReason) {
  let tables = fixture_tables.shared()
  let why = "SummonMount row " <> int.to_string(effect_id)
  let assert Ok(row) = spell4_effects.get(tables, Spell4EffectsId(effect_id))
    as why
  let reading =
    spell_plan.read_row(
      tables:,
      sources: spell_plan.sources_of(tables:),
      place: spell_tables.pressed,
      effect: spell4_effects.Spell4Effects(
        ..row,
        data_bits00: creature_id,
        data_bits01: names,
      ),
    )
  case reading {
    Ok(LeftOut(why: reason)) -> Error(reason)
    Ok(spell_plan.Applied(spell_plan.ReadEffects(effects:))) -> {
      let assert [mount] =
        list.filter_map(effects, fn(planned) {
          spell_plan.as_mount(planned.kind)
        })
        as why
      Ok(mount.vehicle_id)
    }
    _ -> panic as why
  }
}

/// The mount creature's own UnitVehicle comes before the one its spell's row names, as
/// bezgelor has it. Creature2 11085 (the Grinder, a bike) has unitVehicleId 167 and its row
/// 29727 names 1; 58424 (the tutorial's hoverboard) has 536 and its row 224965 names 411;
/// 73419 (the hoverboard's projector) has none.
pub fn a_mounts_vehicle_is_its_creatures_and_else_the_one_its_row_names_test() -> Nil {
  use <- owned_test.run(60_000)
  assert vehicle_of_row(effect_id: 29_727, creature_id: 11_085, names: 1)
    == Ok(167)
    as "the bike's own vehicle, not the row's"
  assert vehicle_of_row(effect_id: 224_965, creature_id: 58_424, names: 411)
    == Ok(536)
    as "the hoverboard's own vehicle, not the row's"
  assert vehicle_of_row(effect_id: 29_727, creature_id: 11_085, names: 0)
    == Ok(167)
    as "a row that names none takes the creature's"
  assert vehicle_of_row(effect_id: 29_727, creature_id: 73_419, names: 1)
    == Ok(1)
    as "a creature with none keeps the row's"
  assert vehicle_of_row(effect_id: 29_727, creature_id: 73_419, names: 0)
    == Error(spell_plan.SummonWithoutVehicle)
    as "neither names one"
}
