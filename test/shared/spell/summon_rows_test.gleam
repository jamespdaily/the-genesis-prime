//// Every row of a summoned unit (Spell4Effects types 21, 36, 98 and 137) on the client's
//// tables: its class (`spell_plan.summon_class`), and what the bot spells plan. A bot spell
//// holds a type 98 row behind the faction prerequisite 30100 or 30101.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Spell4EffectsId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/shared/combat/area
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan.{
  type LeftOutReason, LeftOut, SummonCovered, SummonRefused,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import support/client_tables
import support/event_record_support
import support/spell_tables
import tools/owned_test
import unitest

const summon_types = [21, 36, 98, 137]

const limiter_spell = 56_487

/// The rows of these effect types with their readings.
fn rows(
  tables: table_store.Tables,
  effect_type: Int,
) -> List(#(Spell4Effects, Result(spell_plan.RowReading, spell_plan.PlanError))) {
  spell_tables.rows_read(tables:, effect_type:)
}

/// The type 98 rows of the bot spells.
fn bot_rows(tables: table_store.Tables) -> List(Spell4Effects) {
  spell4_effects.all(tables)
  |> list.filter(fn(row) {
    row.effect_type == 98
    && {
      row.prerequisite_id_caster_apply == 30_100
      || row.prerequisite_id_caster_apply == 30_101
    }
  })
}

fn plan(tables: table_store.Tables, spell4_id: Int) -> spell_plan.Spell {
  let assert Ok(spell) =
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id:,
      chain: [],
    )
    as { "Spell4 " <> int.to_string(spell4_id) <> " plans" }
  spell
}

fn bots(spell: spell_plan.Spell) -> List(spell_plan.BotSummon) {
  list.filter_map(spell.effects, fn(planned) {
    spell_plan.as_summon(planned.kind)
  })
}

pub fn every_summon_row_falls_in_one_class_with_the_designs_counts_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let effects =
    spell4_effects.all(client_tables.shared())
    |> list.filter(fn(row) {
      // Type 36, a mount, is judged row by row below.
      list.contains(summon_types, row.effect_type) && row.effect_type != 36
    })
  assert list.length(effects) == 2383
    as "table_rows -- Spell4Effects effectType=21, 98 and 137"
  let classes =
    list.map(effects, fn(row) {
      let assert Ok(class) = spell_plan.summon_class(row)
        as { "row " <> int.to_string(row.id) <> " falls in a class" }
      #(row.effect_type, class)
    })
  let refused = fn(effect_type) {
    list.count(classes, fn(one) {
      one.0 == effect_type && one.1 != SummonCovered
    })
  }
  assert #(refused(21), refused(98), refused(137)) == #(744, 8, 1)
  assert list.count(classes, fn(one) { one.1 == SummonCovered }) == 1630
  let by_reason = fn(why: LeftOutReason) {
    list.count(classes, fn(one) { one.1 == SummonRefused(why:) })
  }
  assert by_reason(spell_plan.SummonAimedPastCaster) == 692
  assert by_reason(spell_plan.SummonWithoutLife) == 46
  assert by_reason(spell_plan.SummonUnderPersistence) == 7
  assert by_reason(spell_plan.SummonGatedOnTarget) == 4
  assert by_reason(spell_plan.SummonTicks) == 4
}

pub fn every_vanity_pet_row_but_one_plans_a_pet_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let outcomes =
    list.map(rows(client_tables.shared(), 137), fn(read) {
      let #(row, reading) = read
      let why = "SummonVanityPet row " <> int.to_string(row.id)
      case spell_plan.summon_class(row), reading {
        Ok(SummonCovered),
          Ok(spell_plan.Applied(spell_plan.ReadEffects(effects:)))
        -> {
          let assert [pet] =
            list.filter_map(effects, fn(planned) {
              spell_plan.as_pet(planned.kind)
            })
            as why
          assert pet.creature_id == Creature2Id(row.data_bits00) as why
          Ok(Nil)
        }
        Ok(SummonRefused(why: reason)), _ -> {
          assert reading == Ok(LeftOut(why: reason)) as why
          Error(reason)
        }
        _, _ -> panic as why
      }
    })
  assert list.length(outcomes) == 280
    as "table_rows -- Spell4Effects effectType=137"
  assert list.filter_map(outcomes, fn(outcome) {
      case outcome {
        Error(reason) -> Ok(reason)
        Ok(Nil) -> Error(Nil)
      }
    })
    == [spell_plan.SummonAimedPastCaster]
}

