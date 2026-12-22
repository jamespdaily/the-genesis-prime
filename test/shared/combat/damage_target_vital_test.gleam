//// A creature's effect whose formula reads the struck unit's vitals (`genesis_prime/shared/combat/damage`
//// `creature_partial`, `finish`), on the client's rows (`table_rows -- Spell4Effects spellId=<id>`).
//// Expected values come from these places.
//// - `0x140565600` (ComputeEffectValue): the row part R is (the base + the flat part) x the row's
////   multiplier; a creature caster's stat part S is held under the cap c, and S and R are each
////   divided by GameFormula 712's fourth value, added and multiplied by the creature's
////   DamageDealtMultiplier, every step a 32-bit float (`0x1405659f5`).
//// - `0x140566ad0` (SumFlatEffectParameters): the flat part adds each parameter's factor times a unit
////   value as an unsigned 32-bit integer; type 7 reads the target's maximum health, 15 its shield
////   (not its maximum shield, which is 17), 8 the caster's maximum health.
//// - GameFormula 712 is 70, 100, 1, 1 (the cap per level, the cap base, the overflow, the divisor).
//// - Spell4Effects 89682 (Spell4 27776): damage type 1, dataBits00 1.0, dataBits01 0, one parameter,
////   type 7 x 0.1 (0x3dcccccd). 91684 (Spell4 41004): damage type 3, the same shape with type 7 x 0.4
////   (0x3ecccccd). 174006 (Spell4 69420): damage type 3, dataBits00 1.0, dataBits01 0, type 4 (Magic)
////   x 0.2 and type 15 (the target's shield) x 0.2.
//// - At level 10 the cap of a formula with one stat parameter of factor f is (10 x 70 + 100) x f =
////   800 f; a flat product such as 0.1 x 1000 is a whole number in 32 bits (0.1 is
////   0.10000000149 as a float, and the product 100.0000015 is 100.0 to 24 bits).

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/combat/damage.{
  Attributes, Creature, CreatureScaling, Formula, Parameter, Vitals,
}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None}
import support/client_tables
import support/fixture_tables
import support/spell_tables
import support/whole_data
import tools/owned_test
import unitest

fn client_formula(id id: Int) -> damage.Formula {
  let row: spell4_effects.Spell4Effects =
    spell_tables.effect_row_in(tables: fixture_tables.shared(), id:)
  let assert Ok(formula) = damage.formula_of(effect: row)
    as "the row's dataBits00 is a finite float"
  formula
}

/// A creature at level 10 that holds only this Magic and Strength: every other attribute and both
/// powers are 0.
fn creature(magic magic: Float, strength strength: Float) -> damage.Creature {
  Creature(
    level: 10,
    attributes: Attributes(
      strength:,
      dexterity: 0.0,
      technology: 0.0,
      magic:,
      wisdom: 0.0,
      stamina: 0.0,
    ),
    assault_power: 0.0,
    support_power: 0.0,
  )
}

/// GameFormula 712's values (70, 100, 1, 1) with the divisor `divisor`.
fn scaling(divisor divisor: Float) -> damage.CreatureScaling {
  CreatureScaling(per_level: 70.0, base: 100.0, overflow: 1.0, divisor:)
}

/// The struck unit: this maximum health and shield, a maximum shield of 999 that no type
/// read here may take, and health 7 so that no type reads the health.
fn struck(max_health max_health: Int, shield shield: Int) -> damage.Vitals {
  Vitals(health: 7, max_health:, shield:, max_shield: 999)
}

/// The effect finished: the partial the creature's side makes, then the struck unit's vitals.
fn finished(
  formula formula: damage.Formula,
  creature creature: damage.Creature,
  divisor divisor: Float,
  multiplier multiplier: Float,
  target target: damage.Vitals,
) -> Float {
  damage.finish(
    partial: damage.creature_partial(
      formula:,
      creature:,
      scaling: scaling(divisor:),
      multiplier:,
    ),
    target:,
  )
}

