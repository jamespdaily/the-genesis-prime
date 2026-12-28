//// The tree of casts each class's level-1 ability starts (`genesis_prime/shared/spell/spell_plan`).
//// Expected values come from the client's rows, which the fact file records and
//// `table_rows` prints, each named at the assertion: `Spell4.32893` (Telekinetic
//// Strike), `Spell4.32812` (Crush), `Spell4.38791` (Stagger), `Spell4.29874` and
//// `Spell4.32809` with `Spell4CastResult.vital_cost` (the short vitals),
//// `Spell4Effects.effectType.26` (a Proxy starts a spell),
//// `SpellPhase.phaseDelay` with `0x14055e180` (the phases), `0x14046afc0` and
//// `0x1403b14c0` (the global cooldown), `Spell.CodeEnumCastMethod`,
//// `cast.current_cast` with `Spell4Base.castBarType` and `Spell4.thresholdTime`
//// (the cast bar of each method), `Spell4Thresholds.spell4IdToCast` with
//// `0x1403bfd60` (the stages), `0x14053d1f0` (a channel's gos), `0x14053e5a0` (the
//// cooldown of each method) and `Spell4CastResult.vital_cost`. The
//// planted tables hold those rows (`spell_tables`); the real tables are read
//// where the client is present. A missing row and a cycle are planted.

import genesis_prime/data/table/id.{ClassId, Spell4BaseId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/spell_phase
import genesis_prime/shared/item/loadout
import genesis_prime/shared/spell/spell_plan.{
  type Spell, Always, AtFirstGo, AtLastGo, Channel, Channeled, ChargeRelease,
  GlobalCooldown, Multiphase, Normal, NotAtAGo, PrimaryWeapon, RapidTap,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import qcheck
import shared/quest/prerequisite_support
import support/client_tables
import support/fixture_tables
import support/number_support
import support/planted_table.{Integer}
import support/spell_tables
import tools/owned_test
import unitest

fn planted(base base: Int) -> Spell {
  let assert Ok(spell) =
    spell_plan.in_plans(
      plans: spell_tables.fixture_plans(),
      base: Spell4BaseId(base),
    )
    as "the planted class holds the ability"
  spell
}

pub fn telekinetic_strike_takes_1250_ms_has_a_global_cooldown_of_1000_ms_that_blocks_and_one_child_on_the_caster_test() -> Nil {
  use <- owned_test.run(60_000)
  let spell = planted(base: 19_102)
  assert spell.spell4_id == Spell4Id(32_893)
  assert spell.method == Normal
    as "Spell.CodeEnumCastMethod 0, Spell4Base 19102"
  assert spell.cast_time_ms == 1250 as "Spell4.32893: castTime 1250"
  assert spell.cooldown_ms == 0 as "Spell4.32893: no cooldown of its own"
  assert spell.cast_bar == spell_plan.ShowsCastBar
    as "Spell4Base 19102: castBarType 1 with a cast time, so the client shows the bar and keeps it as the current cast (cast.current_cast)"
  assert !spell.ignores_casting && !spell.free_while_live
    as "Spell4.32893: propertyFlags 0x4000002 has neither 0x1, 0x10 nor 0x40"
  assert spell.global_cooldown
    == GlobalCooldown(refused_while_running: True, starts_for_ms: Some(1000))
    as "kind 0 is refused while the global cooldown runs and starts it (0x1403b14c0, 0x14046afc0); SpellCoolDown row 213 is 1000 ms"
  assert spell.costs == [] && spell.requirements == []
  assert spell.phase_delays_ms == []
  let assert [proxy] = spell_plan.payloads(spell:, as_kind: spell_plan.as_proxy)
    as "Spell4Effects 62204 is the one Proxy; 62159, the damage, starts no cast"
  assert proxy.spell.spell4_id == Spell4Id(30_900)
    as "Spell4Effects.effectType.26: dataBits00 is the Spell4 it starts"
  assert proxy.delay_ms == 0
  assert proxy.condition == Always
  assert spell_plan.go_times_ms(spell:) == [1250]
    as "a spell that is not Multiphase has the one go, at the end of its cast time"
}

pub fn crush_starts_its_child_100_ms_after_its_go_and_blocks_and_starts_no_global_cooldown_test() -> Nil {
  use <- owned_test.run(60_000)
  let spell = planted(base: 19_022)
  assert spell.cooldown_ms == 35_000 as "Spell4.32812: cooldown 35 s"
  assert spell.global_cooldown
    == GlobalCooldown(refused_while_running: False, starts_for_ms: None)
    as "kind 3 is neither refused by the global cooldown nor starts it (opcode.0x7ff.root_parent: kind 3 for the abilities' children)"
  let assert [proxy] = spell_plan.payloads(spell:, as_kind: spell_plan.as_proxy)
  assert proxy.spell.spell4_id == Spell4Id(42_297)
    as "Spell4.32812: the Proxy starts 42297"
  assert proxy.delay_ms == 100 as "Spell4.32812: delayTime 100"
  assert proxy.spell.global_cooldown.starts_for_ms == None
}

pub fn stagger_needs_no_target_and_proxies_a_multiphase_spell_whose_four_phases_each_start_the_damage_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  let spell = planted(base: 23_173)
  assert spell.ignores_casting
    as "Spell4.38791: propertyFlags 0x4000003 has 0x1, so a press of Stagger is never refused 13"
  assert spell.weapon == PrimaryWeapon
    as "Spell4Base 23173: weaponSlot 1 (0x1403afb10)"
  assert spell.global_cooldown
    == GlobalCooldown(refused_while_running: False, starts_for_ms: Some(750))
    as "kind 1 starts the global cooldown and is not refused by it; row 180 is 750 ms"
  let assert [staggering, fluff] =
    spell_plan.payloads(spell:, as_kind: spell_plan.as_proxy)
    as "Spell4Effects 83853 and 114677 are the two Proxies of Spell4 38791"
  assert fluff.spell.spell4_id == Spell4Id(48_585) && fluff.phase_flags == -1
    as "Spell4Effects 114677: a Proxy to 48585 (the Stalker's Assault Consumer Fluff) in every phase"
  assert staggering.spell.spell4_id == Spell4Id(38_780)
  assert staggering.spell.cast_bar == spell_plan.HidesCastBar
    as "Spell4Base 23162: castBarType 0, so the client never makes 38780 the current cast (Spell4Base.castBarType)"
  assert staggering.spell.method == spell_plan.Multiphase
    as "Spell.CodeEnumCastMethod 8; Spell4.38791"
  assert staggering.spell.phase_delays_ms == [166, 200, 167, 167]
    as "SpellPhase 3717 to 3720: phaseDelay in order index order"
  assert spell_plan.go_times_ms(spell: staggering.spell) == [166, 366, 533, 700]
    as "each delay is the gap after the phase before (SpellPhase.phaseDelay)"
  list.each([0, 1, 2, 3], fn(phase) {
    let assert [hit, ..others] =
      spell_plan.in_phase(
        spell: staggering.spell,
        phase:,
        spent: None,
        as_kind: spell_plan.as_proxy,
      )
      as {
        "phase "
        <> int.to_string(phase)
        <> " has a Proxy (phaseFlags 1, 2, 4, 8)"
      }
    assert hit.spell.spell4_id == Spell4Id(38_781)
      as "Spell4.38791: each phase proxies 38781"
    // The last phase (flag 8) holds two Proxies more, 208128 to 79220 and 208198 to
    // 79229, each behind Prerequisite 37037 (Spell4Effects, spellId 38780).
    assert list.map(others, fn(other) { other.spell.spell4_id })
      == case phase {
        3 -> [Spell4Id(79_220), Spell4Id(79_229)]
        _ -> []
      }
  })
}

pub fn a_cost_reads_its_resource_slot_and_the_result_of_that_slot_test() -> Nil {
  use <- owned_test.run(60_000)
  assert planted(base: 19_019).costs
    == [spell_plan.SpendAllCost(slot: 1, amount: 1, result: 51)]
    as "Spell4CastResult.vital_cost: Mind Burst, type 6 (Resource1) of 1, slot 1, gives 51 (0x1403b3320); Spell4 32809 has innateCostEMMId0 4, which takes every point"
  let gamma_rays = planted(base: 16_322)
  assert gamma_rays.costs == [spell_plan.ClassVitalCost(vital: 18, amount: 2)]
    as "Spell4.16322's innateCostType0 is 18 and innateCost0 2: no case of its own in 0x1403b3320, so the class mechanic's check (0x1405e7980) finds the slots of the caster's class when the press is checked"
  assert gamma_rays.weapon == PrimaryWeapon
  assert list.length(spell_plan.payloads(
      spell: gamma_rays,
      as_kind: spell_plan.as_proxy,
    ))
    == 2
    as "Spell4.29874: Proxies to 34775 and 35886"
}

pub fn a_spell_row_a_tree_names_that_the_tables_lack_fails_the_build_naming_the_table_and_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = spell_tables.fixture_rows()
  let result =
    spell_tables.with_loaded(
      reaching: [#("SpellLevel", 647)],
      rows: spell_spell4_without(rows:, ids: [30_900]),
      body: fn(tables) { spell_plan.build(tables:) },
    )
  assert result == Error(spell_plan.NoRow(table: "Spell4", id: 30_900))
    as "62204 proxies 30900, which has no Spell4 row: the load names the table and the id"
}

/// The planted rows with one more effect row.
fn with_effect(effect effect: List(planted_table.Cell)) -> spell_tables.Rows {
  let rows = spell_tables.fixture_rows()
  spell_tables.Rows(..rows, spell4_effects: [effect, ..rows.spell4_effects])
}

pub fn a_cycle_of_proxies_fails_the_load_naming_the_spells_on_the_way_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Error(error) =
    spell_tables.derivation_result(
      reaching: [#("SpellLevel", 647)],
      rows: with_effect(effect: spell_tables.effect_row(
        id: 99_001,
        spell: 30_900,
        type_: 26,
        target_flags: 1,
        delay: 0,
        phases: -1,
        data: 32_893,
        order: 0,
      )),
    )
    as "Telekinetic Strike proxies 30900, which proxies Telekinetic Strike: the tables' load fails, so the server does not start"
  assert string.contains(table_store.describe(error), "32893 -> 30900 -> 32893")
    as "the load names the chain from the pressed ability to the spell that repeats"
}

pub fn a_proxy_aimed_by_flags_that_are_not_read_fails_the_load_naming_the_effect_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Error(error) =
    spell_tables.derivation_result(
      reaching: [#("SpellLevel", 647)],
      rows: with_effect(effect: spell_tables.effect_row(
        id: 99_003,
        spell: 32_893,
        type_: 26,
        target_flags: 9,
        delay: 0,
        phases: -1,
        data: 30_900,
        order: 1,
      )),
    )
    as "Spell4Effects.targetFlags 9 holds bit 8, which no plan or area reads, so the load fails rather than guess where the child starts"
  let reason = table_store.describe(error)
  assert string.contains(reason, "32893")
    && string.contains(reason, "99003")
    && string.contains(reason, "flags 9")
    as "the load names the spell, the effect and the flags"
}

pub fn a_multiphase_spell_with_no_kept_phase_row_fails_the_load_naming_the_table_and_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = spell_tables.fixture_rows()
  let assert Error(error) =
    spell_tables.derivation_result(
      reaching: [#("SpellLevel", 808)],
      rows: spell_tables.Rows(
        ..rows,
        spell_phases: planted_table.without(rows: rows.spell_phases, ids: [
          3717,
          3718,
          3719,
          3720,
        ]),
      ),
    )
    as "38780 is Multiphase and keeps no phase, which the client's rule (0x14055e180) would give it none of: the load fails rather than give it one go"
  let reason = table_store.describe(error)
  assert string.contains(reason, "SpellPhase")
    && string.contains(reason, "38780")
    as "the load names the table and the owner"
}

pub fn the_load_fails_with_the_builds_reason_naming_the_table_and_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = spell_tables.fixture_rows()
  let assert Error(error) =
    spell_tables.derivation_result(
      reaching: [#("SpellLevel", 647)],
      rows: spell_spell4_without(rows:, ids: [30_900]),
    )
    as "a tree that names a missing row fails the tables' load, so the server does not start"
  let reason = table_store.describe(error)
  assert string.contains(reason, "Spell4") && string.contains(reason, "30900")
    as "the message names the table and the id"
  assert string.contains(
    spell_plan.describe(error: spell_plan.NoRow(table: "Spell4", id: 30_900)),
    "30900",
  )
    as "the plan's own sentence names the id"
  assert result.is_ok(spell_plan.build(tables: fixture_tables.shared()))
    as "the client's rows build"
}

fn spell_spell4_without(
  rows rows: spell_tables.Rows,
  ids ids: List(Int),
) -> spell_tables.Rows {
  spell_tables.Rows(
    ..rows,
    spell4: planted_table.without(rows: rows.spell4, ids:),
  )
}

pub fn every_class_ability_of_the_clients_tables_builds_a_tree_and_the_nine_normal_ones_are_normal_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans(tables:)
  let pressed = [
    #(1, 38_017),
    #(1, 37_968),
    #(1, 18_309),
    #(2, 25_635),
    #(2, 25_473),
    #(2, 26_468),
    #(3, 19_102),
    #(3, 19_019),
    #(3, 19_022),
    #(4, 38_201),
    #(4, 16_322),
    #(4, 26_543),
    #(5, 23_148),
    #(5, 23_161),
    #(5, 23_173),
    #(7, 27_638),
    #(7, 20_684),
    #(7, 20_325),
  ]
  list.each(pressed, fn(pair) {
    let assert Ok(set) =
      loadout.of(tables:, class_id: ClassId(pair.0), faction_id: 166)
      as "the class has a Novice set"
    assert list.contains(set.abilities, Spell4BaseId(pair.1))
      as {
        "class "
        <> int.to_string(pair.0)
        <> " holds the ability "
        <> int.to_string(pair.1)
      }
    let assert Ok(spell) =
      spell_plan.in_plans(plans:, base: Spell4BaseId(pair.1))
      as { "the plan holds the ability " <> int.to_string(pair.1) }
    assert spell.spell4_base_id == Spell4BaseId(pair.1)
  })
  list.each(
    [38_017, 25_635, 19_102, 19_019, 19_022, 16_322, 26_543, 23_173, 20_325],
    fn(base) {
      let assert Ok(spell) =
        spell_plan.in_plans(plans:, base: Spell4BaseId(base))
        as "the plan holds the ability"
      assert spell.method == Normal
        as {
          "Spell4.* of the nine Normal starting abilities (Spell4Base "
          <> int.to_string(base)
          <> " castMethod 0)"
        }
    },
  )
  let assert Ok(strike) =
    spell_plan.in_plans(plans:, base: Spell4BaseId(19_102))
    as "Telekinetic Strike is planned"
  assert strike.cast_time_ms == 1250 as "Spell4.32893"
  assert strike.global_cooldown.starts_for_ms == Some(1000)
    as "Spell4.32893 kind 0, SpellCoolDown 213 (table_rows)"
  let assert Ok(kick) = spell_plan.in_plans(plans:, base: Spell4BaseId(38_017))
  assert kick.cooldown_ms == 20_000 as "Spell4.58591: spellCoolDown 20000"
  assert kick.global_cooldown.starts_for_ms == None
    as "Spell4.58591: global cooldown kind 3"
  let assert Ok(gate) = spell_plan.in_plans(plans:, base: Spell4BaseId(20_325))
  assert list.length(spell_plan.payloads(
      spell: gate,
      as_kind: spell_plan.as_proxy,
    ))
    == 2
    as "Spell4.34355: Proxies to 25190 and 30436"
}