/// The class of a SummonMount row by its own columns: a row not aimed at the caster alone,
/// and one with no life (no duration and no flags bit 2), is refused; its target persistence
/// is the ride's end condition, so it refuses nothing.
fn mount_class(row: Spell4Effects) -> spell_plan.SummonClass {
  let lasts = row.duration_time != 0 || int.bitwise_and(row.flags, 2) != 0
  case row.target_flags == 1, lasts {
    False, _ -> SummonRefused(why: spell_plan.SummonAimedPastCaster)
    True, False -> SummonRefused(why: spell_plan.SummonWithoutLife)
    True, True -> SummonCovered
  }
}

pub fn every_mount_row_falls_in_the_class_its_columns_give_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each(rows(tables, 36), fn(read) {
    let #(row, reading) = read
    let why = "SummonMount row " <> int.to_string(row.id)
    assert spell_plan.summon_class(row) == Ok(mount_class(row)) as why
    case mount_class(row), reading {
      SummonRefused(why: reason), _ -> {
        assert reading == Ok(LeftOut(why: reason)) as why
      }
      SummonCovered, Ok(spell_plan.Applied(spell_plan.ReadEffects(effects:))) -> {
        let assert [mount] =
          list.filter_map(effects, fn(planned) {
            spell_plan.as_mount(planned.kind)
          })
          as why
        assert mount.creature_id == Creature2Id(row.data_bits00) as why
        assert mount.board_display_id == row.data_bits04 as why
        let assert Ok(creature) = creature2.get(tables, mount.creature_id)
          as why
        let vehicle = case creature.unit_vehicle_id {
          0 -> row.data_bits01
          own -> own
        }
        assert mount.vehicle_id == vehicle && vehicle != 0 as why
      }
      SummonCovered, _ -> panic as why
    }
  })
}

pub fn a_refused_summon_row_is_left_out_by_name_and_the_rest_of_the_spell_plans_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let readings = rows(tables, 98)
  list.each([189_689, 108_293], fn(effect_id) {
    let assert Ok(#(_, reading)) =
      list.find(readings, fn(read) { { read.0 }.id == effect_id })
      as "Spell4 73125's row and Spell4 46259's, both targetFlags 2"
    assert reading == Ok(LeftOut(why: spell_plan.SummonAimedPastCaster))
  })
  assert bots(plan(tables, 46_259)) == []
    as "Spell4 46259 plans without its summon row"
}

pub fn each_bot_spells_proxy_rows_cast_only_the_limiter_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let spells =
    bot_rows(tables) |> list.map(fn(row) { row.spell_id }) |> list.unique
  assert list.length(bot_rows(tables)) == 74
  assert list.length(spells) == 37
  let proxies =
    list.map(spells, fn(spell4_id) {
      let children =
        spell4_effects.all(tables)
        |> list.filter(fn(row) {
          row.spell_id == spell4_id && row.effect_type == 26
        })
        |> list.map(fn(row) { row.data_bits00 })
        |> list.unique
      assert list.length(bots(plan(tables, spell4_id))) == 2
        as {
          "Spell4 "
          <> int.to_string(spell4_id)
          <> " plans its bot for each faction"
        }
      #(spell4_id, children)
    })
  assert list.count(proxies, fn(one) { one.1 == [limiter_spell] }) == 36
  assert list.filter(proxies, fn(one) { one.1 == [] }) == [#(71_000, [])]
}

pub fn each_bot_summon_finds_its_attack_at_its_own_tier_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // The attack spells' Spell4Base of each bot's two creatures (record
  // Spell4.engineer_bot_attacks).
  let attack_base =
    dict.from_list([
      #(42_683, 20_491),
      #(59_846, 20_491),
      #(42_682, 32_801),
      #(59_845, 32_801),
      #(42_684, 20_399),
      #(59_847, 20_399),
      #(42_685, 21_194),
      #(59_848, 21_194),
    ])
  let spell4 = fn(id) {
    let assert Ok(row) = spell4.get(tables, Spell4Id(id)) as "a Spell4 row"
    row
  }
  bot_rows(tables)
  |> list.map(fn(row) { row.spell_id })
  |> list.unique
  |> list.each(fn(spell4_id) {
    use bot <- list.each(bots(plan(tables, spell4_id)))
    let Creature2Id(creature) = bot.creature_id
    let assert Ok(base) = dict.get(attack_base, creature) as "a bot"
    let assert Some(attack) = bot.attack as "every bot spell's bot attacks"
    let cast = spell4(attack.spell4_id.value)
    assert cast.spell4_base_id_base_spell == base
    assert cast.tier_index == spell4(spell4_id).tier_index
      as "the attack of the summon's own tier"
  })
}

