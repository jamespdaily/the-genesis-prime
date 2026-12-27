//// The heals and shield overloads of the plan (`genesis_prime/shared/spell/spell_plan`
//// `Heal`, `TickingHeal`, `Lasting`, `genesis_prime/shared/spell/effect_kind`).
//// Expected values come from these places.
//// - `Spell4Effects.effectType.118`: a HealShields row restores shield to the unit it
////   lands on, by the amount of `0x140565600`'s formula; its columns are the Medic's
////   Energize 228914 (targetFlags 1, delayTime 10, dataBits00 1.0, dataBits01 0,
////   parameterType00 22 with value 0.3, phaseFlags -1, no tickTime), the Warrior's
////   Onslaught row 210834 (tickTime 1000, durationTime 8000, flags 16, dataBits04 1,
////   parameterType00 16 with value 0.125) and the Medic's Hypercharge row 146893
////   (targetFlags 4) (`table_rows -- Spell4Effects spellId=69450`, `=46867`, `=60718`).
//// - `Spell4Effects.effectType.10`: a Heal row restores health by the same formula; the
////   rows below are read with `table_rows -- Spell4Effects 62019 94498 89598 80077
////   69917`: 62019 (spell 32820, targetFlags 2, parameter 13 x 0.3281 and 10 x 17.51,
////   dataBits00 1.0, no delay), 94498 (spell 41926, targetFlags 5, damageType 1, 13 x
////   0.5368 and 10 x 23.36), 89598 (spell 38507, targetFlags 4), 80077 (spell 32821,
////   targetFlags 2, tickTime 1000) and 69917 (spell 34985, parameter 18 x 200).
//// - `0x140566ad0` and `0x140566d40`: the parameter types the formula reads; the
////   passed-in value (18) and the caster's Weapon and Weapon DPS (6 and 9,
////   `Spell4Effects.parameterType.6_9`) the server does not read for an effect on its
////   caster. Row 94299 (Esper - Tech - Rank 3 -
////   Shield Heal Proc, Spell4 41868): targetFlags 2, dataBits00 1.0, parameterType00 3
////   (Technology, `0x140566d40` case 3) with value 1.5, no tickTime
////   (`table_rows -- Spell4Effects 94299`).
//// - `Spell4Effects.targetFlags`: bit 1 the caster, 2 the primary target, 4 the area. The
////   target of every cast is the caster (`cast`'s doc), so a flags-2 row of a spell cast
////   on the caster heals the caster; a child started on each struck unit has that unit
////   as its primary target, which the plan refuses for a heal.
//// - `Spell4Effects.effectType.64`: a ShieldOverload row marks the units it lands on for
////   its durationTime; the Medic's Meltdown row 147229 is aimed at the area (targetFlags
////   4) for 4000 ms, and the plan lists it on each struck unit as a Fluff row is
////   (`table_rows -- Spell4Effects spellId=60796`).
//// - The type 11 precedent (`effect_kind.is_row_read`): a row aimed only at other units
////   is left out of the plan and counted as not read.
//// The rows are in memory: the whole plan is read from the client's tables in the last
//// test.

import genesis_prime/data/table/id.{Spell4BaseId, Spell4EffectsId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects.{
  type Spell4Effects, Spell4Effects,
}
import genesis_prime/data/table/spell_level
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/damage.{Formula, Parameter}
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasting.{LastingRow}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{
  AimedAtOtherUnits, AimsAtArea, AimsAtCaster, AimsAtCasterAndArea,
  AimsAtCasterAndPrimaryTarget, AimsAtPrimaryTarget, Always, Applied, Heal,
  Lasting, LeftOut, TickingHeal,
}
import genesis_prime/shared/spell/spell_tier
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/shared/spell/ticking
import genesis_prime/unit/spell/effect_row_read
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support
import unitest

/// 1.0 as 32 float bits.
const one_as_float_bits = 1_065_353_216

/// Energize's row 228914 as the client holds it.
fn energize_row() -> Spell4Effects {
  Spell4Effects(
    ..spell_tables.blank_effect(
      id: 228_914,
      spell: 69_450,
      effect_type: 118,
      target_flags: 1,
    ),
    delay_time: 10,
    data_bits00: one_as_float_bits,
    parameter_type00: 22,
    parameter_value00: 0.3,
  )
}

/// A heal row of Energize's with these columns changed.
fn heal_aimed_at(flags flags: Int) -> Spell4Effects {
  Spell4Effects(..energize_row(), target_flags: flags)
}

/// The Warrior's row 210834: 0.125 of the maximum shield each 1000 ms for 8000 ms.
fn onslaught_row() -> Spell4Effects {
  Spell4Effects(
    ..spell_tables.blank_effect(
      id: 210_834,
      spell: 46_867,
      effect_type: 118,
      target_flags: 1,
    ),
    tick_time: 1000,
    duration_time: 8000,
    flags: 16,
    data_bits00: one_as_float_bits,
    data_bits04: 1,
    parameter_type00: 16,
    parameter_value00: 0.125,
  )
}

/// The heals the plan lists for these rows read in a spell nothing starts on each struck
/// unit (`spell_plan.read_row`: `Applied` and `Held` rows are in the spell's list).
fn heals_of(effects effects: List(Spell4Effects)) -> List(spell_plan.Heal) {
  spell_tables.read_rows(effects:, place: spell_tables.pressed)
  |> list.flat_map(fn(reading) {
    case reading {
      Ok(reading) ->
        list.filter_map(
          spell_tables.planned_kinds(reading:),
          spell_plan.as_heal,
        )
      Error(error) ->
        panic as { "the row is refused: " <> spell_plan.describe(error:) }
    }
  })
}

/// The heal the plan reads from one row in a spell nothing starts on each struck unit, or the
/// error that fails the load (`spell_plan.read_row`).
fn heal_read(
  effect effect: Spell4Effects,
) -> Result(spell_plan.Heal, spell_plan.PlanError) {
  use reading <- result.map(spell_tables.read_row(
    effect:,
    place: spell_tables.pressed,
  ))
  let assert [heal] =
    list.filter_map(spell_tables.planned_kinds(reading:), spell_plan.as_heal)
    as "the row is read as one heal"
  heal
}

fn heal_ids(heals heals: List(spell_plan.Heal)) -> List(Int) {
  list.map(heals, fn(heal) { heal.effect_id.value })
}

// ---- the rows of the plan ----

pub fn a_heal_shields_row_aimed_at_the_caster_is_a_shield_heal_with_its_formula_delay_and_phases_test() -> Nil {
  use <- owned_test.run(5000)
  assert heal_read(effect: energize_row())
    == Ok(Heal(
      effect_id: Spell4EffectsId(228_914),
      vital: effect_kind.Shield,
      phase_flags: -1,
      aim: AimsAtCaster,
      condition: Always,
      tag: spend.EqualTo(value: 0),
      formula: Formula(multiplier: 1.0, base: 0.0, parameters: [
        Parameter(kind: 22, value: 0.3),
        Parameter(kind: 0, value: 0.0),
        Parameter(kind: 0, value: 0.0),
        Parameter(kind: 0, value: 0.0),
      ]),
      delay_ms: 10,
    ))
    as "row 228914: kind 22 x 0.3, dataBits00 1.0 (0x3F800000), dataBits01 0, delay 10, every phase"
}

pub fn a_heal_shields_row_aimed_at_the_primary_target_is_read_in_a_spell_cast_on_the_caster_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(heal) = heal_read(effect: heal_aimed_at(flags: 2))
  assert heal.aim == AimsAtPrimaryTarget
    as "targetFlags 2 is the primary target, which the target of a cast on the caster is"
  assert spell_tables.read_row(
      effect: heal_aimed_at(flags: 2),
      place: spell_tables.pressed,
    )
    == Ok(
      Applied(
        spell_plan.ReadEffects(effects: [
          spell_plan.effect_of(kind: spell_plan.HealEffect(heal)),
        ]),
      ),
    )
    as "a child a Proxy aimed at the caster starts is cast on the caster: spell_plan.target_of starts flags 1 and 2 there"
}

