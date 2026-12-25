//// The Interrupt Armor rows of the plan (`genesis_prime/shared/spell/spell_plan`
//// `PropertyModifier.armor`, `genesis_prime/shared/spell/effect_kind`). Expected values come
//// from these places.
//// - `Spell4Effects.effectType.52`: a ModifyInterruptArmor row adds dataBits00 points to
////   the unit it lands on for durationTime; dataBits01 1 or 0 says whether the points
////   are taken back at the end (the test spells 42697 'Test IA - Modify +2 Remove', row
////   97340: targetFlags 1, dataBits00 2, durationTime 10000, dataBits01 1; and 42698
////   'Modify +2 No Remove', row 97343: the same with dataBits01 0), and the client
////   clamps the armor to property 44, so the row is a property change too
////   (`table_rows -- Spell4Effects spellId=42697`, `=42698`, `UnitProperty2 44`).
//// - Row 199192 of Spell4 76766 (targetFlags 2, dataBits00 1, durationTime 5000,
////   dataBits01 0), which Esper's Proxy 178143 (targetFlags 1) starts on the caster;
////   row 210820 of Spell4 79875 (targetFlags 2, dataBits00 2, durationTime 8000,
////   dataBits01 1), which Warrior's Proxy 210822 starts behind Prerequisite 37438
////   (`table_rows -- Spell4Effects spellId=76766`, `=79875`, `=46867`, `=58586`).
//// - Row 105619 of type 52 (targetFlags 4): aimed at the units a go strikes, which the
////   creature side holds (`creature_control`).
//// - `opcode.0x7f4.effect_time`: a row whose Spell4Effects flags have bit 2 never ends;
////   8 rows of type 52 hold it (`table_rows -- Spell4Effects 210961`: flags 2).
//// - `Spell4Effects.targetFlags`: bit 1 the caster, 2 the primary target, 4 the area. The
////   server's present simplification is that the primary target of a cast on the caster
////   is the caster, so a flags-2 row of such a spell reaches the caster; a child a Proxy
////   starts on each struck unit has that unit as its primary target.
//// The rows are in memory except in the last test, which reads the client's tables.

import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects.{
  type Spell4Effects, Spell4Effects,
}
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasting.{LastingRow}
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan.{
  AimsAtCaster, AimsAtPrimaryTarget, Always, GatedOnCaster, InterruptArmor,
}
import genesis_prime/shared/spell/spend
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/planted_table.{type Cell, Integer}
import support/spell_tables
import tools/coverage/effect_row
import tools/owned_test
import unit/cast/cast_support
import unitest

/// Telekinetic Strike's Spell4, whose tree the planted rows hold (`spell_tables`).
const strike = 32_893

/// A type 52 row of the planted spell aimed by `target_flags`, in every phase, with
/// these columns beside its id, spell and type.
fn armor_row(
  id id: Int,
  target_flags target_flags: Int,
  columns columns: List(#(String, Cell)),
) -> List(Cell) {
  spell_tables.effect_row_over(
    id:,
    effect_type: 52,
    target_flags:,
    defaults: [],
    columns:,
  )
}

fn modifiers_of(row row: List(Cell)) -> List(spell_plan.PropertyModifier) {
  spell_tables.planned_payloads(row:, as_kind: spell_plan.as_modifier)
}

// ---- the rows of the plan ----

pub fn an_interrupt_armor_row_aimed_at_the_caster_is_read_with_its_points_time_and_take_back_test() -> Nil {
  use <- owned_test.run(60_000)
  assert modifiers_of(
      row: armor_row(id: 97_340, target_flags: 1, columns: [
        #("dataBits00", Integer(2)),
        #("dataBits01", Integer(1)),
        #("durationTime", Integer(10_000)),
      ]),
    )
    == [
      spell_plan.PropertyModifier(
        effect_id: Spell4EffectsId(97_340),
        phase_flags: -1,
        change: spell_plan.PropertyChange(
          cast_support.raising_interrupt_armor_threshold(points: 2.0),
        ),
        row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 10_000)),
        condition: Always,
        tag: spend.EqualTo(value: 0),
        armor: Some(InterruptArmor(
          points: 2,
          takes_back: True,
          aim: AimsAtCaster,
        )),
        factor: None,
      ),
    ]
    as "row 97340: +2 for 10000 ms from the go, dataBits01 1 takes the points back; the armor row is a x 1.0 + 2 change of property 44"
  let assert [kept] =
    modifiers_of(
      row: armor_row(id: 97_343, target_flags: 1, columns: [
        #("dataBits00", Integer(2)),
        #("dataBits01", Integer(0)),
        #("durationTime", Integer(10_000)),
      ]),
    )
  assert kept.armor
    == Some(InterruptArmor(points: 2, takes_back: False, aim: AimsAtCaster))
    as "row 97343: dataBits01 0 keeps the armor up to the new maximum"
}