/// The ids of the stages of a spell, in order, with each thresholdDuration.
fn stages_of(spell spell: Spell) -> List(#(Int, Int)) {
  list.map(spell.stages, fn(stage) {
    #(stage.spell.spell4_id.value, stage.duration_ms)
  })
}

pub fn the_stages_of_a_tap_or_charge_ability_are_the_rows_of_spell4_thresholds_in_order_index_order_test() -> Nil {
  use <- owned_test.run(60_000)
  assert stages_of(spell: planted(base: 23_148)) == [#(38_766, 0)]
    as "Spell4Thresholds 238: Shred casts 38766"
  assert stages_of(spell: planted(base: 18_309)) == [#(32_079, 0), #(32_080, 0)]
    as "Spell4Thresholds 9 and 10: Relentless Strikes, orderIndex 0 and 1"
  assert stages_of(spell: planted(base: 37_968))
    == [#(66_987, 0), #(71_125, 0), #(71_126, 0)]
    as "Spell4Thresholds 1073 to 1075: Rampage"
  assert stages_of(spell: planted(base: 20_684))
    == [#(34_720, 0), #(34_722, 1000), #(36_691, 1400)]
    as "Spell4Thresholds 125, 123 and 124 by orderIndex 0, 1 and 2, not by id: each row's thresholdDuration is the time to the level"
  assert planted(base: 19_102).stages == []
    as "a Normal ability has no Spell4Thresholds row"
}

pub fn a_stage_spell_is_a_full_tree_with_its_own_proxy_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert [stage] = planted(base: 23_148).stages
  let assert [proxy] =
    spell_plan.payloads(spell: stage.spell, as_kind: spell_plan.as_proxy)
    as "Spell4Effects 83782: the stage 38766 proxies 39467"
  assert proxy.spell.spell4_id == Spell4Id(39_467)
  assert stage.spell.method == RapidTap
    as "Spell4Base 23149: castMethod 6, with thresholdTime 0"
  assert stage.spell.threshold_ms == 0 && stage.spell.stages == []
    as "Spell4.38766: a stage opens no threshold of its own"
}

pub fn a_stage_spell4_row_the_tables_lack_fails_the_build_naming_the_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let result =
    spell_tables.with_loaded(
      reaching: [#("SpellLevel", 780)],
      rows: spell_spell4_without(rows: spell_tables.fixture_rows(), ids: [
        38_766,
      ]),
      body: fn(tables) { spell_plan.build(tables:) },
    )
  assert result == Error(spell_plan.NoRow(table: "Spell4", id: 38_766))
    as "Spell4Thresholds 238 casts 38766, which has no Spell4 row"
}

pub fn the_stage_resolver_gives_the_row_at_the_index_the_ability_at_minus_1_and_nothing_past_the_end_test() -> Nil {
  use <- owned_test.run(60_000)
  let charged_shot = planted(base: 20_684)
  let spell4_id_at = fn(index) {
    spell_plan.stage_at(spell: charged_shot, index:)
    |> result.map(fn(spell) { spell.spell4_id.value })
  }
  assert spell4_id_at(0) == Ok(34_720)
    as "0x1403bfd60: an open threshold casts the row at its index"
  assert spell4_id_at(1) == Ok(34_722)
  assert spell4_id_at(2) == Ok(36_691)
  assert spell4_id_at(-1) == Ok(34_718)
    as "0x1403bfd60: the index -1 casts the spell itself"
  assert spell4_id_at(3) == Error(Nil)
    as "0x1403bfd60: past the last row the press is refused 4"
}

pub fn a_cost_in_a_stage_row_gives_the_result_of_its_vital_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = spell_tables.fixture_rows()
  let costly =
    list.map(rows.spell4_thresholds, fn(row) {
      case row {
        [planted_table.Integer(124), ..] ->
          spell_tables.threshold_row(
            id: 124,
            parent: 34_718,
            to_cast: 36_691,
            order: 2,
            duration: 1400,
            cost: #(15, 5),
          )
        _ -> row
      }
    })
  let result =
    spell_tables.with_loaded(
      reaching: [#("SpellLevel", 1036)],
      rows: spell_tables.Rows(..rows, spell4_thresholds: costly),
      body: fn(tables) { spell_plan.build(tables:) },
    )
  let assert Ok(plans) = result as "the planted rows build"
  let assert Ok(charged_shot) =
    spell_plan.in_plans(plans:, base: Spell4BaseId(20_684))
  let assert Ok(last) = spell_plan.stage_at(spell: charged_shot, index: 2)
  assert last.costs == [spell_plan.RowClassCost(vital: 15, amount: 5)]
    as "0x1403c0620: a cost of 5 in vital 15 (Focus) on a row is checked against the unit's Focus, as a row cost; row 124's own value is 0, which passes"
  assert list.all(planted(base: 20_684).stages, fn(stage) {
    stage.spell.costs == []
  })
    as "Spell4Thresholds 124 holds Focus with the value 0"
}

pub fn the_phases_channel_and_threshold_of_each_method_are_read_from_the_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let pulse_blast = planted(base: 26_468)
  assert pulse_blast.method == Multiphase
  assert spell_plan.go_times_ms(spell: pulse_blast) == [0, 1250]
    as "SpellPhase 5390 and 5391: delays 0 and 1250 (the running sum)"
  assert pulse_blast.cooldown_start == AtLastGo
    as "SpellPhase 5391: phaseFlags 0x200, so the cooldown starts at the last phase (0x14053e5a0)"
  let quick_draw = planted(base: 27_638)
  assert spell_plan.go_times_ms(spell: quick_draw) == [0, 366, 566, 766, 1000]
    as "SpellPhase 5882 to 5886: delays 0, 366, 200, 200 and 234"
  assert quick_draw.cooldown_start == AtLastGo
    as "SpellPhase 5883: phaseFlags 0x200"
  assert quick_draw.channel == None
    as "Spell4.43468: the channel columns hold values, but only a Channeled spell keeps them (Spell4.channelPulseTime)"
  assert list.all(
    spell_plan.payloads(spell: quick_draw, as_kind: spell_plan.as_proxy),
    fn(proxy) {
      case proxy.condition {
        spell_plan.GatedOnCaster(..) -> True
        Always
        | spell_plan.GatedOnTarget(..)
        | spell_plan.GatedOnCasterAndTarget(..) -> False
      }
    },
  )
    as "Spell4Effects 196513 to 196522: every Proxy of Quick Draw sits behind its caster apply prerequisite 17301 or 17302"
  assert planted(base: 23_161).cooldown_start == AtFirstGo
    as "SpellPhase 3715 and 3716: flags 0 and 0x180, no 0x200"
  let discharge = planted(base: 38_201)
  assert discharge.method == Channeled
  assert discharge.channel
    == Some(Channel(
      initial_delay_ms: 410,
      max_time_ms: 1250,
      pulse_time_ms: 410,
    ))
    as "Spell4.58832: channelInitialDelay 410, channelMaxTime 1250, channelPulseTime 410"
  assert discharge.cooldown_start == AtLastGo
    as "0x14053e5a0: a channel's cooldown starts at the go that reaches the count"
  assert planted(base: 23_148).threshold_ms == 4000
    as "Spell4.38765: thresholdTime 4000"
  assert planted(base: 23_148).cooldown_start == NotAtAGo
    as "0x14053e5a0: a RapidTap go starts no cooldown"
  assert planted(base: 20_684).method == ChargeRelease
  assert planted(base: 20_684).threshold_ms == 8200
    as "Spell4.34718: thresholdTime 8200"
  assert spell_plan.go_times_ms(spell: planted(base: 20_684)) == []
    as "cast.charge_release_base: the base cast of Charged Shot has no go before its 0x7fe"
}

pub fn a_channels_gos_fall_at_the_initial_delay_plus_each_pulse_and_its_finish_at_the_max_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let discharge = planted(base: 38_201)
  assert spell_plan.go_times_ms(spell: discharge) == [410, 820, 1230]
    as "Spell4.58832: (1250 - 410 + 410) / 410 = 3 gos (0x14053d1f0), at the initial delay plus each pulse (the times are a server choice)"
  assert spell_plan.finish_after_ms(spell: discharge) == Some(1250)
    as "the channel ends at channelMaxTime, after its last pulse at 1230"
  let electrocute = planted(base: 25_473)
  assert spell_plan.go_times_ms(spell: electrocute)
    == [500, 1000, 1500, 2000, 2500, 3000]
    as "Spell4.41276: (3000 - 500 + 500) / 500 = 6 gos"
  assert spell_plan.finish_after_ms(spell: electrocute) == None
    as "its last pulse is at channelMaxTime, so the finish comes with it"
}

pub fn a_channels_gos_number_the_formula_of_the_client_and_stay_within_its_max_time_test() -> Nil {
  use <- owned_test.run(60_000)
  use #(initial, extra, pulse) <- qcheck.given(qcheck.tuple3(
    qcheck.bounded_int(from: 0, to: 3000),
    qcheck.bounded_int(from: 0, to: 10_000),
    qcheck.bounded_int(from: 1, to: 2000),
  ))
  let max = initial + extra
  let times =
    spell_plan.channel_go_times_ms(Channel(
      initial_delay_ms: initial,
      max_time_ms: max,
      pulse_time_ms: pulse,
    ))
  assert list.length(times) == { max - initial + pulse } / pulse
    as "0x14053d1f0: (channelMaxTime - channelInitialDelay + channelPulseTime) / channelPulseTime, in whole numbers"
  assert list.first(times) == Ok(initial)
    as "the first pulse is at the initial delay"
  let assert Ok(last) = list.last(times)
  assert last <= max && last + pulse > max
    as "the last pulse is within the max time and the next would pass it"
  assert list.window_by_2(times)
    |> list.all(fn(pair) { pair.1 - pair.0 == pulse })
    as "the pulses are one pulse time apart"
}