pub fn a_heal_shields_row_aimed_at_the_primary_target_of_a_child_on_each_struck_unit_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let on_each_struck =
    spell_tables.started_on_each_struck(
      spell4_id: 69_450,
      proxy_effect_id: 228_915,
    )
  assert spell_tables.read_row(
      effect: Spell4Effects(
        ..heal_aimed_at(flags: 2),
        id: 146_893,
        spell_id: 60_718,
      ),
      place: on_each_struck,
    )
    == Error(spell_plan.HealOnStruckUnit(
      spell4_id: 69_450,
      proxy_effect_id: 228_915,
      effect_id: 146_893,
    ))
    as "the child's primary target is a struck unit, and a shield heal on one is not built"
  assert spell_tables.read_row(
      effect: Spell4Effects(..heal_aimed_at(flags: 1), spell_id: 60_718),
      place: on_each_struck,
    )
    |> result.is_ok
    as "a row that includes the caster heals the caster, whichever unit the child is cast on"
}

pub fn a_heal_shields_row_aimed_only_at_other_units_is_left_out_and_one_with_the_caster_bit_keeps_its_aim_test() -> Nil {
  use <- owned_test.run(5000)
  let rows =
    list.map([4, 5, 6, 7], fn(flags) {
      Spell4Effects(
        ..heal_aimed_at(flags:),
        id: 146_890 + flags,
        spell_id: 60_718,
      )
    })
  let heals = heals_of(effects: rows)
  assert heal_ids(heals:) == [146_895, 146_897]
    as "targetFlags 4 (row 146893's) and 6 aim only at other units; 5 and 7 include the caster"
  assert list.map(heals, fn(heal) { heal.aim })
    == [AimsAtCaster, AimsAtCasterAndPrimaryTarget]
    as "5 (the caster and the area) keeps the caster alone, the area being a friendly spell's (#834); 7 keeps the caster and the primary target, whose heal lands nothing until #570"
}

pub fn a_periodic_heal_shields_row_is_held_as_ticking_and_not_applied_test() -> Nil {
  use <- owned_test.run(5000)
  assert heals_of(effects: [onslaught_row()])
    == [
      TickingHeal(
        effect_id: Spell4EffectsId(210_834),
        vital: effect_kind.Shield,
        phase_flags: -1,
        aim: AimsAtCaster,
        condition: Always,
        tag: spend.EqualTo(value: 0),
        formula: Formula(multiplier: 1.0, base: 0.0, parameters: [
          Parameter(kind: 16, value: 0.125),
          Parameter(kind: 0, value: 0.0),
          Parameter(kind: 0, value: 0.0),
          Parameter(kind: 0, value: 0.0),
        ]),
        schedule: ticking.Schedule(
          delay_ms: 0,
          tick_ms: 1000,
          duration_ms: 8000,
          count: ticking.Ticks(8),
        ),
      ),
    ]
    as "row 210834: tickTime 1000 and durationTime 8000; the cast rule does not apply it, as a TickingGain"
}

pub fn the_esper_shield_heal_proc_row_94299_loads_as_a_shield_heal_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(row) =
    spell4_effects.get(
      tables: fixture_tables.shared(),
      id: Spell4EffectsId(94_299),
    )
    as "the fixture holds the row"
  let assert Ok(Heal(vital: effect_kind.Shield, ..)) = heal_read(effect: row)
    as "Esper - Tech - Rank 3 - Shield Heal Proc: Technology (kind 3) x 1.5 is read for an effect on its caster"
  Nil
}

pub fn a_heal_shields_row_with_a_parameter_the_caster_formula_does_not_read_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([6, 9], fn(kind) {
    let row =
      Spell4Effects(..energize_row(), id: 99_118, parameter_type00: kind)
    assert heal_read(effect: row)
      == Error(spell_plan.ParameterNotRead(
        spell4_id: 69_450,
        effect_id: 99_118,
        row: spell_plan.HealRow,
        parameter_kind: kind,
      ))
      as {
        "type "
        <> int.to_string(kind)
        <> " is the caster's Weapon or Weapon DPS (0x140b0b580), which an effect on its caster does not read"
      }
  })
  list.each(
    [
      1, 2, 3, 4, 5, 7, 8, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 21, 22, 23,
      25, 26,
    ],
    fn(kind) {
      let row =
        Spell4Effects(..energize_row(), id: 99_119, parameter_type00: kind)
      let assert Ok(Heal(..)) = heal_read(effect: row)
        as {
          "0x140566ad0, 0x140566d40 or the passed-in value (0x140565600) reads type "
          <> int.to_string(kind)
        }
    },
  )
  let not_a_number =
    Spell4Effects(..energize_row(), id: 99_120, data_bits00: 0x7F800000)
  assert heal_read(effect: not_a_number)
    == Error(spell_plan.HealNumberNotFinite(
      spell4_id: 69_450,
      effect_id: 99_120,
    ))
    as "dataBits00 is a 32-bit float: 0x7F800000 is infinity"
}

pub fn a_shield_overload_row_aimed_at_the_area_is_a_lasting_row_on_each_struck_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let meltdown =
    Spell4Effects(
      ..spell_tables.blank_effect(
        id: 147_229,
        spell: 60_796,
        effect_type: 64,
        target_flags: 4,
      ),
      duration_time: 4000,
    )
  assert spell_tables.read_rows(
      effects: [
        meltdown,
        Spell4Effects(..meltdown, id: 1, target_flags: 1),
        Spell4Effects(..meltdown, id: 2, target_flags: 2),
      ],
      place: spell_tables.pressed,
    )
    == [
      Ok(
        Applied(
          spell_plan.ReadEffects(effects: [
            spell_plan.effect_of(
              kind: spell_plan.LastingEffect(Lasting(
                effect_id: Spell4EffectsId(147_229),
                phase_flags: -1,
                aim: AimsAtArea,
                row: LastingRow(
                  delay_ms: 0,
                  lasts: lasts.For(duration_ms: 4000),
                ),
                condition: Always,
                tag: spend.EqualTo(value: 0),
              )),
            ),
          ]),
        ),
      ),
      Ok(LeftOut(why: AimedAtOtherUnits)),
      Ok(LeftOut(why: AimedAtOtherUnits)),
    ]
    as "row 147229: aimed at the area, 4000 ms, no delay; 35 rows aim at the caster or the primary target, whose shield hold at 0 is not built"
}

pub fn a_heal_in_a_struck_unit_child_is_refused_by_place_test() -> Nil {
  use <- owned_test.run(5000)
  // Row 205411 of Spell4 78280 is aimed at the primary target (flags 2); Proxy 137988 of
  // Spell4 57685 starts 78280 on each unit its area strikes (flags 4), and the plan fails
  // the load on the shape, so the measure counts the row as not read.
  let proxy =
    Spell4Effects(
      ..spell_tables.blank_effect(
        id: 137_988,
        spell: 57_685,
        effect_type: 26,
        target_flags: 4,
      ),
      data_bits00: 78_280,
    )
  let heal =
    Spell4Effects(..heal_aimed_at(flags: 2), id: 205_411, spell_id: 78_280)
  let struck =
    spell_plan.struck_unit_children(tables: fixture_tables.shared(), effects: [
      proxy,
      heal,
    ])
  assert dict.to_list(struck)
    == [
      #(
        78_280,
        spell_plan.StruckBy(spell4_id: 57_685, proxy_effect_id: 137_988),
      ),
    ]
    as "only the Proxy's child is made on each struck unit, by the Proxy that starts it"
  let place =
    spell_tables.started_on_each_struck(
      spell4_id: 57_685,
      proxy_effect_id: 137_988,
    )
  assert spell_tables.read_row(effect: heal, place:)
    == Error(spell_plan.HealOnStruckUnit(
      spell4_id: 57_685,
      proxy_effect_id: 137_988,
      effect_id: 205_411,
    ))
    as "the row's spell is made on each struck unit, whose shield a heal on the primary target is not built for"
  assert !spell_tables.measure_reads(effect: heal, place:)
  assert result.is_ok(spell_tables.read_row(
    effect: heal,
    place: spell_tables.pressed,
  ))
    as "the same row under a Proxy aimed at the caster is read: no spell is made on each struck unit"
  let assert Ok(Applied(_) as reading) =
    spell_tables.read_row(
      effect: Spell4Effects(..heal, target_flags: 1),
      place:,
    )
    as "a row that includes the caster heals the caster in a struck child too"
  let assert [spell_plan.HealEffect(on_the_caster)] =
    spell_tables.planned_kinds(reading:)
  assert on_the_caster.aim == AimsAtCaster
}

