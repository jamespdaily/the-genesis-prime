//// The ModifyAbilityCharges rows of the plan (`genesis_prime/shared/spell/spell_plan`
//// `ChargeGive`, `genesis_prime/shared/spell/effect_kind` `ChargeChange`). Expected values
//// come from these places:
//// - `Spell4Effects.effectType.90`: dataBits00 is the Spell4Base, dataBits01 the number of
////   charges and dataBits02 not 0 a bonus to the most that lasts while the spell does; 0
////   gives the charges once. The client's table holds 12 such rows, all aimed at the caster
////   (targetFlags 1) in every phase (`table_rows -- Spell4Effects effectType=90`): the gives
////   145891 (Spell4 54652, base 23274, 3 charges), 173632 (69319, base 23274, 3), 228140
////   (87364, base 23274, 1, caster apply prerequisite 43589), 228265 (87399, base 16336, 1),
////   228968 (87353, base 28756, 1), 192556 (46867, base 21806, 1), 205168 (58142, base
////   21806, 1), 192608 and 192609 (46867, bases 35468 and 38445, 1); the bonuses 147810
////   (58941, base 24867, dataBits02 1) and 147837 (58908, base 20712, dataBits02 1); and
////   151687 (58941, base 24867, 2 charges, delayTime 100).
//// - `0x1405d6880.delayed_apply`: the client applies an effect from the go only when its
////   delay is 0, so the delayed row 151687 applies nothing (the same reading as an
////   ItemVisualSwap row's).
//// - `0x1407a16f0`: a base whose Spell4 rows hold no charge data at any tier (24867 and
////   20712 of the bonus rows) has nothing a bonus could raise, since the client's table
////   reader ignores one.
//// - `Spell4Effects.targetFlags` (a guess, the client has no reader of the column): bit 1
////   the caster, 2 the primary target, 4 the area.

import genesis_prime/data/table/id.{Spell4BaseId, Spell4EffectsId}
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_plan.{
  Always, Applied, ChargeGive, ChargeGiveEffect, GatedOnCaster, LeftOut,
}
import genesis_prime/shared/spell/spend
import gleam/int
import gleam/list
import gleam/option.{None}
import support/client_tables
import support/fixture_tables
import support/spell_tables
import tools/owned_test
import unitest

/// A type 90 row of the spell, aimed by `target_flags`, in every phase.
fn row(
  target_flags target_flags: Int,
  delay delay: Int,
  bonus bonus: Int,
) -> spell4_effects.Spell4Effects {
  spell4_effects.Spell4Effects(
    ..spell_tables.blank_effect(
      id: 99_090,
      spell: 1,
      effect_type: 90,
      target_flags:,
    ),
    data_bits00: 23_274,
    data_bits01: 2,
    data_bits02: bonus,
    delay_time: delay,
  )
}

fn row_of(
  tables tables: List(spell4_effects.Spell4Effects),
  id id: Int,
) -> spell4_effects.Spell4Effects {
  let assert Ok(found) = list.find(tables, fn(effect) { effect.id == id })
    as { "the fixture holds the Spell4Effects row " <> int.to_string(id) }
  found
}

pub fn a_give_row_plans_its_base_count_gate_and_phase_test() -> Nil {
  use <- owned_test.run(60_000)
  assert effect_kind.is_played_by_press(90)
    as "the press plays type 90 rows, as it plays every kind the plan reads"
  let assert [first] =
    spell_plan.payloads(
      spell: spell_tables.client_spell(spell4_id: 54_652),
      as_kind: spell_plan.as_charge_give,
    )
    as "Spell4 54652 holds the one type 90 row 145891"
  assert first
    == ChargeGive(
      effect_id: Spell4EffectsId(145_891),
      phase_flags: -1,
      condition: Always,
      tag: spend.EqualTo(value: 0),
      base: Spell4BaseId(23_274),
      count: 3,
    )
    as "145891: 3 charges of base 23274, every phase, no gate"
  let assert [gated] =
    spell_plan.payloads(
      spell: spell_tables.client_spell(spell4_id: 87_364),
      as_kind: spell_plan.as_charge_give,
    )
    as "Spell4 87364 holds the one type 90 row 228140"
  assert gated.effect_id == Spell4EffectsId(228_140)
    && gated.base == Spell4BaseId(23_274)
    && gated.count == 1
    as "228140: 1 charge of base 23274"
  let assert GatedOnCaster(gates: [_]) = gated.condition
    as "228140 sits behind the one caster apply prerequisite 43589"
  Nil
}