/// The attack of the bot of each tier's summon spell whose creature is one of `creatures`,
/// with the tier, in tier order.
fn attacks_by_tier(
  tables: table_store.Tables,
  creatures: List(Int),
) -> List(#(Int, spell_plan.BotAttack)) {
  bot_rows(tables)
  |> list.filter(fn(row) { list.contains(creatures, row.data_bits00) })
  |> list.map(fn(row) { row.spell_id })
  |> list.unique
  |> list.map(fn(spell4_id) {
    let assert Ok(summon) = spell4.get(tables, Spell4Id(spell4_id))
      as "a Spell4 row"
    let assert [bot, ..] = bots(plan(tables, spell4_id))
    let assert Some(attack) = bot.attack as "the bot attacks"
    #(summon.tier_index, attack)
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// The rows of this effect type of the spell.
fn rows_of(
  tables: table_store.Tables,
  spell4_id: Int,
  effect_type: Int,
) -> List(Spell4Effects) {
  spell4_effects.all(tables)
  |> list.filter(fn(row) {
    row.spell_id == spell4_id && row.effect_type == effect_type
  })
}

pub fn each_bruiserbot_tier_blows_twice_in_three_metres_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let tiers = attacks_by_tier(tables, [42_685, 59_848])
  assert list.map(tiers, fn(one) { one.0 }) == [1, 2, 3, 4, 5, 6, 7, 8, 9]
  let spells = [35_503, ..event_record_support.int_range(56_318, 8)]
  let children = [49_907, ..event_record_support.int_range(56_326, 8)]
  list.each(list.zip(tiers, list.zip(spells, children)), fn(row) {
    let #(#(_, attack), #(spell4_id, child)) = row
    assert attack.spell4_id == Spell4Id(spell4_id)
    assert #(attack.period_ms, attack.cast_ms, attack.range)
      == #(2000, 1500, 3.0)
    let assert [proxy] = rows_of(tables, spell4_id, 26)
    assert #(proxy.data_bits00, proxy.target_flags, proxy.threat_multiplier)
      == #(child, 4, 3.0)
    let assert [damage] = rows_of(tables, child, 8)
    assert #(damage.damage_type, damage.target_flags, damage.threat_multiplier)
      == #(1, 2, 3.0)
    let row =
      area.Row(
        min_range: 0.0,
        max_range: 3.0,
        degrees: 360.0,
        target_count: 5,
        order: area.Nearest,
      )
    assert attack.blow
      == spell_plan.AreaPulses(
        pulses_ms: [250, 1000],
        row:,
        spell4_id: Spell4Id(child),
        damage_effect_id: Spell4EffectsId(damage.id),
      )
    let assert Ok(Some(around)) =
      spell_area.area_of_spell(tables:, spell4_id: attack.spell4_id)
    assert around.row == row
    assert around.inside == area.InsideRow as "no telegraph row names it"
  })
}

pub fn each_repairbot_tier_restores_shield_after_its_shot_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let tiers = attacks_by_tier(tables, [42_682, 59_845])
  assert list.map(tiers, fn(one) { one.0 }) == [1, 2, 3, 4, 5, 6, 7, 8, 9]
  let spells = [49_983, ..event_record_support.int_range(55_830, 8)]
  let children = event_record_support.int_range(70_622, 9)
  let heals = [179_675, ..event_record_support.int_range(179_680, 8)]
  list.each(
    list.zip(tiers, list.zip(spells, list.zip(children, heals))),
    fn(row) {
      let #(#(_, attack), #(spell4_id, #(child, heal_row))) = row
      assert attack.spell4_id == Spell4Id(spell4_id)
      let assert [damage] = rows_of(tables, spell4_id, 8)
      let assert [proxy] = rows_of(tables, spell4_id, 26)
      assert #(proxy.data_bits00, proxy.delay_time) == #(child, 250)
      assert attack.cast_ms == 500
      let assert spell_plan.Shot(
        damage_effect_id:,
        shields: [
          spell_plan.BotShield(
            after_ms: 250,
            spell4_id: shield,
            heal:,
            area_effects: _,
          ),
        ],
      ) = attack.blow
      assert damage_effect_id == Spell4EffectsId(damage.id)
      assert shield == Spell4Id(child)
      let assert spell_plan.Heal(
        effect_id:,
        vital: effect_kind.Shield,
        condition: spell_plan.Always,
        delay_ms: 0,
        ..,
      ) = heal
      assert effect_id == Spell4EffectsId(heal_row)
    },
  )
}

/// One pet spell, 79635, holds a second row, of type 92 (AchievementAdvance), which no rule
/// plays (genesis_prime/shared/player/achievement_book states it); the others hold their summon
/// alone.
pub fn one_pet_spell_holds_a_row_beside_its_summon_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let spells =
    rows(tables, 137)
    |> list.map(fn(read) { { read.0 }.spell_id })
    |> list.unique
  let others =
    list.flat_map(spells, fn(spell4_id) {
      spell4_effects.all(tables)
      |> list.filter(fn(row) {
        row.spell_id == spell4_id && row.effect_type != 137
      })
    })
  assert list.unique(list.map(others, fn(row) { row.effect_type })) == [92]
  assert #(list.length(spells), list.map(others, fn(row) { row.spell_id }))
    == #(280, [79_635])
}