/// A formula of the multiplier 1.0 and the base 0 with a Strength parameter of 0.5 and a type 7
/// parameter of 0.1 (no client row holds a stat type and type 7 together).
fn strength_and_max_health() -> damage.Formula {
  Formula(multiplier: 1.0, base: 0.0, parameters: [
    Parameter(kind: 1, value: 0.5),
    Parameter(kind: 7, value: 0.1),
    Parameter(kind: 0, value: 0.0),
    Parameter(kind: 0, value: 0.0),
  ])
}

pub fn a_creature_effect_with_a_target_vital_parameter_is_finished_with_the_struck_units_vital_test() -> Nil {
  use <- owned_test.run(60_000)
  let max_health_row = client_formula(id: 89_682)
  let shield_row = client_formula(id: 174_006)
  // The beyond-the-cap rows compare with `creature_value`, whose flat part holds the level alone:
  // row 174006 with its type 15 product (0.2 x 300 = 60.0) as the base, and the Strength formula
  // with its type 7 product (0.1 x 1000 = 100.0) as the base, work out as the same 32-bit
  // sums (a flat sum of 0.0 added to the base changes nothing).
  let shield_row_with_its_vital_as_base =
    Formula(multiplier: 1.0, base: 60.0, parameters: [
      Parameter(kind: 4, value: 0.2),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
    ])
  let strength_row_with_its_vital_as_base =
    Formula(multiplier: 1.0, base: 100.0, parameters: [
      Parameter(kind: 1, value: 0.5),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
    ])
  let beyond = fn(formula, creature) {
    damage.creature_value(
      formula:,
      creature:,
      scaling: scaling(divisor: 1.0),
      multiplier: 1.0,
    )
  }
  [
    #(
      "type 7 reads the target's maximum health: 0.1 x 1000",
      finished(
        formula: max_health_row,
        creature: creature(magic: 0.0, strength: 0.0),
        divisor: 1.0,
        multiplier: 1.0,
        target: struck(max_health: 1000, shield: 5),
      ),
      100.0,
    ),
    #(
      "another target's maximum health gives another value: 0.1 x 2000",
      finished(
        formula: max_health_row,
        creature: creature(magic: 0.0, strength: 0.0),
        divisor: 1.0,
        multiplier: 1.0,
        target: struck(max_health: 2000, shield: 5),
      ),
      200.0,
    ),
    #(
      "the row part is divided by GameFormula 712's fourth value: 100 / 2",
      finished(
        formula: max_health_row,
        creature: creature(magic: 0.0, strength: 0.0),
        divisor: 2.0,
        multiplier: 1.0,
        target: struck(max_health: 1000, shield: 5),
      ),
      50.0,
    ),
    #(
      "the sum is multiplied by the creature's DamageDealtMultiplier: 100 x 1.5",
      finished(
        formula: max_health_row,
        creature: creature(magic: 0.0, strength: 0.0),
        divisor: 1.0,
        multiplier: 1.5,
        target: struck(max_health: 1000, shield: 5),
      ),
      150.0,
    ),
    #(
      "type 15 reads the target's shield, not its maximum shield: S 10 + 0.2 x 300",
      finished(
        formula: shield_row,
        creature: creature(magic: 50.0, strength: 0.0),
        divisor: 1.0,
        multiplier: 1.0,
        target: struck(max_health: 5, shield: 300),
      ),
      70.0,
    ),
    #(
      "a target whose shield is spent gives the type 15 part 0: the stat part alone",
      finished(
        formula: shield_row,
        creature: creature(magic: 50.0, strength: 0.0),
        divisor: 1.0,
        multiplier: 1.0,
        target: struck(max_health: 5, shield: 0),
      ),
      10.0,
    ),
    #(
      "the multiplier takes both parts: (10 + 60) x 0.5",
      finished(
        formula: shield_row,
        creature: creature(magic: 50.0, strength: 0.0),
        divisor: 1.0,
        multiplier: 0.5,
        target: struck(max_health: 5, shield: 300),
      ),
      35.0,
    ),
    #(
      "the stat part and the row part are each divided: 10 / 2 + 60 / 2",
      finished(
        formula: shield_row,
        creature: creature(magic: 50.0, strength: 0.0),
        divisor: 2.0,
        multiplier: 1.0,
        target: struck(max_health: 5, shield: 300),
      ),
      35.0,
    ),
    #(
      "a stat part above the cap keeps its decay beside the type 15 part: Magic 2000 is 400 over the cap 160",
      finished(
        formula: shield_row,
        creature: creature(magic: 2000.0, strength: 0.0),
        divisor: 1.0,
        multiplier: 1.0,
        target: struck(max_health: 5, shield: 300),
      ),
      beyond(
        shield_row_with_its_vital_as_base,
        creature(magic: 2000.0, strength: 0.0),
      ),
    ),
    #(
      "a type 7 beside a stat type under the cap adds to the stat part: Strength 20 is 10, plus 0.1 x 1000",
      finished(
        formula: strength_and_max_health(),
        creature: creature(magic: 0.0, strength: 20.0),
        divisor: 1.0,
        multiplier: 1.0,
        target: struck(max_health: 1000, shield: 5),
      ),
      110.0,
    ),
    #(
      "a type 7 beside a stat type above the cap keeps the decay: Strength 4000 is 2000 over the cap 400",
      finished(
        formula: strength_and_max_health(),
        creature: creature(magic: 0.0, strength: 4000.0),
        divisor: 1.0,
        multiplier: 1.0,
        target: struck(max_health: 1000, shield: 5),
      ),
      beyond(
        strength_row_with_its_vital_as_base,
        creature(magic: 0.0, strength: 4000.0),
      ),
    ),
  ]
  |> list.each(fn(row) {
    let #(reason, found, expected) = row
    assert found == expected as reason
  })
}