// ---- the kinds ----

pub fn effect_kind_reads_heal_shields_for_the_caster_and_shield_overload_for_the_area_test() -> Nil {
  use <- owned_test.run(5000)
  assert effect_kind.kind_of(effect_type: 118)
    == effect_kind.Heal(effect_kind.Shield)
  assert effect_kind.kind_of(effect_type: 64) == effect_kind.ShieldOverload
  assert effect_kind.is_read(effect_type: 118)
    && effect_kind.is_read(effect_type: 64)
    as "the measure counts both types handled"
  let read = fn(effect_type, flags) {
    effect_kind.is_row_read(effect_type:, target_flags: flags)
  }
  assert list.map([1, 2, 4, 5, 6, 7], read(118, _))
    == [True, True, False, True, False, True]
    as "a heal is read for the caster (bit 1) or the primary target alone (2): 4 and 6 aim at other units"
  assert list.map([1, 2, 4, 5, 6, 7], read(64, _))
    == [False, False, True, False, False, False]
    as "an overload is read for the area alone (4)"
}

pub fn heal_kind_covers_types_10_and_118_with_their_vital_test() -> Nil {
  use <- owned_test.run(5000)
  assert effect_kind.kind_of(effect_type: 10)
    == effect_kind.Heal(vital: effect_kind.Health)
    as "Spell4Effects.effectType.10 is Heal: it restores health"
  assert effect_kind.kind_of(effect_type: 118)
    == effect_kind.Heal(vital: effect_kind.Shield)
    as "Spell4Effects.effectType.118 is HealShields: it restores shield"
  assert effect_kind.is_read(effect_type: 10)
    as "the measure counts type 10 handled"
  let read = fn(flags) {
    effect_kind.is_row_read(effect_type: 10, target_flags: flags)
  }
  assert list.map([1, 2, 5, 4, 6], read) == [True, True, True, False, False]
    as "a heal is read for the caster (bit 1) or the primary target alone (2): 4 and 6 aim at other units"
}

/// Row 62019 of Spell4 32820 as the client holds it (`table_rows -- Spell4Effects 62019`).
fn mind_over_body_row() -> Spell4Effects {
  Spell4Effects(
    ..spell_tables.blank_effect(
      id: 62_019,
      spell: 32_820,
      effect_type: 10,
      target_flags: 2,
    ),
    data_bits00: one_as_float_bits,
    parameter_type00: 13,
    parameter_type01: 10,
    parameter_value00: 0.3280999958515167,
    parameter_value01: 17.510000228881836,
  )
}

pub fn mind_over_body_row_reads_as_a_health_heal_test() -> Nil {
  use <- owned_test.run(5000)
  assert spell_tables.read_row(
      effect: mind_over_body_row(),
      place: spell_tables.pressed,
    )
    == Ok(
      Applied(
        spell_plan.ReadEffects(effects: [
          spell_plan.effect_of(
            kind: spell_plan.HealEffect(Heal(
              effect_id: Spell4EffectsId(62_019),
              vital: effect_kind.Health,
              phase_flags: -1,
              aim: AimsAtPrimaryTarget,
              condition: Always,
              tag: spend.EqualTo(value: 0),
              formula: Formula(multiplier: 1.0, base: 0.0, parameters: [
                Parameter(kind: 13, value: 0.3280999958515167),
                Parameter(kind: 10, value: 17.510000228881836),
                Parameter(kind: 0, value: 0.0),
                Parameter(kind: 0, value: 0.0),
              ]),
              delay_ms: 0,
            )),
          ),
        ]),
      ),
    )
    as "row 62019: targetFlags 2 aims at the primary target, 13 x 0.3281 and 10 x 17.51, dataBits00 1.0, no delay"
}

pub fn medic_flash_row_reads_as_a_health_heal_on_the_caster_test() -> Nil {
  use <- owned_test.run(5000)
  let row =
    Spell4Effects(
      ..spell_tables.blank_effect(
        id: 94_498,
        spell: 41_926,
        effect_type: 10,
        target_flags: 5,
      ),
      damage_type: 1,
      data_bits00: one_as_float_bits,
      parameter_type00: 13,
      parameter_type01: 10,
      parameter_value00: 0.5368000268936157,
      parameter_value01: 23.360000610351562,
    )
  let assert Ok(Applied(_) as reading) =
    spell_tables.read_row(effect: row, place: spell_tables.pressed)
    as "row 94498 is read"
  let assert [spell_plan.HealEffect(heal)] =
    spell_tables.planned_kinds(reading:)
  assert heal.vital == effect_kind.Health
  assert heal.aim == AimsAtCaster
    as "targetFlags 5 includes the caster (bit 1) and the area (4): the caster part is read"
  assert heal.effect_id == Spell4EffectsId(94_498)
}

pub fn a_heal_row_aimed_at_other_units_is_left_out_test() -> Nil {
  use <- owned_test.run(5000)
  let row =
    Spell4Effects(
      ..mind_over_body_row(),
      id: 89_598,
      spell_id: 38_507,
      target_flags: 4,
    )
  assert spell_tables.read_row(effect: row, place: spell_tables.pressed)
    == Ok(LeftOut(why: AimedAtOtherUnits))
    as "row 89598: targetFlags 4 is the area alone, the units a strike hits"
}

pub fn a_heal_row_that_lives_shorter_than_a_tick_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let row =
    Spell4Effects(
      ..mind_over_body_row(),
      id: 80_077,
      spell_id: 32_821,
      tick_time: 1000,
      flags: 512,
    )
  assert spell_tables.read_row(effect: row, place: spell_tables.pressed)
    == Error(spell_plan.HealNoTick(
      spell4_id: 32_821,
      effect_id: 80_077,
      tick_ms: 1000,
      duration_ms: 0,
    ))
    as "row 80077 as edited: tickTime 1000, durationTime 0 and no flags bit 2, so no tick lands within its life (genesis_prime/shared/spell/ticking `NoTick`)"
}

pub fn a_heal_row_with_an_unread_parameter_or_number_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let passed_in =
    Spell4Effects(
      ..mind_over_body_row(),
      id: 69_917,
      spell_id: 34_985,
      target_flags: 1,
      flags: 524_304,
      parameter_type00: 18,
      parameter_type01: 0,
      parameter_value00: 200.0,
      parameter_value01: 0.0,
    )
  let assert Ok(Heal(formula:, ..)) = heal_read(effect: passed_in)
    as "row 69917: parameter 18 is the value passed in, which an effect on its caster reads (0x140565600)"
  assert formula.parameters
    == [
      Parameter(kind: 18, value: 200.0),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
      Parameter(kind: 0, value: 0.0),
    ]
    as "and keeps it as the row gives it"
  let weapon_dps = Spell4Effects(..passed_in, parameter_type00: 9)
  assert heal_read(effect: weapon_dps)
    == Error(spell_plan.ParameterNotRead(
      spell4_id: 34_985,
      effect_id: 69_917,
      row: spell_plan.HealRow,
      parameter_kind: 9,
    ))
    as "parameter 9, the caster's Weapon DPS, is not read"
  let not_a_number =
    Spell4Effects(..mind_over_body_row(), data_bits00: 0x7F800000)
  assert heal_read(effect: not_a_number)
    == Error(spell_plan.HealNumberNotFinite(
      spell4_id: 32_820,
      effect_id: 62_019,
    ))
    as "dataBits00 is a 32-bit float: 0x7F800000 is infinity"
}

pub fn a_heal_row_on_each_struck_unit_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let on_each_struck =
    spell_tables.started_on_each_struck(
      spell4_id: 57_685,
      proxy_effect_id: 137_988,
    )
  assert spell_tables.read_row(
      effect: mind_over_body_row(),
      place: on_each_struck,
    )
    == Error(spell_plan.HealOnStruckUnit(
      spell4_id: 57_685,
      proxy_effect_id: 137_988,
      effect_id: 62_019,
    ))
    as "a Heal row aimed at the primary target in a child a Proxy casts on each struck unit would heal a struck unit, which no rule builds"
  assert spell_tables.read_row(
      effect: Spell4Effects(..mind_over_body_row(), target_flags: 1),
      place: on_each_struck,
    )
    |> result.is_ok
    as "a row that names the caster alone heals the caster, whichever unit the child is cast on"
  assert list.map([3, 7], fn(flags) {
      spell_tables.read_row(
        effect: Spell4Effects(..mind_over_body_row(), target_flags: flags),
        place: on_each_struck,
      )
    })
    == list.repeat(
      Error(spell_plan.HealOnStruckUnit(
        spell4_id: 57_685,
        proxy_effect_id: 137_988,
        effect_id: 62_019,
      )),
      2,
    )
    as "a row that names the caster and the primary target also names the struck unit, so the load fails as it does for flags 2"
}

