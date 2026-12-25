//// The amount a stat modifier row's parameters give (`genesis_prime/shared/combat/damage`
//// `modifier_value`). Expected values come from these places.
//// - ComputeEffectValue `0x140565600` for the type 11 row the client shows a tooltip for
////   (`Spell4Effects.effectType.11.change`): the amount is the stat part (the powers and
////   attributes, each factor times its stat, summed and rounded to a whole number) plus the
////   flat part (the level, a vital or the passed-in value, each times its factor), with
////   no part from the row's own data bits: dataBits00 and dataBits01 of a type 11 row are
////   its property and mode, not a multiplier and a base.
//// - `PassedInValueAtLevel` `0x1404de840`: the passed-in value of a type 11 row is the
////   family-33 curve at the level times the UnitProperty2 valuePerPoint of the row's
////   property. Level 1 gives the curve 5.3.
//// - Row 86849 (spell 39566, the Stalker's Stim Drone at level 20, property 7): parameters
////   12 with 0.19, 13 with 0.19 and 10 with 16.59.
//// - Row 124310 (spell 52578, property 7, valuePerPoint 18.0): parameter 18 with 13.8; the
////   retail tooltip at level 1 reads 1,317 (Jabbithole), and 18 x 5.3 x 13.8 = 1316.52.
//// - Rows 217097 and 217099 (spell 39819, properties 48 and 49, valuePerPoint 10.0):
////   parameter 18 with 0.5; the retail tooltip at level 1 reads 27. Row 161881 (spell
////   64935, property 49): parameter 18 with 1.0; the tooltip reads 53.
//// - Row 86462 (spell 39470, property 35): parameter 13 with -0.2.

import genesis_prime/data/message/float32
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/combat/damage.{
  type Formula, type ModifierFactor, Attacker, OnCaster,
}
import gleam/float
import gleam/list
import gleam/option.{Some}
import support/attacker_support
import support/fixture_tables
import support/spell_tables
import tools/owned_test

/// A level-1 player whose Assault Power is 500 and Support Power 400 (a rating is 4 times
/// the power, GameFormula 1266), at `level`.
fn powerful(level level: Int) -> damage.OnCaster {
  let on_itself = attacker_support.novice_on_itself()
  OnCaster(
    ..on_itself,
    attacker: Attacker(
      ..on_itself.attacker,
      level:,
      assault_rating: 2000.0,
      support_rating: 1600.0,
    ),
  )
}