pub fn a_channeled_spell_with_no_pulse_time_fails_the_load_naming_the_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = spell_tables.fixture_rows()
  let no_pulse =
    list.map(rows.spell4, fn(row) {
      case row {
        [planted_table.Integer(58_832), ..] ->
          spell_tables.method_spell_row(
            id: 58_832,
            base: 38_201,
            cast_time: 0,
            cooldown: 0,
            kind: 0,
            global: 159,
            cost: #(0, 0),
            more: [
              #("channelInitialDelay", 410),
              #("channelMaxTime", 1250),
              #("channelPulseTime", 0),
            ],
          )
        _ -> row
      }
    })
  let assert Error(error) =
    spell_tables.derivation_result(
      reaching: [#("SpellLevel", 631)],
      rows: spell_tables.Rows(..rows, spell4: no_pulse),
    )
    as "a pulse time of 0 gives no count of gos (0x14053d1f0), so the load fails"
  assert string.contains(table_store.describe(error), "58832")
}

pub fn rampage_requires_at_least_250_of_slot_1_its_stages_require_nothing_and_its_waiver_is_kept_test() -> Nil {
  use <- owned_test.run(60_000)
  let rampage = planted(base: 37_968)
  assert rampage.requirements
    == [
      spell_plan.Requirement(
        slot: 1,
        measure: spell_plan.Amount,
        comparison: spell_plan.AtLeast,
        value: 250,
        result: 51,
      ),
    ]
    as "Spell4.casterInnateRequirement0: Rampage 58524 has type 6 (slot 1), value 250, eval 2 (at least), failing with 51 (0x1403b1780, 0x1407a1750)"
  assert rampage.caster_cast
    == spell_plan.RequirementWaiver(
      prerequisite: prerequisite_support.single(id: 19_750, condition: #(
        15,
        1,
        0,
        42_908,
      )),
    )
    as "propertyFlags 0x4100006 has bit 2 and the requirement block is set, so prerequisiteIdCasterCast 19750 (Prerequisite 19750: type 15 comparison 1 of 42908) waives a failed requirement and is no gate (0x1403b1780)"
  assert list.map(rampage.stages, fn(stage) { stage.spell.requirements })
    == [[], [], []]
    as "a requirement of type 0 is none: the stages 66987, 71125 and 71126 carry none (Spell4.casterInnateRequirement0)"
  assert planted(base: 19_102).caster_cast == spell_plan.NoCasterCast
    as "Telekinetic Strike's propertyFlags 0x4000002 lack bit 2 and it names no prerequisiteIdCasterCast"
}

