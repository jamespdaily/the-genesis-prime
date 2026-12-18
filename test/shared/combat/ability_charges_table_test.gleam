//// The charge data of the client's whole Spell4 table, read by the rule
//// (`genesis_prime/shared/combat/ability_charges`). Expected values come from these
//// places:
//// - `0x1405693b0` RegisterSpellCharges: a row has charge data when any of
////   abilityChargeCount, abilityRechargeTime and abilityRechargeCount (Spell4 offsets
////   188, 192 and 196) is not 0; the most is the first of them, so a row with a time
////   or a count and no charge count loads with most 0, and `AbilityUsesCharges`
////   (0x1405a7020) is false for it.
//// - The measure (`table_rows -- Spell4`, 66 591 rows): 190 rows have a charge column,
////   142 of them a charge count above 0 and 48 none. Of the 142, (count, recharge
////   count) is (2, 1) for 65, (2, 2) for 44, (3, 1) for 14, (3, 2) for 5, (3, 3) for
////   12, (6, 1) for row 46869 and (10, 0) for row 74774, which has no recharge time
////   either. 14 Spell4Base ids have charge data in rows of different counts by tier, and 6
////   of them have a count above 0 in two tiers.
//// - The server's choice (marked guess): a tier change keeps the number held and caps it
////   at the new most.
//// - The client fills a book entry to the most of the tier-1 row at the add
////   (`AddAbilityBookEntry` 0x1403ba550) and reads the row of the tier held for its press
////   gate (`GetSpellIdForTier` 0x1403bad30, `AbilityUsesCharges` 0x1405a7020), so the count
////   it holds is the tier-1 row's. 12 bases have no charge data in the tier-1 row (most 0
////   or no row data) and a most above 0 in a later one (`table_rows -- Spell4
////   spell4BaseIdBaseSpell=<base>`): a player who holds a later tier holds 0 and is refused,
////   so the server tells it the most of the tier held (`cast.charges_told`).

import genesis_prime/data/message/ability_charges as charges_message
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/data/table/spell4.{type Spell4}
import genesis_prime/shared/combat/ability_charges.{Charges}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import support/client_tables
import tools/owned_test
import unit/cast/cast_support
import unitest

fn loaded(row row: Spell4) -> Option(ability_charges.Charges) {
  ability_charges.of_row(row:)
}

pub fn every_row_with_a_charge_column_loads_into_the_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let rows = spell4.all(client_tables.shared())
  let with_data =
    list.filter(rows, fn(row) {
      row.ability_charge_count != 0
      || row.ability_recharge_time != 0
      || row.ability_recharge_count != 0
    })
  assert list.length(with_data) == 190
    as "190 rows have a charge column (all three offsets, 0x1405693b0)"
  assert list.all(with_data, fn(row) { option.is_some(loaded(row:)) })
    as "each of them loads: the loader's condition is any column"
  let without = list.filter(rows, fn(row) { !list.contains(with_data, row) })
  assert list.all(without, fn(row) { loaded(row:) == None })
    as "a row with all three columns 0 has no charge data"
  assert list.all(with_data, fn(row) {
    loaded(row:)
    == Some(Charges(
      most: row.ability_charge_count,
      recharge_ms: row.ability_recharge_time,
      recharge_count: row.ability_recharge_count,
    ))
  })
    as "the most is the charge count, the step the recharge time and what a step gives the recharge count"
  let using = list.filter(with_data, fn(row) { row.ability_charge_count > 0 })
  assert list.length(using) == 142 as "142 rows use charges"
  assert list.length(with_data) - list.length(using) == 48
    as "the other 48 load with most 0 and use none"
  let without_recharge_count =
    list.filter(using, fn(row) { row.ability_recharge_count == 0 })
  assert list.map(without_recharge_count, fn(row) { row.id }) == [74_774]
    as "row 74774 is the one row that uses charges and gives none back"
  let assert [row] = without_recharge_count
  assert loaded(row:)
    == Some(Charges(most: 10, recharge_ms: 0, recharge_count: 0))
}

