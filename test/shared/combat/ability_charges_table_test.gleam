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

import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/data/table/spell4.{type Spell4}
import genesis_prime/shared/combat/ability_charges.{Charges}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import support/client_tables
import tools/owned_test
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
