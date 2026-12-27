//// Every conversion a spawned creature offers, from the client's tables and the world
//// database's spawn rows. Expected values come from these places.
//// - `Creature2.resourceConversionGroupId`: the client shows the rows of the creature's group
////   that have the type of its first row and a sourceCount and targetCount that are not 0.
//// - ResourceConversion (`table_rows -- ResourceConversion`) over the groups of the creatures
////   `spawn.tsv` places: 29 rows, 21 of type 3 (account currency to reputation), 6 of type 1
////   (item to reputation) and 2 of type 0 (item to item), of which row 60 turns Item2 81325
////   into itself with a targetCount of 0xffffffff, whose meaning is not read.
//// - `ResourceConversion.flags`: the 12 rows 85 to 96 need no creature and exchange one
////   character currency for another.
//// The test needs the client's tables and the world database (`GENESIS_WORLD_DATA`), so it is
//// skipped where either is missing.

import envoy
import genesis_prime/character/item/conversion
import genesis_prime/character/item/conversion_window
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/creature2
import genesis_prime/data/table/currency_type
import genesis_prime/data/table/faction2
import genesis_prime/data/table/id.{
  AccountCurrencyTypeId, Creature2Id, CurrencyTypeId, Faction2Id,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/resource_conversion.{type ResourceConversion}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import support/client_tables
import support/route_world_data
import tools/owned_test
import unitest

/// The conversion groups of the creatures the world database places, each once.
fn spawned_groups(tables tables: table_store.Tables) -> List(Int) {
  route_world_data.lines_of(file: "spawn.tsv")
  |> list.filter_map(fn(fields) {
    let assert [_, _, creature_id, ..] = fields as "a spawn row has its columns"
    use creature <- result.try(creature2.get(
      tables:,
      id: Creature2Id(route_world_data.whole(creature_id)),
    ))
    case creature.resource_conversion_group_id {
      0 -> Error(Nil)
      group_id -> Ok(group_id)
    }
  })
  |> list.unique
}

/// Whether every item, faction and currency the row names has its row in the client's tables.
fn names_rows(
  tables tables: table_store.Tables,
  exchange exchange: conversion.Exchange,
) -> Bool {
  let item = fn(id) { result.is_ok(item2.get(tables:, id:)) }
  let account = fn(id) {
    result.is_ok(account_currency_type.get(
      tables:,
      id: AccountCurrencyTypeId(id),
    ))
  }
  let character = fn(id) {
    result.is_ok(currency_type.get(tables:, id: CurrencyTypeId(id)))
  }
  let source = case exchange.source {
    conversion.BagItem(item2_id:) -> item(item2_id)
    conversion.AccountCurrency(account_currency_type_id:) ->
      account(account_currency_type_id)
    conversion.CharacterCurrency(currency_type_id:) ->
      character(currency_type_id)
  }
  let target = case exchange.target {
    conversion.Item(item2_id:) -> item(item2_id)
    conversion.Reputation(faction2_id:) ->
      result.is_ok(faction2.get(tables:, id: Faction2Id(faction2_id)))
    conversion.Currency(currency_type_id:) -> character(currency_type_id)
  }
  let surcharge = case exchange.surcharge {
    None -> True
    Some(surcharge) -> account(surcharge.account_currency_type_id)
  }
  source && target && surcharge
}

/// The rows of `rows` the server serves, each with what a turn takes and gives.
fn served(
  rows rows: List(ResourceConversion),
) -> List(#(Int, conversion.Exchange)) {
  list.filter_map(rows, fn(row) {
    conversion.exchange(row:)
    |> result.map(fn(exchange) { #(row.id, exchange) })
  })
}

pub fn every_offered_conversion_has_its_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- unitest.guard(client_tables.present())
  use <- unitest.guard(envoy.get("GENESIS_WORLD_DATA") != Error(Nil))
  let tables = client_tables.shared()
  let offered =
    spawned_groups(tables:)
    |> list.flat_map(fn(group_id) {
      conversion_window.offered(tables:, group_id:)
    })
    |> list.unique
    |> list.sort(fn(a, b) { int.compare(a.id, b.id) })
  assert list.length(offered) == 29 as "the rows offered at spawned creatures"
  let at_creatures = served(rows: offered)
  assert list.length(at_creatures) == 28
  assert list.filter(offered, fn(row) {
      result.is_error(conversion.exchange(row:))
    })
    |> list.map(fn(row) { row.id })
    == [60]
    as "only the row that turns an item into itself is not served"
  let types =
    list.filter(offered, fn(row) { row.id != 60 })
    |> list.map(fn(row) { row.resource_conversion_type_enum })
  assert list.map([0, 1, 3], fn(type_enum) {
      list.count(types, fn(one) { one == type_enum })
    })
    == [1, 6, 21]
  let free =
    resource_conversion.all(tables)
    |> list.filter(fn(row) { int.bitwise_and(row.flags, 1) != 0 })
  assert list.map(free, fn(row) { row.id })
    == int.range(from: 85, to: 97, with: [], run: list.prepend) |> list.reverse
  // What `conversion.gaps` calls the rows no player reaches: neither offered nor free.
  assert resource_conversion.all(tables)
    |> list.filter(fn(row) {
      !list.contains(offered, row) && !list.contains(free, row)
    })
    |> list.length
    == 49
    as "the rows of no spawned creature's group that need a creature"
  let without_a_creature = served(rows: free)
  assert list.length(without_a_creature) == 12
  assert list.all(without_a_creature, fn(one) { { one.1 }.needs_no_window })
  assert list.all(at_creatures, fn(one) { !{ one.1 }.needs_no_window })
  list.each(list.append(at_creatures, without_a_creature), fn(one) {
    assert names_rows(tables:, exchange: one.1)
      as { "conversion " <> int.to_string(one.0) <> " names rows that exist" }
  })
}