/// The Geist, tiers 1 to 9, False Retreat, tiers 1 to 9, and Fade Out at tier 9.
const geist_spells = [
  36_155, 55_888, 55_889, 55_890, 55_891, 55_892, 55_893, 55_894, 55_895,
]

const marker_spells = [
  39_246, 60_280, 60_281, 60_282, 60_283, 60_284, 60_285, 60_286, 60_287,
]

const fade_out_tier_9 = 54_324

pub fn the_geist_the_marker_and_the_illusion_are_planned_and_every_other_timed_pet_is_left_out_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let others =
    rows(tables, 98)
    |> list.filter(fn(read) {
      let row = read.0
      spell_plan.summon_class(row) == Ok(SummonCovered)
      && !list.contains([30_100, 30_101], row.prerequisite_id_caster_apply)
    })
  let planned =
    list.filter_map(others, fn(read) {
      case read.1 {
        Ok(spell_plan.Applied(spell_plan.ReadEffects(effects:))) -> {
          let assert [pet] =
            list.filter_map(effects, fn(effect) {
              spell_plan.as_pet(effect.kind)
            })
            as "the row's pet"
          Ok(#({ read.0 }.spell_id, pet.kind))
        }
        _ -> Error(Nil)
      }
    })
  let expected =
    list.flatten([
      list.map(geist_spells, fn(spell) { #(spell, spell_plan.Fights) }),
      list.map([fade_out_tier_9, ..marker_spells], fn(spell) {
        #(spell, spell_plan.Stands)
      }),
    ])
  assert list.sort(planned, fn(one, other) { int.compare(one.0, other.0) })
    == list.sort(expected, fn(one, other) { int.compare(one.0, other.0) })
  let left_out =
    list.count(others, fn(read) {
      read.1 == Ok(spell_plan.LeftOut(why: spell_plan.SummonNotYetBuilt))
    })
  assert list.length(planned) == 19
  assert left_out == 51
  assert list.length(others) == 70 as "no row is read any other way"
}

pub fn the_geists_attack_is_its_own_tiers_shot_every_2250_ms_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // Each summon tier, its tier of Spell4Base 21759 and that spell's one damage row. The
  // period is the summon tooltip's (text 291623).
  use #(summon, attack, damage) <- list.each([
    #(36_155, 36_174, 74_583),
    #(55_888, 55_896, 133_409),
    #(55_889, 55_897, 133_410),
    #(55_890, 55_898, 133_411),
    #(55_891, 55_899, 133_413),
    #(55_892, 55_900, 133_414),
    #(55_893, 55_901, 133_415),
    #(55_894, 55_902, 133_416),
    #(55_895, 55_903, 133_417),
  ])
  let why = "Spell4 " <> int.to_string(summon)
  let assert [pet] =
    list.filter_map(plan(tables, summon).effects, fn(planned) {
      spell_plan.as_pet(planned.kind)
    })
    as why
  assert pet.attack
    == Some(spell_plan.BotAttack(
      spell4_id: Spell4Id(attack),
      period_ms: 2250,
      cast_ms: 0,
      range: 6.0,
      blow: spell_plan.Shot(
        damage_effect_id: Spell4EffectsId(damage),
        shields: [],
      ),
    ))
    as why
}