/// The factor of a planted type 11 row whose parameters are these, over a property whose
/// valuePerPoint is `value_per_point`, as the plan builds it from the row.
fn factor_of(
  parameters parameters: List(#(Int, Float)),
  value_per_point value_per_point: Float,
) -> ModifierFactor {
  let padded =
    list.append(parameters, [#(0, 0.0), #(0, 0.0), #(0, 0.0), #(0, 0.0)])
  let assert [first, second, third, fourth, ..] = padded as "four parameters"
  let base =
    spell_tables.effect_row_in(tables: fixture_tables.shared(), id: 135_954)
  let effect =
    spell4_effects.Spell4Effects(
      ..base,
      id: 99_000,
      parameter_type00: first.0,
      parameter_value00: first.1,
      parameter_type01: second.0,
      parameter_value01: second.1,
      parameter_type02: third.0,
      parameter_value02: third.1,
      parameter_type03: fourth.0,
      parameter_value03: fourth.1,
    )
  let assert Some(factor) = damage.modifier_factor_of(effect:, value_per_point:)
    as "a row with a factor holds one"
  factor
}

fn formula_of(factor factor: ModifierFactor) -> Formula {
  factor.formula
}

pub fn a_stat_modifier_amount_is_the_stat_part_plus_the_flat_part_with_no_row_part_test() -> Nil {
  use <- owned_test.run(5000)
  // Stim Drone's row 86849 at level 20 with Assault Power 500 and Support Power 400: the
  // stat part is whole(0.19 x 500 + 0.19 x 400) = 171, the flat part 16.59 x 20 = 331.8.
  let factor =
    factor_of(
      parameters: [
        #(12, float32.rounded(0.19)),
        #(13, float32.rounded(0.19)),
        #(10, float32.rounded(16.59)),
      ],
      value_per_point: 18.0,
    )
  assert formula_of(factor:).multiplier == 1.0
    as "the row's own multiplier is not in the amount"
  assert formula_of(factor:).base == 0.0
    as "and neither is its base: the row's dataBits01 is its mode, 3"
  assert float.loosely_equals(
    damage.modifier_value(factor:, caster: powerful(level: 20)),
    with: 502.8,
    tolerating: 0.001,
  )
    as "whole(0.19 x 500 + 0.19 x 400) + 16.59 x 20 = 171 + 331.8"
  // The stat part is rounded alone, before the flat part joins it. Each part here has a
  // fraction of 0.4: the stat part 0.3008 x 500 = 150.4 rounds to 150 and the flat part
  // 0.52 x 20 = 10.4 is kept, so 150 + 10.4 = 160.4. An unrounded sum gives 160.8 and a sum
  // rounded after the join gives 161 (the rounding is half away from zero, `0x140566d40`).
  assert float.loosely_equals(
    damage.modifier_value(
      factor: factor_of(
        parameters: [#(12, 0.3008), #(10, 0.52)],
        value_per_point: 18.0,
      ),
      caster: powerful(level: 20),
    ),
    with: 150.0 +. 10.4,
    tolerating: 0.001,
  )
    as "whole(0.3008 x 500) = 150, and 0.52 x 20 = 10.4: the stat part is rounded alone"
  assert float.loosely_equals(
    damage.modifier_value(
      factor: factor_of(
        parameters: [#(12, 0.3), #(13, 0.3), #(10, 0.5)],
        value_per_point: 18.0,
      ),
      caster: powerful(level: 20),
    ),
    with: 270.0 +. 10.0,
    tolerating: 0.001,
  )
    as "whole(0.3 x 500 + 0.3 x 400) = 270, and 0.5 x 20 = 10"
}

pub fn a_stat_modifier_type_18_factor_reads_the_curve_times_the_propertys_value_per_point_test() -> Nil {
  use <- owned_test.run(5000)
  // The level-1 curve is 5.3 (`attacker_support.fresh`). Each case: the row, the factor of
  // its parameter 18, the valuePerPoint of its property, and the amount.
  let cases = [
    #("row 124310 of spell 52578", 13.8, 18.0, 1316.52),
    #("rows 217097 and 217099 of spell 39819", 0.5, 10.0, 26.5),
    #("row 161881 of spell 64935", 1.0, 10.0, 53.0),
    #("a property whose valuePerPoint is 0 (165)", 13.8, 0.0, 0.0),
  ]
  list.each(cases, fn(case_) {
    let #(why, factor, value_per_point, expected) = case_
    assert float.loosely_equals(
      damage.modifier_value(
        factor: factor_of(
          parameters: [#(18, float32.rounded(factor))],
          value_per_point:,
        ),
        caster: attacker_support.novice_on_itself(),
      ),
      with: expected,
      tolerating: 0.01,
    )
      as why
  })
  // The amount follows the passed-in value of the caster: an item's level 5 gives 6.5.
  let on_itself = attacker_support.novice_on_itself()
  assert float.loosely_equals(
    damage.modifier_value(
      factor: factor_of(parameters: [#(18, 1.0)], value_per_point: 10.0),
      caster: OnCaster(
        ..on_itself,
        attacker: Attacker(..on_itself.attacker, passed_in: 6.5),
      ),
    ),
    with: 65.0,
    tolerating: 0.001,
  )
    as "10.0 x 6.5 x 1.0"
  // A type 18 factor with a stat factor beside it: each part keeps its own rule.
  assert float.loosely_equals(
    damage.modifier_value(
      factor: factor_of(
        parameters: [#(13, 0.5), #(18, 1.0)],
        value_per_point: 10.0,
      ),
      caster: powerful(level: 1),
    ),
    with: 200.0 +. 53.0,
    tolerating: 0.01,
  )
    as "whole(0.5 x 400) + 10.0 x 5.3"
}

pub fn a_negative_factor_gives_a_negative_stat_modifier_amount_test() -> Nil {
  use <- owned_test.run(5000)
  // Row 86462 (spell 39470, property 35): parameter 13 with -0.2 and Support Power 400.
  assert float.loosely_equals(
    damage.modifier_value(
      factor: factor_of(
        parameters: [#(13, float32.rounded(-0.2))],
        value_per_point: 10.0,
      ),
      caster: powerful(level: 1),
    ),
    with: -80.0,
    tolerating: 0.001,
  )
    as "whole(-0.2 x 400) = -80: neither rounded to 0 nor clamped"
  // Row 91519 (spell 40948, property 150): parameter 11 (Stamina) with -1.25, at the
  // default Stamina of 1.0 (`damage.attacker_of`): whole(-1.25 x 1.0) = -1.
  let caster = powerful(level: 1)
  assert caster.attacker.attributes.stamina == 1.0
    as "a player starts with Stamina 1.0"
  assert float.loosely_equals(
    damage.modifier_value(
      factor: factor_of(parameters: [#(11, -1.25)], value_per_point: 0.0),
      caster:,
    ),
    with: -1.0,
    tolerating: 0.001,
  )
    as "whole(-1.25 x 1.0) = -1: a negative factor on an attribute stays negative"
}