pub fn an_interrupt_armor_row_aimed_at_the_primary_target_of_a_child_on_the_caster_is_read_test() -> Nil {
  use <- owned_test.run(5000)
  // Row 199192 of Spell4 76766, as the client holds it: targetFlags 2, +1, 5000 ms,
  // dataBits01 0.
  let row =
    spell4_effects_row(
      id: 199_192,
      spell: 76_766,
      target_flags: 2,
      points: 1,
      duration_ms: 5000,
      data_bits01: 0,
    )
  let assert Ok(read) =
    spell_plan.interrupt_armor_of(
      spell4_id: 76_766,
      effect: row,
      condition: Always,
    )
  assert read.armor
    == Some(InterruptArmor(
      points: 1,
      takes_back: False,
      aim: AimsAtPrimaryTarget,
    ))
    as "targetFlags 2 is the primary target"
  assert read.row
    == LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 5000))
  assert spell_tables.read_row(effect: row, place: spell_tables.pressed)
    == Ok(
      spell_plan.Applied(
        spell_plan.ReadEffects(effects: [
          spell_plan.effect_of(kind: spell_plan.ModifierEffect(read)),
        ]),
      ),
    )
    as "Proxy 178143 has targetFlags 1: spell_plan.target_of starts the child on the caster, whose primary target is the caster"
}

pub fn an_interrupt_armor_row_aimed_at_the_primary_target_of_a_child_on_each_struck_unit_fails_the_load_test() -> Nil {
  use <- owned_test.run(5000)
  let row =
    spell4_effects_row(
      id: 199_192,
      spell: 76_766,
      target_flags: 2,
      points: 1,
      duration_ms: 5000,
      data_bits01: 0,
    )
  let on_each_struck =
    spell_tables.started_on_each_struck(
      spell4_id: 58_586,
      proxy_effect_id: 178_143,
    )
  assert spell_tables.read_row(effect: row, place: on_each_struck)
    == Error(spell_plan.InterruptArmorOnStruckUnit(
      spell4_id: 58_586,
      proxy_effect_id: 178_143,
      effect_id: 199_192,
    ))
    as "the child's primary target is a struck unit, and Interrupt Armor on one is not built"
  assert spell_tables.read_row(
      effect: spell_tables.blank_effect(
        id: 199_192,
        spell: 76_766,
        effect_type: 52,
        target_flags: 1,
      ),
      place: on_each_struck,
    )
    |> result.is_ok
    as "a row that names the caster alone reaches the caster, whichever unit the child is cast on"
  assert list.map([3, 7], fn(flags) {
      spell_tables.read_row(
        effect: spell_tables.blank_effect(
          id: 199_192,
          spell: 76_766,
          effect_type: 52,
          target_flags: flags,
        ),
        place: on_each_struck,
      )
    })
    == list.repeat(
      Error(spell_plan.InterruptArmorOnStruckUnit(
        spell4_id: 58_586,
        proxy_effect_id: 178_143,
        effect_id: 199_192,
      )),
      2,
    )
    as "a row that names the caster and the primary target also names the struck unit, which no armor is built on, so the load fails as it does for flags 2"
}