/// Which of a heal row's planned shapes is told to another player, by the row's delay,
/// period and aim (`spell_plan.telling_of`): the rows are Mind Over Body's 62019 with the
/// columns that differ (Bolster's 80077 is the periodic shape: tickTime 1000, durationTime
/// 8000, targetFlags 2). Row 62019's delay of 20 ms is edited in: no client row is both.
pub fn a_heal_row_is_told_at_the_go_at_each_tick_or_not_at_all_by_its_delay_period_and_aim_test() -> Nil {
  use <- owned_test.run(5000)
  let periodic = fn(row: Spell4Effects) {
    Spell4Effects(..row, tick_time: 1000, duration_time: 8000)
  }
  let cases = [
    #(
      mind_over_body_row(),
      spell_plan.ToldAtGo,
      "an instant row aimed at the primary target is told at the go (62019 as the client holds it)",
    ),
    #(
      Spell4Effects(..mind_over_body_row(), target_flags: 3),
      spell_plan.ToldAtGo,
      "an instant row aimed at the caster and the primary target is told at the go",
    ),
    #(
      Spell4Effects(..mind_over_body_row(), target_flags: 1),
      spell_plan.NotTold,
      "an instant row aimed at the caster alone is the caster's own",
    ),
    #(
      Spell4Effects(..mind_over_body_row(), delay_time: 20),
      spell_plan.ToldAtGo,
      "an instant row with a delay is told at the go, which carries its delay to the player",
    ),
    #(
      Spell4Effects(..mind_over_body_row(), target_flags: 1, delay_time: 20),
      spell_plan.NotTold,
      "a delayed row aimed at the caster alone is the caster's own",
    ),
    #(
      periodic(mind_over_body_row()),
      spell_plan.ToldAtEachTick,
      "a periodic row aimed at the primary target is told at each tick (Bolster's 80077 shape)",
    ),
    #(
      periodic(Spell4Effects(..mind_over_body_row(), target_flags: 3)),
      spell_plan.ToldAtEachTick,
      "a periodic row aimed at the caster and the primary target is told at each tick",
    ),
    #(
      periodic(Spell4Effects(..mind_over_body_row(), target_flags: 1)),
      spell_plan.NotTold,
      "a periodic row aimed at the caster alone is the caster's own tick",
    ),
  ]
  list.each(cases, fn(one) {
    let #(row, telling, reason) = one
    let assert [heal] = heals_of(effects: [row])
    assert spell_plan.telling_of(heal:) == telling as reason
  })
}

// ---- the client's tables ----

pub fn the_plans_hold_energizes_shield_heal_the_warriors_ticking_row_and_meltdowns_overload_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert [Heal(effect_id: Spell4EffectsId(228_914), delay_ms: 10, ..)] =
    spell_plan.payloads(
      spell: cast_support.planned_spell(base: 46_615, spell4_id: 69_450),
      as_kind: spell_plan.as_heal,
    )
    as "Spell4Effects spellId=69450: 228914 is the Medic's only shield heal on the caster"
  let assert [
    TickingHeal(
      effect_id: Spell4EffectsId(210_834),
      schedule: ticking.Schedule(tick_ms: 1000, count: ticking.Ticks(8), ..),
      ..,
    ),
  ] =
    spell_plan.payloads(
      spell: cast_support.planned_spell(base: 30_828, spell4_id: 46_867),
      as_kind: spell_plan.as_heal,
    )
    as "Spell4Effects spellId=46867: 210834, held and not applied"
  let assert [
    Heal(effect_id: Spell4EffectsId(146_893), aim: AimsAtArea, delay_ms: 10, ..),
  ] =
    spell_plan.payloads(
      spell: cast_support.planned_spell(base: 46_615, spell4_id: 60_718),
      as_kind: spell_plan.as_heal,
    )
    as "Spell4Effects spellId=60718: 146893 (targetFlags 4, delayTime 10) is read for the allies of the area"
  let assert [Lasting(effect_id: Spell4EffectsId(147_229), aim: AimsAtArea, ..)] =
    list.filter(
      spell_plan.payloads(
        spell: cast_support.planned_spell(base: 46_615, spell4_id: 60_796),
        as_kind: spell_plan.as_lasting,
      ),
      fn(row) { row.effect_id.value == 147_229 },
    )
    as "Spell4Effects spellId=60796: 147229, a ShieldOverload aimed at the area, is a lasting row"
  Nil
}

/// Whether the Prerequisite `id` holds a type 37 (chance) condition, in its own conditions
/// or in a row nested through a type 11 condition (`Prerequisite.prerequisiteTypeId.11`
/// names the nested row in its objectId); `seen` stops a row that nests itself.
fn holds_a_chance(
  rows rows: dict.Dict(Int, prerequisite.Prerequisite),
  id id: Int,
  seen seen: set.Set(Int),
) -> Bool {
  case set.contains(seen, id), dict.get(rows, id) {
    True, _ | _, Error(Nil) -> False
    False, Ok(row) ->
      list.any(
        [
          #(row.prerequisite_type_id0, row.object_id0),
          #(row.prerequisite_type_id1, row.object_id1),
          #(row.prerequisite_type_id2, row.object_id2),
        ],
        fn(condition) {
          case condition.0 {
            37 -> True
            11 ->
              holds_a_chance(rows:, id: condition.1, seen: set.insert(seen, id))
            _ -> False
          }
        },
      )
  }
}

pub fn every_periodic_heal_row_of_an_ability_pressed_at_a_player_is_read_as_a_ticking_heal_at_the_primary_target_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // An ability is the Spell4Base of a SpellLevel row's spell, and it is pressed at a
  // player when its Spell4TargetMechanics row is a kind the client's picker sends a
  // target for (`0x14055bdc0`) and is beneficial (flags bit 0).
  let pressed_at_a_player =
    spell_level.all(tables)
    |> list.filter_map(fn(level) {
      spell4.get(tables:, id: id.Spell4Id(level.spell4_id))
    })
    |> list.map(fn(spell) { spell.spell4_base_id_base_spell })
    |> list.unique
    |> list.filter(fn(base) {
      let assert Ok(targeting) =
        target_mechanic.targeting_of(tables:, base_id: Spell4BaseId(base))
        as "every ability's base has its target rows"
      targeting.kind == target_mechanic.Targeted
      && target_mechanic.is_beneficial(flags: targeting.mechanics_flags)
    })
  let tier_spells =
    list.filter(spell4.all(tables), fn(spell) {
      list.contains(pressed_at_a_player, spell.spell4_base_id_base_spell)
    })
    |> list.map(fn(spell) { spell.id })
    |> set.from_list
  let periodic_heals =
    list.filter(spell4_effects.all(tables), fn(row) {
      set.contains(tier_spells, row.spell_id)
      && list.contains([10, 118], row.effect_type)
      && row.tick_time > 0
      && effect_kind.is_row_read(
        effect_type: row.effect_type,
        target_flags: row.target_flags,
      )
    })
  assert periodic_heals != []
    as "Bolster's rows (Spell4Effects 80077) are periodic heals of an ability pressed at a player, so the table is not empty"
  let sources = spell_plan.sources_of(tables:)
  list.each(periodic_heals, fn(row) {
    let name = "row " <> int.to_string(row.id) <> ": "
    assert row.prerequisite_id_caster_apply == 0
      && row.prerequisite_id_target_apply == 0
      as { name <> "no prerequisite, so no gate is read at a tick" }
    let assert Ok(reading) =
      spell_plan.read_row(
        tables:,
        sources:,
        place: spell_tables.pressed,
        effect: row,
      )
      as { name <> "the plan reads the row" }
    let assert [heal] =
      list.filter_map(spell_tables.planned_kinds(reading:), spell_plan.as_heal)
      as { name <> "the plan holds the row once" }
    let assert TickingHeal(aim:, ..) = heal
      as { name <> "a row with a tickTime is a ticking heal" }
    assert spell_plan.reaches_primary_target(aim:)
      as { name <> "the heal reaches the primary target" }
    assert spell_plan.telling_of(heal:) == spell_plan.ToldAtEachTick
      as { name <> "the ally is told at each tick" }
  })
}