/// The client's rows with Rampage 58524's requirement of this type and eval; the
/// client's row holds type 6, value 250 and eval 2.
fn rampage_rows(requirement_type: Int, eval: Int) -> spell_tables.Rows {
  rampage_rows_costing(requirement_type:, eval:, cost: #(0, 0))
}

/// The client's rows with Rampage's requirement as `rampage_rows` has it and its
/// innate cost of this type and amount; the client's row holds no innate cost.
fn rampage_rows_costing(
  requirement_type requirement_type: Int,
  eval eval: Int,
  cost cost: #(Int, Int),
) -> spell_tables.Rows {
  spell_tables.rows_with_spell_columns(spell4_id: 58_524, columns: [
    #("casterInnateRequirement0", planted_table.Integer(requirement_type)),
    #("casterInnateRequirementEval0", planted_table.Integer(eval)),
    #("innateCostType0", planted_table.Integer(cost.0)),
    #("innateCost0", planted_table.Integer(cost.1)),
  ])
}

pub fn each_eval_code_reads_as_compare_by_eval_does_and_above_4_on_the_percentage_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x1407a1750: 0 and 5 equal, 1 and 6 greater, 2 and 7 at least, 3 and 8 less, 4
  // and 9 at most, any other false; 0x1403b1780: above 4 on the percentage.
  let expected = [
    #(0, spell_plan.Amount, spell_plan.Equal),
    #(1, spell_plan.Amount, spell_plan.Greater),
    #(2, spell_plan.Amount, spell_plan.AtLeast),
    #(3, spell_plan.Amount, spell_plan.Less),
    #(4, spell_plan.Amount, spell_plan.AtMost),
    #(5, spell_plan.PercentOfMax, spell_plan.Equal),
    #(6, spell_plan.PercentOfMax, spell_plan.Greater),
    #(7, spell_plan.PercentOfMax, spell_plan.AtLeast),
    #(8, spell_plan.PercentOfMax, spell_plan.Less),
    #(9, spell_plan.PercentOfMax, spell_plan.AtMost),
    #(10, spell_plan.PercentOfMax, spell_plan.NeverPasses(eval: 10)),
  ]
  list.each(expected, fn(case_) {
    let #(eval, measure, comparison) = case_
    let assert Ok(plans) =
      spell_tables.with_loaded(
        reaching: [#("SpellLevel", 920)],
        rows: rampage_rows(6, eval),
        body: fn(tables) { spell_plan.build(tables:) },
      )
      as "the planted rows build"
    let assert Ok(rampage) =
      spell_plan.in_plans(plans:, base: Spell4BaseId(37_968))
    let assert [requirement] = rampage.requirements
    assert requirement.measure == measure
      && requirement.comparison == comparison
      as { "eval " <> int.to_string(eval) }
  })
}

pub fn a_requirement_of_a_vital_the_server_does_not_read_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  assert spell_tables.with_loaded(
      reaching: [#("SpellLevel", 920)],
      rows: rampage_rows(1, 2),
      body: fn(tables) { spell_plan.build(tables:) },
    )
    == Error(spell_plan.UnreadRequirement(
      spell4_id: 58_524,
      requirement_type: 1,
    ))
    as "type 1 is health (0x1403b1780), which no requirement check of the server reads"
}

pub fn a_requirement_of_a_slot_the_step_does_not_hold_fails_the_load_each_named_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x1403b1780 reads types 16 and 27 to 29 as slots 7 to 10; the server holds
  // the resource of slots 0 to 6 only, so a requirement of another slot is not read.
  list.each([16, 27, 28, 29], fn(requirement_type) {
    assert spell_tables.with_loaded(
        reaching: [#("SpellLevel", 920)],
        rows: rampage_rows(requirement_type, 2),
        body: fn(tables) { spell_plan.build(tables:) },
      )
      == Error(spell_plan.UnreadRequirement(
        spell4_id: 58_524,
        requirement_type:,
      ))
      as { "requirement type " <> int.to_string(requirement_type) }
  })
}

pub fn a_cost_of_a_slot_the_step_does_not_hold_fails_the_load_each_named_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x1403b3320 reads types 27 to 29 as slots 8 to 10 (results 327 to 329), which
  // the server's class resources do not use: the load refuses them.
  list.each([27, 28, 29], fn(cost_type) {
    assert spell_tables.with_loaded(
        reaching: [#("SpellLevel", 920)],
        rows: rampage_rows_costing(requirement_type: 0, eval: 0, cost: #(
          cost_type,
          5,
        )),
        body: fn(tables) { spell_plan.build(tables:) },
      )
      == Error(spell_plan.UnreadCost(spell4_id: 58_524, cost_type:))
      as { "cost type " <> int.to_string(cost_type) }
  })
}