pub fn a_planted_area_proxys_child_holding_an_interrupt_armor_row_on_its_primary_target_fails_the_plan_test() -> Nil {
  use <- owned_test.run(60_000)
  // The planted Telekinetic Strike (32893) holds Proxy 62204, aimed at the area (targetFlags
  // 4), which starts 30900 on each unit it strikes (`spell_tables`).
  assert spell_tables.plan_error(
      row: armor_row(id: 99_054, target_flags: 2, columns: [
        #("spellId", Integer(30_900)),
        #("dataBits00", Integer(1)),
        #("durationTime", Integer(5000)),
      ]),
    )
    == spell_plan.InterruptArmorOnStruckUnit(
      spell4_id: strike,
      proxy_effect_id: 62_204,
      effect_id: 99_054,
    )
    as "the child's primary target is a struck unit, so the load fails, naming the Proxy and the row"
  assert spell_tables.plan_error(
      row: armor_row(id: 99_055, target_flags: 3, columns: [
        #("spellId", Integer(30_900)),
        #("dataBits00", Integer(1)),
        #("durationTime", Integer(5000)),
      ]),
    )
    == spell_plan.InterruptArmorOnStruckUnit(
      spell4_id: strike,
      proxy_effect_id: 62_204,
      effect_id: 99_055,
    )
    as "a row that includes the caster also names the primary target, a struck unit, so the load fails as it does for flags 2"
}

pub fn an_interrupt_armor_row_aimed_only_at_struck_units_is_left_out_test() -> Nil {
  use <- owned_test.run(60_000)
  // Row 105619 has targetFlags 4: the creature side's.
  assert modifiers_of(
      row: armor_row(id: 105_619, target_flags: 4, columns: [
        #("dataBits00", Integer(1)),
        #("durationTime", Integer(5000)),
      ]),
    )
    == []
    as "aimed only at the area, it is left out of the plan"
  assert list.length(
      modifiers_of(
        row: armor_row(id: 105_620, target_flags: 1, columns: [
          #("dataBits00", Integer(1)),
          #("durationTime", Integer(5000)),
        ]),
      ),
    )
    == 1
    as "while the same row aimed at the caster is read, so the plan does read type 52"
  assert list.map([4, 6], fn(flags) {
      modifiers_of(
        row: armor_row(id: 105_619, target_flags: flags, columns: [
          #("durationTime", Integer(5000)),
        ]),
      )
    })
    == [[], []]
    as "4 and 6 aim only at other units"
}

pub fn an_interrupt_armor_row_with_an_unknown_data_bits01_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  assert spell_tables.plan_error(
      row: armor_row(id: 99_052, target_flags: 1, columns: [
        #("dataBits00", Integer(1)),
        #("dataBits01", Integer(2)),
        #("durationTime", Integer(5000)),
      ]),
    )
    == spell_plan.InterruptArmorTakeBackNotRead(
      spell4_id: strike,
      effect_id: 99_052,
      value: 2,
    )
    as "the 38 rows hold dataBits01 0 and 1 only, and nothing says what another value means"
}

pub fn an_interrupt_armor_row_with_flags_bit_2_has_no_end_test() -> Nil {
  use <- owned_test.run(60_000)
  // Row 210961 of Spell4 79917: flags 2, no duration, delay 150000.
  let assert [row] =
    modifiers_of(
      row: armor_row(id: 99_053, target_flags: 1, columns: [
        #("flags", Integer(2)),
        #("dataBits00", Integer(1)),
        #("dataBits01", Integer(1)),
      ]),
    )
  assert row.row == LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved)
    as "the client gives an effect whose flags have bit 2 no end timer"
}

// ---- the kinds ----

pub fn effect_kind_reads_interrupt_armor_aimed_at_the_caster_test() -> Nil {
  use <- owned_test.run(5000)
  assert effect_kind.kind_of(effect_type: 52) == effect_kind.InterruptArmor
  assert effect_kind.is_read(effect_type: 52)
    as "the measure counts type 52 handled"
  let read = fn(flags) {
    effect_kind.is_row_read(effect_type: 52, target_flags: flags)
  }
  assert list.map([1, 2, 4, 5], read) == [True, True, False, True]
    as "read for the caster (bit 1) or the primary target alone (2), which a spell cast on the caster makes the caster; 4 aims at the area only"
}

// ---- the client's tables ----