pub fn no_heal_row_of_the_clients_tables_holds_a_type_37_prerequisite_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows =
    prerequisite.all(tables)
    |> list.map(fn(row) { #(row.id, row) })
    |> dict.from_list
  let heals =
    list.filter(spell4_effects.all(tables), fn(row) {
      list.contains([10, 118], row.effect_type)
    })
  assert heals != [] as "the client's tables hold heal rows"
  assert list.filter(heals, fn(row) {
      holds_a_chance(
        rows:,
        id: row.prerequisite_id_caster_apply,
        seen: set.new(),
      )
      || holds_a_chance(
        rows:,
        id: row.prerequisite_id_target_apply,
        seen: set.new(),
      )
    })
    |> list.map(fn(row) { row.id })
    == []
    as "a heal row with a chance gate would take a roll again at the go after the strike took one"
}

// ---- the area of a friendly spell ----

/// Whether the area finds allies for a spell of a target mechanic of these `flags` (the
/// Spell4TargetMechanics row's `flags`: bit 0 beneficial) whose own rows are `effects`, with an
/// area row of `target_selection` (0 for none).
fn finds_allies(
  flags flags: Int,
  effects effects: List(Spell4Effects),
  target_selection target_selection: Int,
) -> Bool {
  spell_plan.area_finds_allies(
    mechanics_flags: flags,
    effects:,
    target_selection:,
  )
}

/// A spell's area finds the caster's allies when its mechanic is beneficial (flags bit 0,
/// `FillSpellRecord` 0x140568540 puts it in the record's bit 26), none of its damage or
/// crowd-control rows aims past the caster, and its area row orders by distance, at random or
/// by health (targetSelection 1, 2, 3, 4 and 5, which the strike builds). Rows: the
/// mechanics Crisis Wave (row 7, flags 9) and Triage (row 28, flags 41) hold, a hostile one
/// (Impale's and Crush's flags 16: 27 planned abilities hit foes through a Proxy child with no
/// damage row in their own spell), a spell with a damage row aimed at the area, and the order by
/// lowest health (4), which Voidspring's area row 653 names.
pub fn a_spells_area_finds_allies_when_its_mechanic_is_beneficial_it_hits_no_foes_and_its_order_is_built_test() -> Nil {
  use <- owned_test.run(5000)
  let damage_at_the_area =
    spell_tables.blank_effect(id: 1, spell: 1, effect_type: 8, target_flags: 4)
  let state_at_the_primary_target =
    spell_tables.blank_effect(id: 2, spell: 1, effect_type: 4, target_flags: 2)
  let heal_at_the_area =
    spell_tables.blank_effect(id: 3, spell: 1, effect_type: 10, target_flags: 5)
  let cases = [
    #(
      9,
      [heal_at_the_area],
      1,
      True,
      "Crisis Wave's mechanic with a Closest area",
    ),
    #(41, [], 2, True, "Triage's mechanic with a Furthest area"),
    #(9, [], 3, True, "a Random area"),
    #(
      16,
      [],
      1,
      False,
      "a hostile mechanic (Impale, Crush) with no foe row of its own",
    ),
    #(
      9,
      [damage_at_the_area],
      1,
      False,
      "a damage row aimed at the area hits foes",
    ),
    #(
      9,
      [state_at_the_primary_target],
      1,
      False,
      "a crowd-control row aimed at the primary target hits foes",
    ),
    #(
      9,
      [heal_at_the_area],
      5,
      True,
      "Crisis Wave's mechanic with an area ordered by missing health",
    ),
    #(
      9,
      [damage_at_the_area],
      5,
      False,
      "a damage row aimed at the area hits foes at order 5 as at order 1",
    ),
    #(9, [], 4, True, "an area ordered by lowest health (Voidspring's)"),
    #(
      9,
      [damage_at_the_area],
      4,
      False,
      "a damage row aimed at the area hits foes at order 4 as at order 1",
    ),
    #(9, [], 0, False, "a spell with no area row finds nobody"),
  ]
  list.each(cases, fn(one) {
    let #(flags, effects, target_selection, expected, reason) = one
    assert finds_allies(flags:, effects:, target_selection:) == expected
      as reason
  })
}

