//// What a guild's perks give, read from the effect row of each perk's spell. A member has it
//// while its guild's standing holds the perk as active: no spell is cast on it and it holds no
//// buff (each perk's spell has `uiFlags` 4, one effect row and no proxy).
////
//// - Effect type 50 raises what `dataBits00` names (1 experience, 7 reputation, 2 the currency
////   of the id in `dataBits01`) by the float in `dataBits02` (Spell4Effects 99045, 104212,
////   104215, 107054, 107055).
//// - Effect type 17 multiplies the unit property of `dataBits00` by the float in `dataBits02`;
////   the influence perk's row 107061 names property 116.
//// - Effect type 21 starts the creature of `dataBits00` (rows 124923, 124970).
//// - Each lasts its row's `durationTime`.
//// - The part of a unit a percent leaves is cut off, the server's choice.

import genesis_prime/character/item/currency
import genesis_prime/data/message/float32
import genesis_prime/data/table/guild_perk.{type GuildPerk}
import genesis_prime/data/table/id.{type Creature2Id, Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4_effects.{type Spell4Effects}
import genesis_prime/shared/spell/effect_kind
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set

/// The unit property the influence perk's row raises.
const influence_property = 116

/// What a bonus raises.
pub type Gain {
  Experience
  Reputation
  /// The currency of this CurrencyType id.
  Currency(currency_type_id: Int)
  Influence
}

/// The creature a perk calls, and for how long.
pub type Summon {
  Summon(creature_id: Creature2Id, lasts_ms: Int)
}

/// What the spell of a perk does.
type Given {
  Raises(gain: Gain, percent: Int, lasts_ms: Int)
  Calls(summon: Summon)
}

/// The bonuses of the guild perks that are active.
pub opaque type Bonus {
  Bonus(percents: List(#(Gain, Int)))
}

/// What each perk with a spell gives, by its GuildPerk id.
const given_key: table_store.DerivedKey(Dict(Int, Given)) =
  table_store.DerivedKey("guild perk spells")

/// Reads each perk's spell once; a spell with no effect row read here fails the load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: given_key, build: fn(tables) {
    let perks =
      list.filter(guild_perk.all(tables), fn(perk) {
        perk.spell4_id_activate != 0
      })
    let spells =
      set.from_list(list.map(perks, fn(perk) { perk.spell4_id_activate }))
    let rows =
      list.filter(spell4_effects.all(tables), fn(row) {
        set.contains(spells, row.spell_id)
      })
    list.try_map(perks, fn(perk) {
      given(perk, rows)
      |> result.replace_error(
        "GuildPerk "
        <> int.to_string(perk.id)
        <> "'s spell "
        <> int.to_string(perk.spell4_id_activate)
        <> " has no effect the server reads",
      )
    })
    |> result.map(dict.from_list)
  })
}

/// What the first row of the perk's spell that the server reads gives, by the perk's id.
fn given(
  perk: GuildPerk,
  rows: List(Spell4Effects),
) -> Result(#(Int, Given), Nil) {
  list.filter(rows, fn(row) { row.spell_id == perk.spell4_id_activate })
  |> list.find_map(read)
  |> result.map(fn(given) { #(perk.id, given) })
}

fn read(row: Spell4Effects) -> Result(Given, Nil) {
  let kind = effect_kind.kind_of(effect_type: row.effect_type)
  let lasts_ms = row.duration_time
  use <- bool.guard(
    when: kind == effect_kind.SummonCreature,
    return: Ok(
      Calls(Summon(creature_id: Creature2Id(row.data_bits00), lasts_ms:)),
    ),
  )
  // A Fluff row holds what it changes in its data: the influence perk's names a unit
  // property.
  case
    kind == effect_kind.RewardPropertyModifier,
    kind == effect_kind.Fluff && row.data_bits00 == influence_property
  {
    True, _ -> {
      use gain <- result.try(case row.data_bits00 {
        1 -> Ok(Experience)
        2 -> Ok(Currency(row.data_bits01))
        7 -> Ok(Reputation)
        _ -> Error(Nil)
      })
      use share <- result.map(float_of(row.data_bits02))
      Raises(gain:, percent: percent(share), lasts_ms:)
    }
    False, True -> {
      use factor <- result.map(float_of(row.data_bits02))
      Raises(gain: Influence, percent: percent(factor -. 1.0), lasts_ms:)
    }
    False, False -> Error(Nil)
  }
}

fn float_of(number: Int) -> Result(Float, Nil) {
  float32.bits(number:) |> result.try(float32.value)
}

fn percent(share: Float) -> Int {
  float.round(share *. 100.0)
}

fn given_by(tables: table_store.Tables, perk: Int) -> Result(Given, Nil) {
  table_store.derived(tables:, key: given_key) |> dict.get(perk)
}

/// No bonus.
pub fn none() -> Bonus {
  Bonus(percents: [])
}

/// The bonuses of the active perks `perks`, by their GuildPerk ids.
pub fn of(tables tables: table_store.Tables, perks perks: List(Int)) -> Bonus {
  Bonus(
    percents: list.filter_map(perks, fn(perk) {
      case given_by(tables, perk) {
        Ok(Raises(gain:, percent:, ..)) -> Ok(#(gain, percent))
        _ -> Error(Nil)
      }
    }),
  )
}

/// `amount` of `gain` with its bonus. A loss is not raised.
pub fn raised(bonus bonus: Bonus, gain gain: Gain, amount amount: Int) -> Int {
  let percent =
    list.fold(bonus.percents, 0, fn(sum, raised) {
      case raised.0 == gain {
        True -> sum + raised.1
        False -> sum
      }
    })
  amount + int.max(amount, 0) * percent / 100
}

/// `amount` of the currency `currency_type_id` that the character earns other than by looting
/// it: the money bonus is for looted money alone.
pub fn raised_unlooted(
  bonus bonus: Bonus,
  currency_type_id currency_type_id: Int,
  amount amount: Int,
) -> Int {
  case currency_type_id == currency.credits_type {
    True -> amount
    False -> raised(bonus, Currency(currency_type_id), amount)
  }
}

/// How long the perk `perk` stays active; `None` for a perk with no spell.
pub fn lasts_ms(
  tables tables: table_store.Tables,
  perk perk: Int,
) -> Option(Int) {
  case given_by(tables, perk) {
    Ok(Raises(lasts_ms:, ..)) | Ok(Calls(Summon(lasts_ms:, ..))) ->
      Some(lasts_ms)
    Error(Nil) -> None
  }
}

/// The creature the perk `perk` calls, if it calls one.
pub fn summon(
  tables tables: table_store.Tables,
  perk perk: Int,
) -> Option(Summon) {
  case given_by(tables, perk) {
    Ok(Calls(summon)) -> Some(summon)
    _ -> None
  }
}

/// Each perk that raises influence, with its percent.
pub fn influence_perks(tables tables: table_store.Tables) -> List(#(Int, Int)) {
  table_store.derived(tables:, key: given_key)
  |> dict.to_list
  |> list.filter_map(fn(entry) {
    case entry {
      #(perk, Raises(gain: Influence, percent:, ..)) -> Ok(#(perk, percent))
      _ -> Error(Nil)
    }
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}