pub fn spectral_forms_child_holds_one_interrupt_armor_for_five_seconds_kept_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert [esper] =
    list.filter(
      spell_plan.payloads(
        spell: cast_support.planned_spell(base: 38_012, spell4_id: 76_766),
        as_kind: spell_plan.as_modifier,
      ),
      fn(row) { row.effect_id == Spell4EffectsId(199_192) },
    )
    as "Spell4Effects spellId=76766: the child holds row 199192"
  assert esper.armor
    == Some(InterruptArmor(
      points: 1,
      takes_back: False,
      aim: AimsAtPrimaryTarget,
    ))
    as "+1, dataBits01 0"
  assert esper.row
    == LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 5000))
    as "5000 ms"
  assert esper.change
    == spell_plan.PropertyChange(cast_support.raising_interrupt_armor_threshold(
      points: 1.0,
    ))
  let assert [warrior] =
    list.filter(
      spell_plan.payloads(
        spell: cast_support.planned_spell(base: 30_828, spell4_id: 79_875),
        as_kind: spell_plan.as_modifier,
      ),
      fn(row) { row.effect_id == Spell4EffectsId(210_820) },
    )
    as "Spell4Effects spellId=79875: the child holds row 210820"
  assert warrior.armor
    == Some(InterruptArmor(
      points: 2,
      takes_back: True,
      aim: AimsAtPrimaryTarget,
    ))
    as "+2, dataBits01 1"
  assert warrior.row
    == LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 8000))
    as "8000 ms"
  let assert [gated] =
    list.filter(
      spell_plan.payloads(
        spell: cast_support.planned_spell(base: 30_828, spell4_id: 46_867),
        as_kind: spell_plan.as_proxy,
      ),
      fn(proxy) { proxy.effect_id == Spell4EffectsId(210_822) },
    )
    as "Spell4Effects spellId=46867: Proxy 210822 starts 79875"
  let assert GatedOnCaster(gates: [_]) = gated.condition
    as "Proxy 210822 has prerequisiteIdCasterApply 37438"
  let rows = spell4_effects.all(client_tables.shared())
  let type_52 = list.filter(rows, fn(row) { row.effect_type == 52 })
  assert list.length(type_52) == 38
    as "`table_rows -- Spell4Effects effectType=52`: 38 rows"
  let unread =
    effect_row.unread_by_type(tables: client_tables.shared(), effects: rows)
  assert dict.get(unread, 52) == Ok(1)
    as "37 are read; only row 105619 (targetFlags 4) is not"
  // Row 100384 (targetFlags 2) of Spell4 43457 is read: Proxy 99382 (targetFlags 4, no tickTime)
  // of Spell4 43456 starts 43457 on each ally of an area that finds the caster's allies, so its
  // primary target is a player and the armor lands on it. The client names 43456 "[TS] Trash
  // - Pell - 2H Staff - Invocation", a test spell of a creature, and no spell of its base is
  // among the plans, so no player's press reaches it.
  let assert Ok(child) =
    spell_tables.planned_alone(
      tables: client_tables.shared(),
      spell4_id: 43_457,
    )
    as "Spell4 43457 plans alone"
  let assert [armor] =
    list.filter(
      spell_plan.payloads(spell: child, as_kind: spell_plan.as_modifier),
      fn(row) { row.effect_id == Spell4EffectsId(100_384) },
    )
    as "Spell4 43457 holds row 100384"
  assert option.is_some(armor.armor)
    && spell_plan.modifier_aim(modifier: armor) == AimsAtPrimaryTarget
    as "row 100384 is an Interrupt Armor row aimed at the primary target"
  let assert Ok(parent) =
    spell4.get(tables: client_tables.shared(), id: Spell4Id(43_456))
  assert string.starts_with(parent.description, "[TS]")
    as "Spell4 43456 is a test spell by its name"
  assert !set.contains(
    spell_tables.bases_the_plans_hold(tables: client_tables.shared()),
    parent.spell4_base_id_base_spell,
  )
    as "no ability among the plans holds a spell of the base of 43456"
  Nil
}

fn spell4_effects_row(
  id id: Int,
  spell spell: Int,
  target_flags target_flags: Int,
  points points: Int,
  duration_ms duration_ms: Int,
  data_bits01 data_bits01: Int,
) -> Spell4Effects {
  Spell4Effects(
    ..spell_tables.blank_effect(id:, spell:, effect_type: 52, target_flags:),
    duration_time: duration_ms,
    data_bits00: points,
    data_bits01:,
  )
}