/// The heal rows of the tree of the ability whose Spell4 is `spell4_id` and of its alternate
/// (the spell cast under Spell Surge), by row id, with their aim.
fn tree_heals(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> List(#(Int, spell_plan.Aim)) {
  let assert Ok(row) = spell4.get(tables:, id: Spell4Id(spell4_id))
    as "the ability's Spell4 row is there"
  let assert Ok(ability) =
    spell_plan.in_plans(
      plans: spell_plan.plans_with_later(tables:),
      base: Spell4BaseId(row.spell4_base_id_base_spell),
    )
    as "the plans hold the ability"
  heal_aims(spell: ability)
}

/// Each heal row of a planned spell's tree and its alternate's, with its aim.
fn heal_aims(spell spell: spell_plan.Spell) -> List(#(Int, spell_plan.Aim)) {
  spell_plan.tree_with_alternate(spell:)
  |> list.flat_map(fn(spell) {
    list.filter_map(spell.effects, fn(planned) {
      spell_plan.as_heal(kind: planned.kind)
      |> result.map(fn(heal) { #(heal.effect_id.value, heal.aim) })
    })
  })
}

/// The five abilities whose area is a friendly one of an order by distance (Catharsis,
/// Dual Shock, Flash, Emission, Sustain) read their instant heal rows aimed at the caster and
/// the area as aimed at both (`Spell4Effects` 99016, 89663 in Dual Shock's child 40409, 94498,
/// 141384, and Sustain's 99203 and 99208 and those of its Surge alternate, 99236 and 99238: all
/// targetFlags 5, delay 0, no tickTime).
/// Flash's Proxy row 180600 (flags 5) keeps its reading, a child on the caster.
pub fn the_five_abilities_with_a_friendly_area_of_a_built_order_read_their_area_heals_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each(
    [
      #(33_270, [99_016]),
      #(70_975, [89_663]),
      #(41_926, [94_498]),
      #(58_841, [141_384]),
      #(43_326, [99_203, 99_208, 99_236, 99_238]),
    ],
    fn(one) {
      let #(spell4_id, row_ids) = one
      let heals = tree_heals(tables:, spell4_id:)
      list.each(row_ids, fn(row_id) {
        assert list.key_find(heals, row_id) == Ok(AimsAtCasterAndArea)
          as {
            "the heal row "
            <> int.to_string(row_id)
            <> " of Spell4 "
            <> int.to_string(spell4_id)
            <> " is aimed at the caster and the area"
          }
      })
    },
  )
  let sources = spell_plan.sources_of(tables:)
  let assert Ok(proxy_row) =
    list.find(spell_plan.effects_of(sources:, spell4_id: 41_926), fn(effect) {
      effect.id == 180_600
    })
    as "Flash's Proxy row 180600 is among its spell's rows"
  let place_of =
    effect_row_read.places(tables:, effects: spell4_effects.all(tables))
  assert spell_plan.read_row(
      tables:,
      sources:,
      place: place_of(41_926),
      effect: proxy_row,
    )
    == Ok(spell_plan.LeftOut(why: spell_plan.ProxyStartsTiersNoChoice))
    as "Flash's Proxy row 180600 (flags 5) is read as it was before an area found allies: left out for its tiers (`spell_plan.gaps` \"Spell areas\"), so a Proxy's allies are not read"
}

/// The Proxy rows of the tree of the ability whose Spell4 is `spell4_id` and of its alternate,
/// by row id, with the unit each starts its child on.
fn tree_proxies(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> List(#(Int, spell_plan.ProxyTarget)) {
  let assert Ok(row) = spell4.get(tables:, id: Spell4Id(spell4_id))
    as "the ability's Spell4 row is there"
  let assert Ok(ability) =
    spell_plan.in_plans(
      plans: spell_plan.plans_with_later(tables:),
      base: Spell4BaseId(row.spell4_base_id_base_spell),
    )
    as "the plans hold the ability"
  spell_plan.tree_with_alternate(spell: ability)
  |> list.flat_map(fn(spell) {
    list.filter_map(spell.effects, fn(planned) {
      spell_plan.as_proxy(kind: planned.kind)
      |> result.map(fn(proxy) { #(proxy.effect_id.value, proxy.target) })
    })
  })
}

/// The six abilities whose area is ordered by missing health and whose rows are instant heals
/// aimed at the area read those rows as heals aimed at the area: Crisis Wave 41382 (row 93037),
/// Soothe 33140 (78168, 78280, 78282), Vitality Burst 39132 (85507, 85508, 85509, 85526,
/// 85527, 85529) with targetFlags 5, so the caster keeps its bit, and Triage 29888 (141503),
/// Dual Fire 39068 and its Surge alternate (84876, 126516), Regenerative Pulse 39646 (204551
/// and 204560, behind the target gates of type 40, Prerequisite 13986 and 13985: the ally's health
/// percentage, which the caster's picture holds) and its alternate (204570) with targetFlags 4
/// (`table_rows -- Spell4Effects 93037 ... 204570`). Triage's HealShields 174070 waits 10 ms
/// (delayTime), which the go tells with the row, so it is read for the allies as well.
/// The periodic heal 85062 of Astral Infusion 35870 (targetFlags 5) is read for the caster
/// and the area as well. Rows that keep the caster's reading: the Proxy rows of Mental Boon 33257 and Astral
/// Infusion 35870, whose areas are ordered by health too and whose Proxies start on the caster.
pub fn the_six_abilities_with_a_friendly_area_ordered_by_health_read_their_area_heals_and_the_proxy_ones_stay_as_they_were_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each(
    [
      #(41_382, [93_037], AimsAtCasterAndArea),
      #(33_140, [78_168, 78_280, 78_282], AimsAtCasterAndArea),
      #(
        39_132,
        [85_507, 85_508, 85_509, 85_526, 85_527, 85_529],
        AimsAtCasterAndArea,
      ),
      #(29_888, [141_503, 174_070], AimsAtArea),
      #(39_068, [84_876, 126_516], AimsAtArea),
      #(39_646, [204_551, 204_560], AimsAtArea),
      #(47_080, [204_570], AimsAtArea),
    ],
    fn(one) {
      let #(spell4_id, row_ids, aim) = one
      let heals = tree_heals(tables:, spell4_id:)
      list.each(row_ids, fn(row_id) {
        assert list.key_find(heals, row_id) == Ok(aim)
          as {
            "the heal row "
            <> int.to_string(row_id)
            <> " of Spell4 "
            <> int.to_string(spell4_id)
            <> " is read aimed at "
            <> string.inspect(aim)
          }
      })
    },
  )
  assert list.key_find(tree_heals(tables:, spell4_id: 35_870), 85_062)
    == Ok(AimsAtCasterAndArea)
    as "Astral Infusion's periodic heal (targetFlags 5) ticks on the caster and the allies of the area"
  list.each(
    [
      #(33_257, [76_609, 76_778, 76_779, 76_780, 76_781]),
      #(35_870, [229_155, 229_164]),
    ],
    fn(one) {
      let #(spell4_id, row_ids) = one
      let proxies = tree_proxies(tables:, spell4_id:)
      list.each(row_ids, fn(row_id) {
        assert list.key_find(proxies, row_id) == Ok(spell_plan.OnCaster)
          as {
            "the Proxy row "
            <> int.to_string(row_id)
            <> " of Spell4 "
            <> int.to_string(spell4_id)
            <> " starts its child on the caster"
          }
      })
    },
  )
}

/// Energize's heal row aimed at the caster and the area with no delay: the instant row the
/// strike tells another player (`spell_plan.telling_of`).
fn instant_heal_at_the_area() -> Spell4Effects {
  Spell4Effects(..heal_aimed_at(flags: 5), delay_time: 0)
}

/// A friendly area's heal row is read for the allies only when the strike can check its target
/// apply prerequisite for another player: it knows an ally by its place and its health
/// (`prerequisite.of_struck`, `with_health`), so a gate on the casts held on the unit (types 15, 59,
/// 129) or on its own state (type 1, the level) cannot be told for an ally and the row keeps the
/// caster's own heal, as it did before the area found allies, while a gate on who the unit is (type
/// 39, a player), on its health percentage (type 40) or no gate lets it reach them. Each row is Energize's heal row aimed at the caster
/// and the area (flags 5) in a place that finds allies, behind a Prerequisite of one condition
/// planted for the case: no client row of a friendly area holds a gate the strike can tell.
pub fn a_friendly_area_heal_behind_a_gate_the_strike_cannot_check_for_an_ally_keeps_the_casters_own_heal_test() -> Nil {
  use <- owned_test.run(60_000)
  let place = spell_plan.RowPlace(..spell_tables.pressed, finds_allies: True)
  let aim_of_row_behind = fn(condition_type, comparison, value) {
    use tables <- fixture_tables.added(
      table: "Prerequisite",
      copy_of: 3,
      id: 99_907,
      with: [
        #("prerequisiteTypeId0", Integer(condition_type)),
        #("prerequisiteComparisonId0", Integer(comparison)),
        #("value0", Integer(value)),
      ],
    )
    let effect =
      Spell4Effects(
        ..instant_heal_at_the_area(),
        prerequisite_id_target_apply: 99_907,
      )
    let assert Ok(reading) =
      spell_plan.read_row(
        tables:,
        sources: spell_plan.sources_of(tables:),
        place:,
        effect:,
      )
    let assert [heal] =
      list.filter_map(spell_tables.planned_kinds(reading:), spell_plan.as_heal)
      as "the row is read as one heal"
    heal.aim
  }
  let cases = [
    #(15, 2, 35_023, AimsAtCaster, "the casts held on the unit (type 15)"),
    #(59, 1, 0, AimsAtCaster, "the stack count on the unit (type 59)"),
    #(1, 1, 5, AimsAtCaster, "the unit's own level (type 1)"),
    #(39, 1, 1, AimsAtCasterAndArea, "whether the unit is a player (type 39)"),
    #(
      40,
      6,
      30,
      AimsAtCasterAndArea,
      "the unit's health percentage (type 40), which the picture holds of an ally",
    ),
  ]
  list.each(cases, fn(one) {
    let #(condition_type, comparison, value, expected, reason) = one
    assert aim_of_row_behind(condition_type, comparison, value) == expected
      as { "a heal row at the caster and the area behind a gate on " <> reason }
  })
  let assert Ok(plain) =
    spell_tables.read_row(effect: instant_heal_at_the_area(), place:)
  let assert [heal] =
    list.filter_map(
      spell_tables.planned_kinds(reading: plain),
      spell_plan.as_heal,
    )
  assert heal.aim == AimsAtCasterAndArea
    as "a row behind no gate reaches the allies"
}

/// The six healing potions' heal row 69976 (flags 5, behind the type 15 gate of Spell4 35023:
/// "no live cast of Spell4 35023 has the unit as a target") is read as the caster's own heal in
/// the potion's place, which finds allies (mechanic 7, an area of order 1), so the potions
/// are planned.
pub fn a_healing_potions_area_heal_is_read_as_the_casters_own_heal_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let place_of =
    effect_row_read.places(tables:, effects: spell4_effects.all(tables))
  let place = place_of(35_008)
  assert place.finds_allies as "the potion's area finds allies"
  let assert Ok(row) =
    list.find(spell_plan.effects_of(sources:, spell4_id: 35_008), fn(effect) {
      effect.id == 69_976
    })
    as "row 69976 is among Spell4 35008's rows"
  let assert Ok(reading) =
    spell_plan.read_row(tables:, sources:, place:, effect: row)
    as "the potion's heal row is read, not refused"
  let assert [heal] =
    list.filter_map(spell_tables.planned_kinds(reading:), spell_plan.as_heal)
  assert heal.aim == AimsAtCaster as "the potion heals the caster alone"
}

// ---- Voidspring: a field whose heal orders its allies by lowest health ----

/// The area row 653's Spell4s: Voidspring's field 39261, its Surge alternate's 39265 and the
/// fields of the tiers 2 to 9 of both (`table_rows -- Spell4 39261 39265 51809 53493`).
const voidspring_fields = [
  39_261, 39_265, 51_809, 51_810, 51_811, 51_812, 51_813, 51_814, 51_815, 51_816,
  53_493, 53_494, 53_495, 53_496, 53_497, 53_498, 53_499, 53_500,
]

/// Whether the plan or the tier plans hold a spell left out for a heal on a struck unit.
fn left_out_for_a_struck_heal(
  left_out left_out: List(spell_plan.Unplanned),
  spell4_ids spell4_ids: List(Int),
) -> List(Int) {
  list.filter_map(left_out, fn(one) {
    case one.error, list.contains(spell4_ids, one.spell4_id) {
      spell_plan.HealOnStruckUnit(..), True -> Ok(one.spell4_id)
      _, _ -> Error(Nil)
    }
  })
}

/// An area ordered by the lowest health (targetSelection 4, the client's lowest absolute
/// health) finds the allies of a friendly spell as one ordered by distance or missing health
/// does: the spell's mechanic is beneficial and none of its rows hits foes. The order takes
/// the unit holding the least health first, whoever misses the most: of an ally holding 1000
/// of 1500 (500 missing) and one holding 3000 of 7000 (4000 missing) the first goes first, where
/// the order by missing health takes the second. A hostile mechanic finds no ally at order 4.
pub fn an_area_ordered_by_lowest_health_finds_the_allies_of_a_friendly_spell_test() -> Nil {
  use <- owned_test.run(5000)
  let heal_at_the_area =
    spell_tables.blank_effect(id: 3, spell: 1, effect_type: 10, target_flags: 5)
  assert finds_allies(
    flags: 9,
    effects: [heal_at_the_area],
    target_selection: 4,
  )
    as "Crisis Wave's mechanic with an area ordered by lowest health finds allies"
  assert !finds_allies(flags: 16, effects: [], target_selection: 4)
    as "a hostile mechanic finds no ally at order 4"
  let candidate = fn(unit_id, x, health, missing_health) {
    area.Candidate(
      unit_id:,
      at: area.Point(x:, z: 0.0),
      hit_radius: 0.0,
      health:,
      missing_health:,
    )
  }
  let candidates = [
    candidate(1, 2.0, 3000, 4000),
    candidate(2, 5.0, 1000, 500),
    candidate(3, 1.0, 6500, 0),
  ]
  let select = fn(order) {
    area.select_ordered(
      candidates:,
      centre: area.Pose(at: area.Point(x: 0.0, z: 0.0), yaw: 0.0),
      row: area.Row(
        min_range: 0.0,
        max_range: 10.0,
        degrees: 360.0,
        target_count: 2,
        order:,
      ),
      inside: area.InsideRow,
      seed: 0,
    )
  }
  assert select(area.LowestHealth) == [2, 1]
    as "the least health first (1000, then 3000), the unit holding 6500 left out by the count of 2"
  assert select(area.MissingMostHealth) == [1, 2]
    as "the control: the order by missing health takes the one missing 4000 first"
}

/// Voidspring (Spell4 39134, Spellslinger class 7, level 14) is planned: its Proxy 85646 starts the
/// field 39261 on the primary target, the field's area row 653 (targetSelection 4, 10 targets,
/// 0 to 10 m, 360 degrees) finds allies, and the field's Proxy 85651 (no tickTime, flags 4)
/// starts the child 39264 on each ally, whose Heal 85652 (targetFlags 2) heals the ally it is
/// started on. No refusal names it, so it leaves the list of unplanned abilities
/// (`table_rows -- Spell4Effects 85646 85651 85652`, `-- Spell4 39134 39261 39264`).
pub fn voidspring_plans_with_its_field_and_heal_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert Ok(left_out) =
    spell_plan.unplanned(tables:, area_checked: spell_area.checker)
    as "the plans load"
  assert !list.any(left_out, fn(one) { one.spell4_id == 39_134 })
    as "Voidspring is not listed unplanned"
  assert result.is_ok(spell_plan.in_plans(
    plans: spell_plan.plans_with_later(tables:),
    base: Spell4BaseId(23_481),
  ))
    as "the plans hold Voidspring's base 23481"
  assert list.key_find(tree_proxies(tables:, spell4_id: 39_134), 85_646)
    == Ok(spell_plan.OnPrimaryTarget)
    as "Proxy 85646 starts the field on the primary target"
  assert list.key_find(tree_proxies(tables:, spell4_id: 39_134), 85_651)
    == Ok(spell_plan.OnEachAlly)
    as "Proxy 85651 starts its child on each ally the field selects"
  assert list.key_find(tree_heals(tables:, spell4_id: 39_134), 85_652)
    == Ok(AimsAtPrimaryTarget)
    as "Heal 85652 heals the ally it is started on"
  let areas = spell_area.areas(tables:)
  let assert Ok(field) =
    spell_area.of_spell(areas:, spell4_id: Spell4Id(39_261))
    as "the field is in the areas"
  assert field.finds_allies as "the field's area finds allies"
  assert field.row
    == Some(area.Row(
      min_range: 0.0,
      max_range: 10.0,
      degrees: 360.0,
      target_count: 10,
      order: area.LowestHealth,
    ))
    as "area row 653: the 10 allies holding the least health inside 10 m, all round"
}