pub fn class_vital_cost_types_read_as_class_costs_on_every_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // 0x1403b3320 has a case of its own for the other types; 4, 12, 13, 14, 18 and 19
  // go to the class mechanic's check (0x1405e7980), which looks the vital up in the
  // caster's class when the press is checked.
  let class_types = [4, 12, 13, 14, 18, 19]
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let uses =
    list.flat_map(spell4.all(tables), fn(row) {
      [
        #(
          row.id,
          row.innate_cost_type0,
          row.innate_cost0,
          row.innate_cost_emm_id0,
        ),
        #(
          row.id,
          row.innate_cost_type1,
          row.innate_cost1,
          row.innate_cost_emm_id1,
        ),
      ]
    })
    |> list.filter(fn(cost) {
      list.contains(class_types, cost.1) && cost.2 != 0
    })
  let planned =
    list.map(uses, fn(cost) {
      #(
        cost,
        spell_plan.spell_alone(tables:, sources:, spell4_id: cost.0, chain: []),
      )
    })
  assert list.filter(planned, fn(plan) {
      case plan.1 {
        Error(spell_plan.UnreadCost(cost_type:, ..)) ->
          list.contains(class_types, cost_type)
        _ -> False
      }
    })
    == []
    as "no Spell4 row with a cost of these types gives UnreadCost"
  let read =
    list.filter_map(planned, fn(plan) {
      result.map(plan.1, fn(spell) { #(plan.0, spell) })
    })
  assert list.all(read, fn(plan) {
    let #(#(_, cost_type, amount, emm_id), spell) = plan
    emm_id != 0
    || list.contains(
      spell.costs,
      spell_plan.ClassVitalCost(vital: cost_type, amount:),
    )
  })
    as "a row that plans holds the cost as a class vital cost naming its vital and amount"
  list.each(class_types, fn(cost_type) {
    assert list.any(planned, fn(plan) {
      plan.0.1 == cost_type && result.is_ok(plan.1)
    })
      as {
        "the client's rows hold a spell with a cost of type "
        <> int.to_string(cost_type)
        <> " that plans"
      }
  })
  let assert Ok(surged) =
    spell_plan.spell_alone(tables:, sources:, spell4_id: 76_002, chain: [])
    as "Spell4 76002 plans: its cost of type 19 is read"
  assert surged.costs == [spell_plan.ClassVitalCost(vital: 19, amount: 25)]
    as "Spell4.76002: innateCostType0 19, innateCost0 25"
}

pub fn a_type_23_cost_stays_unread_test() -> Nil {
  use <- owned_test.run(60_000)
  assert spell_tables.with_loaded(
      reaching: [#("SpellLevel", 920)],
      rows: rampage_rows_costing(requirement_type: 0, eval: 0, cost: #(23, 5)),
      body: fn(tables) { spell_plan.build(tables:) },
    )
    == Error(spell_plan.UnreadCost(spell4_id: 58_524, cost_type: 23))
    as "0x1403b3320 has a case of its own for type 23, which the server does not read yet: it does not go to the class mechanic's check"
}

pub fn a_focus_cost_on_a_threshold_row_plans_as_a_row_cost_of_vital_15_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(surge) =
    spell_tables.ability_planned_alone(
      tables: fixture_tables.shared(),
      spell4_id: 43_398,
    )
    as "Spell Surge Sustain plans as an ability"
  let costs_of = fn(index) {
    let assert Ok(stage) = spell_plan.stage_at(spell: surge, index:)
      as "Spell Surge Sustain holds the stage"
    stage.costs
  }
  assert costs_of(1) == [spell_plan.RowClassCost(vital: 15, amount: 34)]
    as "Spell4Thresholds 418 (stage 43401, 900 ms) costs 34 of vital 15 (Focus); CheckThresholdRowCosts 0x1403c0620 reads it as it reads any row's vital"
  assert costs_of(0) == []
    as "Spell4Thresholds 417 (stage 43400) costs 25 of vital 19, which the press paid: the stage's own costs hold none"
  assert surge.costs
    == [
      spell_plan.RowClassCost(vital: 19, amount: 25),
      spell_plan.FocusCost(amount: 55),
    ]
    as "the first stage's row cost moves to the press, before the spell's own innate Focus 55 (Spell4 43398)"
}

pub fn a_first_stages_focus_row_is_lifted_to_the_press_like_a_class_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let shot =
    charged_shot_with_row(
      id: 125,
      to_cast: 34_720,
      order: 0,
      duration: 0,
      cost: #(15, 7),
    )
  assert list.first(shot.costs)
    == Ok(spell_plan.RowClassCost(vital: 15, amount: 7))
    as "a ChargeRelease pays its first stage's row cost at the press (the project's decision, as for a class row), ahead of the ability's own"
  let assert [stage, ..] = shot.stages as "Charged Shot's charge has stages"
  assert stage.spell.costs == []
    as "and the stage it casts at release pays no more"
  let class_row =
    charged_shot_with_row(
      id: 125,
      to_cast: 34_720,
      order: 0,
      duration: 0,
      cost: #(19, 7),
    )
  assert list.first(class_row.costs)
    == Ok(spell_plan.RowClassCost(vital: 19, amount: 7))
    as "a class vital's row cost is lifted the same way"
}

/// The costs of Charged Shot's third stage (Spell4Thresholds 124) with its first cost
/// column set to this type and amount; the client's row holds a cost of 0.
fn last_stage_costs(cost cost: #(Int, Int)) -> List(spell_plan.Cost) {
  stage_costs(to_cast: 36_691, cost:)
}

/// The fixture Charged Shot with its threshold row `id` planted as this stage of it
/// (the client's rows hold a cost of 0): the plan the tables build.
fn charged_shot_with_row(
  id id: Int,
  to_cast to_cast: Int,
  order order: Int,
  duration duration: Int,
  cost cost: #(Int, Int),
) -> Spell {
  let rows = spell_tables.fixture_rows()
  let costly =
    list.map(rows.spell4_thresholds, fn(row) {
      case row {
        [planted_table.Integer(row_id), ..] if row_id == id ->
          spell_tables.threshold_row(
            id:,
            parent: 34_718,
            to_cast:,
            order:,
            duration:,
            cost:,
          )
        _ -> row
      }
    })
  let assert Ok(plans) =
    spell_tables.with_loaded(
      reaching: [#("SpellLevel", 1036)],
      rows: spell_tables.Rows(..rows, spell4_thresholds: costly),
      body: fn(tables) { spell_plan.build(tables:) },
    )
    as "the planted rows build"
  let assert Ok(charged_shot) =
    spell_plan.in_plans(plans:, base: Spell4BaseId(20_684))
  charged_shot
}

/// The same stage casting this spell: its costs are the spell's own innate costs and
/// the row's.
fn stage_costs(
  to_cast to_cast: Int,
  cost cost: #(Int, Int),
) -> List(spell_plan.Cost) {
  let charged_shot =
    charged_shot_with_row(id: 124, to_cast:, order: 2, duration: 1400, cost:)
  let assert Ok(last) = spell_plan.stage_at(spell: charged_shot, index: 2)
  last.costs
}

pub fn threshold_row_class_costs_read_as_row_class_costs_test() -> Nil {
  use <- owned_test.run(60_000)
  assert last_stage_costs(cost: #(19, 25))
    == [spell_plan.RowClassCost(vital: 19, amount: 25)]
    as "0x1403c0620: a row cost of type 19 is checked against the class's vital, as a row cost"
  assert last_stage_costs(cost: #(18, 2))
    == [spell_plan.RowClassCost(vital: 18, amount: 2)]
  assert list.map([4, 12, 13, 14], fn(cost_type) {
      last_stage_costs(cost: #(cost_type, 3))
    })
    == list.map([4, 12, 13, 14], fn(cost_type) {
      [spell_plan.RowClassCost(vital: cost_type, amount: 3)]
    })
    as "0x1403c0620 reads every class vital of a row through the class's slots, as it reads 18 and 19"
  assert last_stage_costs(cost: #(5, 3))
    == [spell_plan.SlotCost(slot: 0, amount: 3, result: 50)]
    as "types 5 to 11 on a row stay the slot costs of 0x1403b3320"
  assert list.map([1, 3], fn(cost_type) {
      last_stage_costs(cost: #(cost_type, 3))
    })
    == [
      [spell_plan.UnheldCost(result: 44)],
      [spell_plan.UnheldCost(result: 176)],
    ]
    as "1 and 3 stay the vitals no rule of the server holds"
  assert last_stage_costs(cost: #(15, 3))
    == [spell_plan.RowClassCost(vital: 15, amount: 3)]
    as "0x1403c0620 reads vital 15 (Focus) on a row as it reads the class vitals: one row cost"
  assert last_stage_costs(cost: #(16, 3))
    == [spell_plan.SlotCost(slot: 7, amount: 3, result: 177)]
    as "0x140466520 case 0x10: a row's type 16 reads slot 7, the dash energy, and 0x1403d3650 refuses with 177"
}

pub fn a_stage_checks_its_row_cost_before_the_spells_innate_costs_test() -> Nil {
  use <- owned_test.run(60_000)
  // CastAbilityBagSpell 0x14039a040 resolves the threshold step first
  // (ResolveThresholdSpell 0x1403bfd60 calls CheckThresholdRowCosts 0x1403c0620 at
  // 0x1403c012e, and a refusal returns); the cast check, whose innate costs
  // (CheckInnateCosts 0x1403b1de0) come later, is CheckCast 0x1403ae8c0, called
  // after the threshold step.
  // Gamma Rays 29874 (Spell4.innateCostType0 18, innateCost0 2) as a stage.
  assert stage_costs(to_cast: 29_874, cost: #(19, 25))
    == [
      spell_plan.RowClassCost(vital: 19, amount: 25),
      spell_plan.ClassVitalCost(vital: 18, amount: 2),
    ]
    as "the row's cost is checked first, so its refusal is the one given"
}

pub fn a_cost_of_type_16_is_a_slot_7_cost_refused_177_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(plans) =
    spell_tables.with_loaded(
      reaching: [#("SpellLevel", 920)],
      rows: rampage_rows_costing(requirement_type: 0, eval: 0, cost: #(16, 5)),
      body: fn(tables) { spell_plan.build(tables:) },
    )
    as "a cost of type 16 builds"
  let assert Ok(rampage) =
    spell_plan.in_plans(plans:, base: Spell4BaseId(37_968))
  assert rampage.costs == [spell_plan.SlotCost(slot: 7, amount: 5, result: 177)]
    as "0x1403b3320: type 16 reads resource slot 7 (stat 9, the dash energy) and refuses with 177 (Spell4CastResult.vital_cost)"
}

pub fn the_costs_of_impale_and_electrocute_give_the_results_of_their_vital_slots_test() -> Nil {
  use <- owned_test.run(60_000)
  assert planted(base: 23_161).costs
    == [spell_plan.SlotCost(slot: 3, amount: 35, result: 53)]
    as "Spell4.38779: an innate cost of type 8 (Resource3) of 35 gives 53"
  assert planted(base: 25_473).costs
    == [spell_plan.SlotCost(slot: 1, amount: 8, result: 51)]
    as "Spell4.41276: type 6 (Resource1) of 8 gives 51"
}

pub fn the_cast_bar_of_each_method_follows_what_the_client_shows_test() -> Nil {
  use <- owned_test.run(60_000)
  let shows = fn(base, pressed) {
    spell_plan.shows_cast_bar(spell: planted(base:), pressed:)
  }
  assert shows(26_468, True)
    && shows(27_638, True)
    && shows(38_201, True)
    && shows(25_473, True)
    && shows(20_684, True)
    as "cast.current_cast: Multiphase with a cast time or castBarType, Channeled with a castBarType, ChargeRelease with a thresholdTime"
  assert !shows(23_161, True)
    && !shows(23_148, True)
    && !shows(18_309, True)
    && !shows(37_968, True)
    as "cast.current_cast: Impale (Multiphase, no cast time, castBarType 0) and the three RapidTap abilities (no cast time) show none"
  let assert [stage] = planted(base: 23_148).stages
  assert !spell_plan.shows_cast_bar(spell: stage.spell, pressed: False)
    as "a RapidTap stage has no cast time"
  let channeled_without_bar =
    spell_plan.Spell(
      ..planted(base: 38_201),
      cast_bar: spell_plan.ShowsWhenPressed,
    )
  assert spell_plan.shows_cast_bar(spell: channeled_without_bar, pressed: True)
    && !spell_plan.shows_cast_bar(spell: channeled_without_bar, pressed: False)
    as "cast.current_cast: a Channeled spell with no castBarType shows the bar when it is the pressed spell itself"
}

pub fn every_ability_of_the_clients_tables_builds_and_each_spell_shows_the_cast_bar_its_method_gives_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans(tables:)
  let ability = fn(base) {
    let assert Ok(spell) = spell_plan.in_plans(plans:, base: Spell4BaseId(base))
      as { "the plan holds the ability " <> int.to_string(base) }
    spell
  }
  list.each(
    [
      #(26_468, 42_276),
      #(27_638, 43_468),
      #(38_201, 58_832),
      #(25_473, 41_276),
      #(20_684, 34_718),
    ],
    fn(pair) {
      assert spell_plan.shows_cast_bar(spell: ability(pair.0), pressed: True)
        as {
          "cast.current_cast: the ability "
          <> int.to_string(pair.1)
          <> " shows its cast bar"
        }
      assert ability(pair.0).spell4_id == Spell4Id(pair.1)
    },
  )
  list.each(
    [#(23_161, 38_779), #(23_148, 38_765), #(18_309, 32_078), #(37_968, 58_524)],
    fn(pair) {
      assert !spell_plan.shows_cast_bar(spell: ability(pair.0), pressed: True)
        as {
          "cast.current_cast: the ability "
          <> int.to_string(pair.1)
          <> " shows no cast bar"
        }
      assert ability(pair.0).spell4_id == Spell4Id(pair.1)
    },
  )
  let stages_of_all =
    list.flat_map([23_148, 18_309, 37_968, 20_684], fn(base) {
      list.map(ability(base).stages, fn(stage) { stage.spell })
    })
  assert list.map(stages_of_all, fn(spell) { spell.spell4_id.value })
    == [38_766, 32_079, 32_080, 66_987, 71_125, 71_126, 34_720, 34_722, 36_691]
    as "Spell4Thresholds.spell4IdToCast: Shred, Relentless Strikes, Rampage and Charged Shot, each in orderIndex order"
  assert list.all(stages_of_all, fn(spell) {
    !spell_plan.shows_cast_bar(spell:, pressed: False)
  })
    as "cast.current_cast: the stages have a thresholdTime and a cast time of 0"
  assert list.map(ability(20_684).stages, fn(stage) { stage.duration_ms })
    == [0, 1000, 1400]
    as "Spell4Thresholds 125, 123 and 124: thresholdDuration 0, 1000 and 1400"
  let assert [pulse_blast_child] =
    list.map(
      spell_plan.payloads(spell: ability(26_468), as_kind: spell_plan.as_proxy),
      fn(proxy) { proxy.spell },
    )
    as "Spell4Effects 95881: Pulse Blast proxies 37302"
  assert pulse_blast_child.spell4_id == Spell4Id(37_302)
    && spell_plan.shows_cast_bar(spell: pulse_blast_child, pressed: False)
    as "Spell4Base 22522: Multiphase with castBarType 1"
  let assert [shred_child] =
    list.map(
      spell_plan.payloads(spell: ability(23_148), as_kind: spell_plan.as_proxy),
      fn(proxy) { proxy.spell },
    )
    as "Spell4Effects 83776: Shred proxies 38767"
  assert shred_child.spell4_id == Spell4Id(38_767)
    && !spell_plan.shows_cast_bar(spell: shred_child, pressed: False)
    as "Spell4Base 23150: Multiphase, castBarType 0, cast time 0"
  let assert [shred_stage] = ability(23_148).stages
  let assert [stage_child] =
    spell_plan.payloads(spell: shred_stage.spell, as_kind: spell_plan.as_proxy)
  assert stage_child.spell.spell4_id == Spell4Id(39_467)
    && !spell_plan.shows_cast_bar(spell: stage_child.spell, pressed: False)
    as "Spell4Base 23799: Multiphase, castBarType 0, cast time 0"
}

pub fn a_tap_or_charge_ability_with_no_threshold_time_fails_the_load_naming_the_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = spell_tables.fixture_rows()
  let without_time =
    list.map(rows.spell4, fn(row) {
      case row {
        [planted_table.Integer(38_765), ..] ->
          spell_tables.method_spell_row(
            id: 38_765,
            base: 23_148,
            cast_time: 0,
            cooldown: 0,
            kind: 0,
            global: 115,
            cost: #(0, 0),
            more: [],
          )
        _ -> row
      }
    })
  let assert Error(error) =
    spell_tables.derivation_result(
      reaching: [#("SpellLevel", 780)],
      rows: spell_tables.Rows(..rows, spell4: without_time),
    )
    as "0x1403bfd60: a press of a RapidTap or ChargeRelease spell with a thresholdTime of 0 is refused 285 by the client, so the load fails"
  assert string.contains(table_store.describe(error), "38765")
}

pub fn a_plan_error_says_what_is_not_read_without_an_issue_test() -> Nil {
  use <- owned_test.run(5000)
  let cases = [
    #(
      "an effect behind an apply prerequisite of an undecoded type",
      spell_plan.ApplyPrerequisiteNotRead(
        spell4_id: 1,
        effect_id: 2,
        prerequisite_type: 12,
      ),
      "the Spell4 row 1 has an effect 2 behind an apply prerequisite with a condition of type 12, which is not decoded",
    ),
    #(
      "a target prerequisite that reads the casts a unit holds, of a row the ledger cannot settle",
      spell_plan.TargetPrerequisiteReadsStruckUnit(
        spell4_id: 1,
        effect_id: 2,
        prerequisite_type: 15,
      ),
      "the Spell4 row 1 has an effect 2 aimed past the caster behind a target apply prerequisite with a condition of type 15, which reads what the casts held on the unit it reaches hold; a creature the strike names holds them and checks a gate that reads only them and its own state, and this row reaches a unit no strike names or its gate reads more",
    ),
    #(
      "a target prerequisite that reads a struck creature's own state",
      spell_plan.TargetPrerequisiteReadsStruckUnit(
        spell4_id: 1,
        effect_id: 2,
        prerequisite_type: 38,
      ),
      "the Spell4 row 1 has an effect 2 aimed past the caster behind a target apply prerequisite with a condition of type 38, which reads state of the unit it reaches that the caster's picture of the unit does not hold, and the gate is not one the creature checks itself",
    ),
    #(
      "a friendly spell's area",
      spell_plan.FriendlyAreaNotRead(
        spell4_id: 1,
        effect_id: 2,
        target_flags: 5,
      ),
      "the Spell4 row 1 hits no foes and has an effect 2 aimed by flags 5, which hold the caster and the area: a friendly spell's area finds the caster's allies, which the server does not read",
    ),
    #(
      "a state kept by a persistence prerequisite",
      spell_plan.ControlPersistenceNotRead(spell4_id: 1, effect_id: 2),
      "the Spell4 row 1 has a CCStateSet effect 2 on another unit kept through death or leaving by a persistence prerequisite, which the server does not read",
    ),
    #(
      "an aim with bit 8",
      spell_plan.ControlAimNotRead(spell4_id: 1, effect_id: 2, target_flags: 8),
      "the Spell4 row 1 has a CCStateSet effect 2 aimed by flags 8, and only the values 1 to 7 are read; bit 8's meaning is not known",
    ),
  ]
  list.each(cases, fn(row) {
    let #(name, error, sentence) = row
    assert spell_plan.describe(error:) == sentence as name
  })
}

/// The Spell4 ids of a tree with how each is started, in id order.
fn started_ids(spell spell: Spell) -> List(#(Int, spell_plan.Start)) {
  spell_plan.tree_started(spell:, started: fn(_) { True })
  |> list.map(fn(started) { #({ started.0 }.spell4_id.value, started.1) })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

pub fn tree_started_names_how_each_spell_of_a_tree_is_started_test() -> Nil {
  use <- owned_test.run(60_000)
  // `Spell4Effects.targetFlags` of the Proxy rows by `table_rows -- Spell4Effects spellId=<id>`:
  // aimed at the area (4) a Proxy starts its child on each struck unit, aimed at the caster (1)
  // on the caster (`cast` `children`).
  assert started_ids(spell: spell_tables.client_spell(spell4_id: 32_893))
    == [
      #(30_900, spell_plan.Proxied(target: spell_plan.OnEachStruck)),
      #(32_893, spell_plan.Pressed),
      #(41_869, spell_plan.Proxied(target: spell_plan.OnCaster)),
      #(77_116, spell_plan.Proxied(target: spell_plan.OnCaster)),
    ]
    as "Telekinetic Strike: the press, the child of the Proxy aimed at the area, and two aimed at the caster"
  assert started_ids(spell: spell_tables.client_spell(spell4_id: 32_812))
    == [
      #(32_812, spell_plan.Pressed),
      #(42_297, spell_plan.Proxied(target: spell_plan.OnEachStruck)),
    ]
    as "Crush: its second spell is started on each struck unit"
  list.each([23_148, 18_309, 37_968, 20_684], fn(base) {
    let ability = planted(base:)
    let started = started_ids(spell: ability)
    list.each(ability.stages, fn(stage) {
      assert list.contains(started, #(
        stage.spell.spell4_id.value,
        spell_plan.Pressed,
      ))
        as "Spell4Thresholds: a press casts each stage on the caster, so it is pressed"
    })
  })
}

pub fn the_tree_of_an_ability_and_the_tree_of_its_alternate_are_walked_together_test() -> Nil {
  use <- owned_test.run(60_000)
  // Telekinetic Strike's tree holds the spells 30900, 32893, 41869 and 77116 and Crush's 32812
  // and 42297 (`tree_started_names_how_each_spell_of_a_tree_is_started_test`); Crush stands in
  // as the alternate the Spell4 row would name (`Spell4.spell4IdMechanicAlternateSpell`).
  let strike = spell_tables.client_spell(spell4_id: 32_893)
  let crush = spell_tables.client_spell(spell4_id: 32_812)
  let ids = fn(spells: List(Spell)) {
    list.map(spells, fn(spell) { spell.spell4_id.value })
    |> list.sort(int.compare)
  }
  assert ids(spell_plan.tree_with_alternate(spell: strike))
    == [30_900, 32_893, 41_869, 77_116]
    as "an ability with no alternate walks its own tree alone"
  let surged = spell_plan.Spell(..strike, alternate: Some(crush))
  assert ids(spell_plan.tree_with_alternate(spell: surged))
    == [30_900, 32_812, 32_893, 41_869, 42_297, 77_116]
    as "an ability with an alternate walks both trees"
  assert list.map(
      spell_plan.tree_started_with_alternate(spell: surged),
      fn(started) { #({ started.0 }.spell4_id.value, started.1) },
    )
    |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
    == [
      #(30_900, spell_plan.Proxied(target: spell_plan.OnEachStruck)),
      #(32_812, spell_plan.Pressed),
      #(32_893, spell_plan.Pressed),
      #(41_869, spell_plan.Proxied(target: spell_plan.OnCaster)),
      #(42_297, spell_plan.Proxied(target: spell_plan.OnEachStruck)),
      #(77_116, spell_plan.Proxied(target: spell_plan.OnCaster)),
    ]
    as "each spell of both trees is told with how it is started"
}

pub fn a_proxy_aimed_at_the_caster_and_the_area_starts_its_child_both_ways_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects.targetFlags 5 holds the caster's bit and the area's, so `target_of` gives
  // `OnCaster` and `OnEachStruck`. The planted row 300001 is a Proxy of Telekinetic Strike
  // to 41869, which the strike's own Proxy row already starts on the caster; no client row is
  // aimed so at a spell of the fixture's trees.
  let assert Ok(strike) =
    spell_tables.planned_strike(
      rows: spell_tables.rows_with_effect(effect: spell_tables.effect_row(
        id: 300_001,
        spell: 32_893,
        type_: 26,
        target_flags: 5,
        delay: 0,
        phases: -1,
        data: 41_869,
        order: 9,
      )),
    )
    as "the plan builds with a Proxy aimed at the caster and the area"
  let started = started_ids(spell: strike)
  assert list.contains(started, #(
    41_869,
    spell_plan.Proxied(target: spell_plan.OnEachStruck),
  ))
    as "the area's bit starts the child on each struck unit"
  assert list.contains(started, #(
    41_869,
    spell_plan.Proxied(target: spell_plan.OnCaster),
  ))
    as "the caster's bit starts it on the caster"
}

pub fn the_spells_a_proc_casts_are_started_from_the_proc_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // The Proc rows (effectType 14) of the Stalker's passive tree name 60769, 79932 and 63366 in
  // dataBits01 (`Spell4Effects.effectType.14`, read by spell_plan_proc_test).
  let assert Ok(passive) =
    spell_plan.in_plans(
      plans: spell_plan.plans(client_tables.shared()),
      base: Spell4BaseId(29_131),
    )
    as "the plans hold the Stalker's innate passive"
  let started = started_ids(spell: passive)
  list.each([60_769, 79_932, 63_366], fn(spell4_id) {
    assert list.contains(started, #(
      spell4_id,
      spell_plan.FromProc(aim: spell_plan.AtHolder),
    ))
      as "a proc's spell is cast by its proc"
  })
  assert list.contains(started, #(passive.spell4_id.value, spell_plan.Pressed))
    as "the passive's own spell is the root, which nothing started but the plan"
}

pub fn the_gos_of_a_cast_are_numbered_from_0_in_order_and_a_count_of_0_has_none_test() -> Nil {
  use <- owned_test.run(60_000)
  assert [0, 1, 2, 3, 4] == spell_plan.go_numbers(go_count: 5)
    as "a cast of five gos numbers them 0 to 4, the bit each phaseFlags names (Spell4Effects.phaseFlags: bit n is go n)"
  assert [0] == spell_plan.go_numbers(go_count: 1)
    as "a cast of one go has go 0"
  assert [] == spell_plan.go_numbers(go_count: 0)
    as "a ChargeRelease ability held until its release has no go (spell_plan.go_times_ms)"
}

pub fn a_requirement_of_type_15_plans_as_a_focus_requirement_with_result_167_and_a_type_18_one_is_not_read_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4.casterInnateRequirement.15: type 15 tests the caster's Focus (slot -1) and its
  // failure gives 167 (Spell4CastResult.167). Rows: 26636 holds eval 8 (a percentage, less
  // than) of 100; 45420 holds eval 2 (the amount, at least) of 5.
  assert spell_tables.client_spell(26_636).requirements
    == [
      spell_plan.Requirement(
        slot: -1,
        measure: spell_plan.PercentOfMax,
        comparison: spell_plan.Less,
        value: 100,
        result: 167,
      ),
    ]
    as "26636: type 15, eval 8, value 100"
  assert spell_tables.client_spell(45_420).requirements
    == [
      spell_plan.Requirement(
        slot: -1,
        measure: spell_plan.Amount,
        comparison: spell_plan.AtLeast,
        value: 5,
        result: 167,
      ),
    ]
    as "45420: type 15, eval 2, value 5"
  // 88568 (the Fusion Probe) holds type 18 in requirement0 and type 15 in requirement1:
  // type 18 is read through the class mechanic's default case with registers the client
  // never sets (the fact's open question), so it is not read and the whole spell is left out.
  let tables = fixture_tables.shared()
  assert spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id: 88_568,
      chain: [],
    )
    == Error(spell_plan.UnreadRequirement(
      spell4_id: 88_568,
      requirement_type: 18,
    ))
    as "requirement type 18 is not read"
}

/// The phase_flags the plan reads for row `row_id` of spell `spell4_id` in `tables`.
fn phase_flags_read(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  row_id row_id: Int,
) -> Int {
  let assert Ok(row) =
    spell_plan.effects_of(spell_plan.sources_of(tables:), spell4_id:)
    |> list.find(fn(effect) { effect.id == row_id })
    as "the spell's rows hold the row"
  row.phase_flags
}

pub fn a_channel_without_spellchannelflags_bit_1_reads_a_phaseflags_1_row_with_no_ticktime_as_naming_every_pulse_test() -> Nil {
  use <- owned_test.run(60_000)
  // Discharge 58832 (Spell4Base 38201, castMethod 1, spellChannelFlags 0, 3 pulses) holds
  // Damage row 141368 (phaseFlags 1, tickTime 0). Each case edits one cell of a real row
  // (synthetic) and reads the row through the plan's grouping; -1 names every pulse
  // (`spell_effect.names_phase`). `Spell4Effects.phaseFlags.channel`, `opcode.0x7f4.phase`.
  let every_pulse = -1
  let cases = [
    #(
      "the row as the client holds it",
      "Spell4Effects",
      141_368,
      [],
      every_pulse,
    ),
    #(
      "a row with a tickTime (and a durationTime of one tick, which the area load needs) keeps the first pulse",
      "Spell4Effects",
      141_368,
      [#("tickTime", Integer(2000)), #("durationTime", Integer(2000))],
      1,
    ),
    #(
      "a channel with bit 1 keeps the first pulse",
      "Spell4",
      58_832,
      [#("spellChannelFlags", Integer(1))],
      1,
    ),
    #(
      "a mask of pulses keeps its bits",
      "Spell4Effects",
      141_368,
      [#("phaseFlags", Integer(6))],
      6,
    ),
    #(
      "a row of no phase stays out",
      "Spell4Effects",
      141_368,
      [#("phaseFlags", Integer(0))],
      0,
    ),
    #(
      "a row of every phase stays",
      "Spell4Effects",
      141_368,
      [#("phaseFlags", Integer(-1))],
      -1,
    ),
    #(
      "a one-go cast keeps the row",
      "Spell4Base",
      38_201,
      [#("castMethod", Integer(0))],
      1,
    ),
    #(
      "a castMethod 3 spell is a channel too, as the client keeps one record for both",
      "Spell4Base",
      38_201,
      [#("castMethod", Integer(3))],
      -1,
    ),
  ]
  list.each(cases, fn(found) {
    let #(reason, table, id, changes, expected) = found
    use tables <- fixture_tables.changed(table:, id:, with: changes)
    assert phase_flags_read(tables:, spell4_id: 58_832, row_id: 141_368)
      == expected
      as reason
  })
  // The client's table holds 1,129 rows of a spellId with no Spell4 row; the row stays as it
  // is and the load does not refuse it.
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 141_368,
    with: [#("spellId", Integer(3))],
    body: fn(tables) {
      assert phase_flags_read(tables:, spell4_id: 3, row_id: 141_368) == 1
        as "a row whose spellId has no Spell4 row is left as the client holds it"
    },
  )
  let tables = fixture_tables.shared()
  assert phase_flags_read(tables:, spell4_id: 32_818, row_id: 65_493)
    == every_pulse
    as "Meditate's Focus row 65493 (Spell4 32818, text 243889: every 1 s for 5 s)"
  assert phase_flags_read(tables:, spell4_id: 58_841, row_id: 141_384)
    == every_pulse
    as "Emission's Heal row 141384 (Spell4 58841, text 508644: every 0.41s)"
  assert phase_flags_read(tables:, spell4_id: 5725, row_id: 10_256)
    == every_pulse
    as "the Activate row 10256 (Spell4 5725; a type 7 row has no apply on the client)"
}

pub fn effects_by_spell_holds_the_client_rows_but_for_the_phase_flags_the_rule_names_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let grouped = spell_plan.effects_by_spell(tables:)
  let phased =
    spell_phase.all(tables)
    |> list.map(fn(phase) { phase.spell4_id_owner })
    |> set.from_list
  // The rows of the one go of a Normal cast that name only later goes, and each row of the
  // channel class with the go count of its channel, the count the client expects
  // ((channelMaxTime - channelInitialDelay + channelPulseTime) / channelPulseTime).
  let changed =
    list.map(spell4_effects.all(tables), fn(row) {
      let assert Ok(read) =
        dict.get(grouped, row.spell_id)
        |> result.try(list.find(_, fn(effect) { effect.id == row.id }))
        as "the grouping holds every row of the table"
      assert spell4_effects.Spell4Effects(..read, phase_flags: row.phase_flags)
        == row
        as "a row differs from the table's in no column but phase_flags"
      let channel =
        spell4.get(tables:, id: Spell4Id(row.spell_id))
        |> result.try(fn(spell) {
          spell4_base.get(
            tables:,
            id: Spell4BaseId(spell.spell4_base_id_base_spell),
          )
          |> result.map(fn(base) { #(spell, base) })
        })
      let in_class = case channel {
        Ok(#(spell, base)) ->
          { base.cast_method == 1 || base.cast_method == 3 }
          && int.bitwise_and(spell.spell_channel_flags, 1) == 0
          && row.phase_flags == 1
          && row.tick_time == 0
        Error(Nil) -> False
      }
      // A Normal cast (castMethod 0) with no SpellPhase row has one go
      // (`Spell4Effects.phaseFlags.normal`): a mask that is not 0 and lacks bit 0.
      let of_the_one_go = case channel {
        Ok(#(_, base)) ->
          base.cast_method == 0
          && !set.contains(phased, row.spell_id)
          && row.phase_flags != 0
          && int.bitwise_and(row.phase_flags, 1) == 0
        Error(Nil) -> False
      }
      assert read.phase_flags
        == case in_class || of_the_one_go {
          True -> -1
          False -> row.phase_flags
        }
        as "phase_flags is -1 exactly where phaseFlags 1, tickTime 0, castMethod 1 or 3 and bit 1 of spellChannelFlags is clear, and where a Normal cast with no phase rows names only later goes"
      let pulses = case in_class, channel {
        True, Ok(#(spell, _)) ->
          Ok(
            {
              spell.channel_max_time
              - spell.channel_initial_delay
              + spell.channel_pulse_time
            }
            / spell.channel_pulse_time,
          )
        _, _ -> Error(Nil)
      }
      #(of_the_one_go, pulses)
    })
  let go_counts_of_class = list.filter_map(changed, fn(row) { row.1 })
  assert list.count(changed, fn(row) { row.0 }) == 592
    as "592 rows of Normal casts with no phase rows name only later goes"
  let in_one_pulse = list.count(go_counts_of_class, fn(gos) { gos == 1 })
  assert #(list.length(go_counts_of_class) - in_one_pulse, in_one_pulse)
    == #(4002, 529)
    as "the class holds 4,002 rows in channels of several pulses and 529 in channels of one pulse (4,531), as the client's tables hold them"
}

/// `count` times `pulse` ms apart from `first`.
fn pulses(first first: Int, pulse pulse: Int, count count: Int) -> List(Int) {
  number_support.counting(from: 0, count:)
  |> list.map(fn(index) { first + index * pulse })
}

pub fn channeled_field_goes_at_every_pulse_the_client_counts_test() -> Nil {
  use <- owned_test.run(10_000)
  // A ChanneledField (castMethod 3) has a channel record as a Channeled spell has
  // (`0x14055e180`), and the client counts (channelMaxTime - channelInitialDelay +
  // channelPulseTime) / channelPulseTime gos of it, the first at channelInitialDelay
  // (`0x14053d1f0`). Each case holds the row's three times.
  list.each(
    [
      #("Energy Auger's field 34458, 500/3000/500", 34_458, pulses(500, 500, 6)),
      #("Restraint's field 38836, 0/4000/1000", 38_836, pulses(0, 1000, 5)),
      #("Voidspring's field 39261, 0/12000/1000", 39_261, pulses(0, 1000, 13)),
    ],
    fn(found) {
      let #(reason, spell4_id, expected) = found
      assert spell_plan.go_times_ms(spell: spell_tables.client_spell(spell4_id:))
        == expected
        as reason
    },
  )
}

pub fn a_field_row_of_phase_one_acts_at_every_pulse_test() -> Nil {
  use <- owned_test.run(10_000)
  // Energy Auger's tooltip (text 263097) and Restraint's (text 243885) have these fields
  // act at each pulse, and the rows are phaseFlags 1. No client function read settles the
  // phase of a field's row, so reading it as every pulse is a marked guess, the reading a
  // Channeled spell's rows take.
  let tables = fixture_tables.shared()
  list.each(
    [
      #("Energy Auger's field 34458, its Proxy 73302", 34_458, 73_302),
      #("Restraint's field 38836, its damage row 84027", 38_836, 84_027),
      #("Restraint's field 38836, its root row 84023", 38_836, 84_023),
    ],
    fn(found) {
      let #(reason, spell4_id, row_id) = found
      assert phase_flags_read(tables:, spell4_id:, row_id:) == -1 as reason
    },
  )
}

pub fn a_field_with_channel_flag_bit_one_keeps_its_phases_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 76745 is a ChanneledField whose spellChannelFlags is 1: with that bit the client
  // takes each row's phaseFlags as they are (`opcode.0x7f4.phase`), so row 199309's 1 names
  // the first pulse alone. Neither field with the bit (76745, 76772) plans, so the row is
  // read as the plan reads it, without the plan.
  assert phase_flags_read(
      tables: fixture_tables.shared(),
      spell4_id: 76_745,
      row_id: 199_309,
    )
    == 1
    as "row 199309 keeps its phaseFlags under the bit"
  use tables <- fixture_tables.changes_deriving(
    edits: [#("Spell4", 76_745, [#("spellChannelFlags", Integer(0))])],
    derivations: [],
  )
  assert phase_flags_read(tables:, spell4_id: 76_745, row_id: 199_309) == -1
    as "the same row of the same field without the bit names every pulse"
}