pub fn a_row_aimed_only_at_other_units_is_not_read_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([2, 4, 6], fn(flags) {
    assert spell_tables.read_pressed(effect: row(
        target_flags: flags,
        delay: 0,
        bonus: 0,
      ))
      == Ok(LeftOut(why: spell_plan.AimedAtOtherUnits))
      as "a give changes the caster's own count, so a row aimed at others changes none"
  })
  list.each([1, 3, 5, 7], fn(flags) {
    let assert Ok(Applied(spell_plan.ReadEffects(effects: [planned]))) =
      spell_tables.read_pressed(effect: row(
        target_flags: flags,
        delay: 0,
        bonus: 0,
      ))
      as "a row that includes the caster is read for the caster"
    let assert ChargeGiveEffect(..) = planned.kind
    Nil
  })
}

pub fn a_delayed_give_row_applies_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // 151687 (delayTime 100) is the one such row of the client; the client applies an effect
  // from the go only when its delay is 0 (`0x1405d6880.delayed_apply`).
  let delayed =
    row_of(tables: spell4_effects.all(fixture_tables.shared()), id: 151_687)
  assert delayed.delay_time == 100
    as "the client's row 151687 has a delay of 100 ms"
  assert spell_tables.read_pressed(effect: delayed)
    == Ok(LeftOut(why: spell_plan.ChargeGiveDelayed))
    as "a row with a delay is left out as delayed, so no go lists it and nothing is given"
  let assert Ok(Applied(..)) =
    spell_tables.read_pressed(
      effect: spell4_effects.Spell4Effects(..delayed, delay_time: 0),
    )
    as "the same row with no delay is applied, so the delay alone leaves it out"
  Nil
}

pub fn a_row_with_a_bonus_is_left_out_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([1, 2, 7], fn(bonus) {
    assert spell_tables.read_pressed(effect: row(
        target_flags: 1,
        delay: 0,
        bonus:,
      ))
      == Ok(LeftOut(why: spell_plan.ChargeBonusNotKept))
      as "dataBits02 not 0 raises the most while the spell lasts, which no rule keeps"
  })
  let bonus =
    row_of(tables: spell4_effects.all(fixture_tables.shared()), id: 147_810)
  assert spell_tables.read_pressed(effect: bonus)
    == Ok(LeftOut(why: spell_plan.ChargeBonusNotKept))
    as "the client's row 147810"
}

pub fn every_type_90_row_is_read_by_the_plan_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let rows =
    spell_tables.rows_read(tables: client_tables.shared(), effect_type: 90)
  assert list.length(rows) == 12
    as "table_rows -- Spell4Effects effectType=90: 12 rows"
  list.each(rows, fn(read) {
    let #(effect, reading) = read
    let why = "row " <> int.to_string(effect.id)
    assert effect.target_flags == 1 && effect.phase_flags == -1
      as { why <> " is aimed at the caster in every phase" }
    case effect.data_bits02, effect.delay_time {
      0, 0 -> {
        let assert Ok(Applied(spell_plan.ReadEffects(effects: [planned]))) =
          reading
          as { why <> " is a give" }
        let assert ChargeGiveEffect(charge_give:) = planned.kind
        assert charge_give.base == Spell4BaseId(effect.data_bits00)
          && charge_give.count == effect.data_bits01
          as { why <> " gives the base and count its columns name" }
      }
      0, _ -> {
        assert reading == Ok(LeftOut(why: spell_plan.ChargeGiveDelayed))
          as { why <> " is delayed, so it is left out and applies nothing" }
      }
      _, _ -> {
        assert reading == Ok(LeftOut(why: spell_plan.ChargeBonusNotKept))
          as { why <> " is a lasting bonus, a stated gap" }
      }
    }
  })
  let delayed =
    list.filter_map(rows, fn(read) {
      case read.1 {
        Ok(LeftOut(why: spell_plan.ChargeGiveDelayed)) -> Ok(read.0.id)
        _ -> Error(Nil)
      }
    })
  assert delayed == [151_687] as "one row has a delay"
}

pub fn every_lasting_type_90_row_names_a_base_without_charge_data_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let lasting =
    list.filter(spell_tables.rows_read(tables:, effect_type: 90), fn(read) {
      read.0.data_bits02 != 0
    })
  assert list.map(lasting, fn(read) { read.0.id }) == [147_810, 147_837]
    as "two rows hold a bonus: the gap sentence names them"
  list.each(lasting, fn(read) {
    assert read.1 == Ok(LeftOut(why: spell_plan.ChargeBonusNotKept))
      as "a bonus is left out"
    list.each([1, 2, 3, 4, 5, 6, 7, 8, 9], fn(tier) {
      assert ability_charges.at_tier(
          tables:,
          base: Spell4BaseId(read.0.data_bits00),
          tier:,
        )
        == None
        as {
          "base "
          <> int.to_string(read.0.data_bits00)
          <> " has no charge data at tier "
          <> int.to_string(tier)
          <> ", where the client's readers ignore a bonus"
        }
    })
  })
  assert ability_charges.at_tier(tables:, base: Spell4BaseId(23_274), tier: 5)
    != None
    as "contrast: base 23274 has charge data at tier 5"
}