/// The 18 Spell4s of area row 653 (the fields of Voidspring, its Surge alternate and their
/// tiers 2 to 9) all find allies, the tiers 2 to 9 of Voidspring (Spell4 51800 to 51807) are
/// planned, and none of these is refused for a heal on a struck unit (the Surge alternate's
/// field 39265 starts 39412 with Heal 86252 in the same way).
pub fn voidspring_tiers_two_to_nine_and_the_surge_field_plan_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let areas = spell_area.areas(tables:)
  assert list.length(voidspring_fields) == 18 as "area row 653 holds 18 Spell4s"
  list.each(voidspring_fields, fn(spell4_id) {
    let assert Ok(field) =
      spell_area.of_spell(areas:, spell4_id: Spell4Id(spell4_id))
      as { "Spell4 " <> int.to_string(spell4_id) <> " is in the areas" }
    assert field.finds_allies
      as {
        "the field "
        <> int.to_string(spell4_id)
        <> " of area row 653 finds allies"
      }
  })
  let tiers = [51_800, 51_801, 51_802, 51_803, 51_804, 51_805, 51_806, 51_807]
  let tier_plans = spell_plan.tier_plans(tables:)
  list.each(tiers, fn(spell4_id) {
    assert result.is_ok(spell_plan.in_tier_plans(
      tier_plans:,
      spell4_id: Spell4Id(spell4_id),
    ))
      as {
        "the tier row "
        <> int.to_string(spell4_id)
        <> " of Voidspring is planned"
      }
  })
  let ids = list.append(tiers, [39_134, 47_600, ..voidspring_fields])
  assert left_out_for_a_struck_heal(
      left_out: spell_plan.unplanned_tiers(tables:),
      spell4_ids: ids,
    )
    == []
    as "no tier of Voidspring is left out for a heal on a struck unit"
  let assert Ok(left_out) =
    spell_plan.unplanned(tables:, area_checked: spell_area.checker)
    as "the plans load"
  assert left_out_for_a_struck_heal(left_out:, spell4_ids: ids) == []
    as "neither Voidspring nor its Surge alternate is"
  assert list.key_find(tree_heals(tables:, spell4_id: 39_134), 86_252)
    == Ok(AimsAtPrimaryTarget)
    as "the Surge alternate's Heal 86252 is read in the tree of Voidspring"
}