/// Every damage effect of `tables` whose formula reads no vital of the target and no kind the
/// creature formula refuses: the effects the load takes without the target's vitals.
fn effects_without_a_target_vital(
  tables tables: table_store.Tables,
) -> List(damage.Formula) {
  spell4_effects.all(tables)
  |> list.filter(fn(effect) { effect.effect_type == 8 })
  |> list.filter_map(fn(effect) { damage.formula_of(effect:) })
  |> list.filter(fn(formula) {
    !damage.names_target_kind(formula:)
    && damage.creature_unread(formula:) == None
  })
}

/// Each effect of `tables` that reads no target vital, on creatures of stats under and over its cap,
/// two divisors and two multipliers: how many agree between the new finish and `creature_value`,
/// and the first that does not.
fn disagreements(tables tables: table_store.Tables) -> List(String) {
  let creatures = [
    creature(magic: 0.0, strength: 0.0),
    creature(magic: 50.0, strength: 20.0),
    Creature(
      level: 30,
      attributes: Attributes(
        strength: 3000.0,
        dexterity: 400.0,
        technology: 70.5,
        magic: 700.0,
        wisdom: 1.0,
        stamina: 90.0,
      ),
      assault_power: 1200.0,
      support_power: 35.0,
    ),
  ]
  let formulas = effects_without_a_target_vital(tables:)
  assert formulas != []
    as "the tables hold damage effects that read no target vital"
  list.flat_map(formulas, fn(formula) {
    list.flat_map(creatures, fn(creature) {
      list.flat_map([1.0, 2.0], fn(divisor) {
        list.filter_map([1.0, 1.3], fn(multiplier) {
          let old =
            damage.creature_value(
              formula:,
              creature:,
              scaling: scaling(divisor:),
              multiplier:,
            )
          let new =
            finished(
              formula:,
              creature:,
              divisor:,
              multiplier:,
              target: struck(max_health: 1234, shield: 56),
            )
          case old == new {
            True -> Error(Nil)
            False ->
              Ok(
                "multiplier "
                <> float.to_string(formula.multiplier)
                <> " base "
                <> float.to_string(formula.base)
                <> " level "
                <> int.to_string(creature.level)
                <> " divisor "
                <> float.to_string(divisor)
                <> ": creature_value "
                <> float.to_string(old)
                <> ", finish "
                <> float.to_string(new),
              )
          }
        })
      })
    })
  })
}

pub fn a_creature_effect_with_no_target_vital_finishes_to_the_value_it_has_today_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.take(disagreements(tables: fixture_tables.shared()), 3) == []
    as "the fixture's effects finish as creature_value gives them"
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  assert list.take(
      disagreements(tables: client_tables.with_content_tables()),
      3,
    )
    == []
    as "every effect of the client's tables finishes as creature_value gives it"
}
