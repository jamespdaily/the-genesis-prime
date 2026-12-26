//// Every row of a summoned unit (Spell4Effects types 21, 36, 98 and 137) on the client's
//// tables: its class (`spell_plan.summon_class`), and what the bot spells plan. A bot spell
//// holds a type 98 row behind the faction prerequisite 30100 or 30101.

import genesis_prime/data/table/id.{Creature2Id, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/shared/spell/spell_plan.{
  type LeftOutReason, LeftOut, SummonCovered, SummonRefused,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import support/client_tables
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
    |> list.filter(fn(row) { list.contains(summon_types, row.effect_type) })
  assert list.length(effects) == 2731
    as "table_rows -- Spell4Effects effectType=21, 36, 98 and 137"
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
  assert #(refused(21), refused(36), refused(98), refused(137))
    == #(744, 348, 8, 1)
  assert list.count(classes, fn(one) { one.1 == SummonCovered }) == 1630
  let by_reason = fn(why: LeftOutReason) {
    list.count(classes, fn(one) { one.1 == SummonRefused(why:) })
  }
  assert by_reason(spell_plan.SummonMountNotRead) == 348
  assert by_reason(spell_plan.SummonAimedPastCaster) == 692
  assert by_reason(spell_plan.SummonWithoutLife) == 46
  assert by_reason(spell_plan.SummonUnderPersistence) == 7
  assert by_reason(spell_plan.SummonGatedOnTarget) == 4
  assert by_reason(spell_plan.SummonTicks) == 4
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
  // Spell4.engineer_bot_attacks), none for the Bruiserbot's.
  let attack_base =
    dict.from_list([
      #(42_683, Some(20_491)),
      #(59_846, Some(20_491)),
      #(42_682, Some(32_801)),
      #(59_845, Some(32_801)),
      #(42_684, Some(20_399)),
      #(59_847, Some(20_399)),
      #(42_685, None),
      #(59_848, None),
    ])
  let spell4 = fn(id) {
    let assert Ok(row) = spell4.get(tables, Spell4Id(id)) as "a Spell4 row"
    row
  }
  let attacking =
    bot_rows(tables)
    |> list.map(fn(row) { row.spell_id })
    |> list.unique
    |> list.filter(fn(spell4_id) {
      let found =
        list.map(bots(plan(tables, spell4_id)), fn(bot) {
          let Creature2Id(creature) = bot.creature_id
          let assert Ok(base) = dict.get(attack_base, creature) as "a bot"
          case base, bot.attack {
            None, None -> False
            Some(base), Some(attack) -> {
              let cast = spell4(attack.spell4_id.value)
              assert cast.spell4_base_id_base_spell == base
              assert cast.tier_index == spell4(spell4_id).tier_index
                as "the attack of the summon's own tier"
              True
            }
            _, _ -> panic as "an attack for the three bots and no other"
          }
        })
      list.first(found) |> result.unwrap(False)
    })
  assert list.length(attacking) == 28
}