/// A heal that aims at the primary target of a child a Proxy starts on each struck unit is still
/// refused when that unit is not one an ally field selected: over the client's tables, the heal
/// rows of the children of foe areas whose flags name the primary target (bit 2) read as
/// `HealOnStruckUnit`, while Voidspring's 85652 and the Surge alternate's 86252, whose children
/// 39264 and 39412 are started by a field that selects allies, do not.
pub fn a_heal_whose_aim_names_a_unit_the_field_did_not_select_is_still_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let rows = spell4_effects.all(tables)
  let place_of = effect_row_read.places(tables:, effects: rows)
  let struck = spell_plan.struck_unit_children(tables:, effects: rows)
  assert !list.any([39_264, 39_412], fn(spell4_id) {
    dict.has_key(struck, spell4_id)
  })
    as "the children of Voidspring's field are started on allies, not on struck units"
  let heals_a_struck_unit =
    list.filter(rows, fn(row) {
      dict.has_key(struck, row.spell_id)
      && { row.effect_type == 10 || row.effect_type == 118 }
      && int.bitwise_and(row.target_flags, 2) != 0
    })
  assert heals_a_struck_unit != []
    as "the client's tables hold heals on the primary target of a struck-unit child"
  list.each(heals_a_struck_unit, fn(row) {
    assert case
      spell_plan.read_row(
        tables:,
        sources:,
        place: place_of(row.spell_id),
        effect: row,
      )
    {
      Error(spell_plan.HealOnStruckUnit(..)) -> True
      _ -> False
    }
      as {
        "the heal row "
        <> int.to_string(row.id)
        <> " in a child on each struck unit is refused"
      }
  })
  list.each([#(39_264, 85_652), #(39_412, 86_252)], fn(one) {
    let #(spell4_id, row_id) = one
    let assert Ok(row) = list.find(rows, fn(row) { row.id == row_id })
      as "the heal row is in the table"
    assert result.is_ok(spell_plan.read_row(
      tables:,
      sources:,
      place: place_of(spell4_id),
      effect: row,
    ))
      as {
        "the heal row "
        <> int.to_string(row_id)
        <> " of an ally field's child is read"
      }
  })
}

/// The area row 604 (targetSelection 4, 2 targets, 0 to 10 m, 360 degrees), which only the
/// Engineer Disruptive Module's tier 9 child 56136 ("Shield Heal aoe - Tier bonus", Spell4 of
/// the tier 56119) uses, now finds allies, so that child's HealShields row 133966 (targetFlags
/// 7: the caster, the primary target and the area) is read aimed at all three
/// (`table_rows -- Spell4Effects 133966`, `-- Spell4AoeTargetConstraints 604`).
pub fn a_tier_child_whose_area_is_ordered_by_lowest_health_reads_its_shield_heal_at_the_area_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let assert Ok(tier) =
    spell_plan.in_tier_plans(
      tier_plans: spell_plan.tier_plans(tables:),
      spell4_id: Spell4Id(56_119),
    )
    as "the Disruptive Module's tier 9 is planned"
  assert list.key_find(heal_aims(spell: tier), 133_966)
    == Ok(spell_plan.AimsAtCasterPrimaryTargetAndArea)
    as "the shield heal 133966 of the child 56136 is aimed at the caster, the primary target and the area"
}

/// The spells of the class ability trees: each planned ability and each of its tiers, with
/// the children their Proxies start.
fn class_tree_spells(
  tables tables: table_store.Tables,
) -> List(spell_plan.Spell) {
  list.append(
    dict.values(spell_plan.plans_with_later(tables:)),
    dict.values(spell_plan.tier_plans(tables:)),
  )
  |> list.flat_map(with_children)
}

fn with_children(spell: spell_plan.Spell) -> List(spell_plan.Spell) {
  [
    spell,
    ..list.flat_map(spell.effects, fn(planned) {
      case planned.kind {
        spell_plan.ProxyEffect(proxy:) -> with_children(proxy.spell)
        _ -> []
      }
    })
  ]
}

/// Whether the plan holds the row and, for a heal, aims it at the area.
fn read_for_allies(spell spell: spell_plan.Spell, row row: Int) -> Bool {
  list.any(spell.effects, fn(planned) {
    planned.effect_id == Spell4EffectsId(row)
    && case planned.kind {
      spell_plan.HealEffect(heal:) -> spell_plan.reaches_area(aim: heal.aim)
      _ -> True
    }
  })
}

pub fn the_four_pulsing_heals_are_planned_at_every_tier_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let tiers = spell_tier.tiers(tables:)
  let abilities = [
    #("Projected Spirit", 21_812),
    #("Warden", 19_379),
    #("Runic Healing", 23_012),
    #("Emission", 38_210),
  ]
  list.each(abilities, fn(ability) {
    let #(name, base) = ability
    assert dict.has_key(spell_plan.plans_with_later(tables:), base)
      as { name <> " tier 1 is planned" }
    list.each([2, 3, 4, 5, 6, 7, 8, 9], fn(tier) {
      assert result.is_ok(spell_plan.tier_plan(
        tier_plans: spell_plan.tier_plans(tables:),
        tiers:,
        base: Spell4BaseId(base),
        tier:,
      ))
        as { name <> " tier " <> int.to_string(tier) <> " is planned" }
    })
  })
  let rows_of_the_four =
    list.filter(spell4.all(tables), fn(row) {
      list.any(abilities, fn(ability) {
        ability.1 == row.spell4_base_id_base_spell
      })
    })
    |> list.map(fn(row) { row.id })
  let assert Ok(left_out) =
    spell_plan.unplanned(tables:, area_checked: spell_area.checker)
  assert list.filter(
      list.append(left_out, spell_plan.unplanned_tiers(tables)),
      fn(one) { list.contains(rows_of_the_four, one.spell4_id) },
    )
    == []
    as "none of the four abilities' spells is left out"
}

/// Every row of a class ability that heals an ally, gives it a shield, or gives it a buff or
/// a proc at a friendly area is read for allies: the types 10, 118, 29, 11 and 14 with the
/// area bit of targetFlags (4). A row that is not stands in the list with its reason.
pub fn every_class_ability_that_heals_or_buffs_allies_reaches_them_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let areas = spell_area.areas(tables:)
  let rows_of = spell_plan.effects_by_spell(tables:)
  let not_read =
    class_tree_spells(tables:)
    |> list.filter(fn(spell) {
      spell_area.of_spell(areas:, spell4_id: spell.spell4_id)
      |> result.map(fn(found) { found.finds_allies })
      == Ok(True)
    })
    |> list.flat_map(fn(spell) {
      dict.get(rows_of, spell.spell4_id.value)
      |> result.unwrap([])
      |> list.filter(fn(row) {
        list.contains([10, 118, 29, 11, 14], row.effect_type)
        && int.bitwise_and(row.target_flags, 4) != 0
        && !read_for_allies(spell:, row: row.id)
      })
      |> list.map(fn(row) { row.id })
    })
    |> set.from_list
    |> set.to_list
    |> list.sort(int.compare)
  // Spellslinger Affinity 39063 and its tier 9 forms 49739 to 49746 hold a proc of event
  // kind 76 on each ally, Warrior Power Link's buffs 79787 and 79791 to 79798 one of kind 12,
  // and Esper Phantasmal Armor's child 77864 asks for a cast the ally holds (Prerequisite
  // 36645, type 15, of Spell4 54806), which the strike does not read for another player.
  let waits =
    spell_plan.ProcKindWaits(
      76,
      "a spell of another unit landing on the holder",
    )
  let held = spell_plan.ProcHeldByAnotherUnit(5)
  let listed =
    list.flatten([
      [#(39_063, 85_628, waits), #(49_739, 207_604, waits)],
      list.map(
        [
          #(49_740, 207_607),
          #(49_741, 207_608),
          #(49_742, 207_609),
          #(49_743, 207_610),
          #(49_744, 207_611),
          #(49_745, 207_612),
          #(49_746, 207_613),
        ],
        fn(row) { #(row.0, row.1, waits) },
      ),
      [
        #(77_864, 203_809, spell_plan.AimedAtOtherUnits),
        #(79_787, 217_408, held),
      ],
      list.map(
        [
          #(79_791, 217_416),
          #(79_792, 217_417),
          #(79_793, 217_418),
          #(79_794, 217_419),
          #(79_795, 217_420),
          #(79_796, 217_421),
          #(79_797, 217_422),
          #(79_798, 217_423),
        ],
        fn(row) { #(row.0, row.1, held) },
      ),
    ])
  assert not_read
    == list.map(listed, fn(one) { one.1 }) |> list.sort(int.compare)
  let sources = spell_plan.sources_of(tables:)
  let place_of =
    effect_row_read.places(tables:, effects: spell4_effects.all(tables))
  list.each(listed, fn(one) {
    let #(spell4_id, row_id, why) = one
    let assert Ok(row) =
      list.find(spell_plan.effects_of(sources:, spell4_id:), fn(effect) {
        effect.id == row_id
      })
      as "the row is among its spell's rows"
    assert spell_plan.read_row(
        tables:,
        sources:,
        place: place_of(spell4_id),
        effect: row,
      )
      == Ok(spell_plan.LeftOut(why:))
      as { "why row " <> int.to_string(row_id) <> " is not read" }
  })
}