pub fn a_tier_change_keeps_held_capped_at_the_new_most_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let rows = spell4.all(client_tables.shared())
  let by_base =
    list.fold(rows, dict.new(), fn(by_base, row) {
      case loaded(row:) {
        Some(charges) ->
          dict.upsert(by_base, row.spell4_base_id_base_spell, fn(held) {
            list.append(option.unwrap(held, []), [charges])
          })
        None -> by_base
      }
    })
  // The rows of a base with no charge columns have none to compare with, so the
  // bases whose count differs by tier are read from the rows that load.
  let differing =
    dict.filter(by_base, fn(_, tiers) {
      list.length(list.unique(list.map(tiers, fn(charges) { charges.most })))
      > 1
    })
  assert dict.size(differing) == 14
    as "14 bases have charge data in several tiers with different counts (counted over the rows that load; the 6 whose counts above 0 differ are among them)"
  let positive_both =
    dict.filter(differing, fn(_, tiers) {
      list.length(
        list.unique(
          list.filter_map(tiers, fn(charges) {
            case charges.most > 0 {
              True -> Ok(charges.most)
              False -> Error(Nil)
            }
          }),
        ),
      )
      > 1
    })
  assert dict.size(positive_both) == 6
    as "6 bases hold a count above 0 in two tiers with different counts"
  list.each(dict.to_list(differing), fn(entry) {
    let #(base, tiers) = entry
    let base = Spell4BaseId(base)
    list.each(tiers, fn(from) {
      list.each(tiers, fn(to) {
        // The player holds one charge fewer than the old most, the ability held at its
        // old tier, then plays the new tier.
        let book = case from.most > 0 {
          True ->
            ability_charges.spend(
              book: ability_charges.new(),
              base:,
              charges: from,
            ).0
          False -> ability_charges.new()
        }
        let before = ability_charges.held(book:, base:, charges: from)
        let after = ability_charges.held(book:, base:, charges: to)
        // A tier whose most is 0 spends nothing, so the book holds nothing of the base and
        // the tier played next starts full.
        let expected = case from.most > 0 {
          True -> int.min(before, to.most)
          False -> to.most
        }
        assert after == expected
          as "the number held stays and is capped at the new tier's most"
        assert after <= to.most
      })
    })
  })
}

/// What a player is told at an entry for the base, at the tier it holds: the rule's
/// `charges_told` through a caster whose rows are the real tables' rows of that tier.
fn told_at(base base: Int, tier tier: Int) -> List(#(Int, Int)) {
  let tables = client_tables.shared()
  let caster =
    cast_state.Caster(
      ..cast_support.caster(),
      book: [Spell4BaseId(base)],
      charges_of: fn(held) {
        ability_charges.at_tier(tables:, base: held, tier:)
      },
    )
  let #(_, effects) = cast.charges_told(cast: cast_state.new(), caster:)
  cast_support.frames_of(message_id: charges_message.message_id, effects:)
  |> list.map(fn(frame) {
    let assert Ok(charges_message.AbilityCharges(spell4_base_id:, charges:)) =
      charges_message.decode(frame.body)
    #(spell4_base_id, charges)
  })
}

/// The tiers a player holds an ability at.
const tiers = [1, 2, 3, 4, 5, 6, 7, 8, 9]

/// The 12 bases whose tier-1 row gives the client no count and a later tier gives a most of
/// 2: (base, the first tier of 1 to 9 with a most above 0). Base 25465's only charged row
/// is tierIndex 10, which the tiers (1 to 9) never reach: it is listed with tier 0.
const stuck = [
  #(18_363, 5),
  #(20_325, 9),
  #(21_806, 5),
  #(22_861, 5),
  #(23_268, 9),
  #(23_608, 9),
  #(23_955, 9),
  #(23_984, 9),
  #(25_465, 0),
  #(25_680, 9),
  #(26_865, 9),
  #(28_614, 5),
]

pub fn a_player_holding_a_later_tier_of_a_stuck_base_is_told_the_most_of_that_tier_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  assert ability_charges.at_tier(tables:, base: Spell4BaseId(21_806), tier: 4)
    == None
    as "Tremor (base 21806), tiers 1 to 4: no charge data (0, 0, 0)"
  assert ability_charges.at_tier(tables:, base: Spell4BaseId(21_806), tier: 5)
    == Some(Charges(most: 2, recharge_ms: 7500, recharge_count: 1))
    as "tiers 5 to 9: (2, 7500, 1)"
  list.each(stuck, fn(entry) {
    let #(base, first) = entry
    list.each(tiers, fn(tier) {
      let told = told_at(base:, tier:)
      let expected = case first != 0 && tier >= first {
        True -> [#(base, 2)]
        False -> []
      }
      assert told == expected
        as "the client holds 0 from the tier-1 fill, so a tier with a most above 0 is told it, and a tier with none tells nothing"
    })
  })
}

/// The 6 bases whose count is above 0 in two tiers: (base, the first tier of the second
/// count, which is 3).
const two_then_three = [
  #(16_336, 5),
  #(20_492, 5),
  #(23_274, 5),
  #(23_908, 9),
  #(28_756, 9),
  #(31_976, 9),
]

pub fn a_player_holding_a_higher_tier_of_a_base_that_goes_from_2_to_3_is_told_3_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each(two_then_three, fn(entry) {
    let #(base, first) = entry
    list.each(tiers, fn(tier) {
      let expected = case tier >= first {
        True -> 3
        False -> 2
      }
      assert told_at(base:, tier:) == [#(base, expected)]
        as "the most of the row at the tier held"
    })
  })
}
