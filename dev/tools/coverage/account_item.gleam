//// What a take of each AccountItem row does: how many give an item or a currency and, for the
//// rest, why the server refuses them. The measure asks the rule of the take
//// (`account_inventory.grant_of`), so it cannot disagree with it.

import genesis_prime/character/account_inventory
import genesis_prime/data/table/loader/store
import gleam/dict
import gleam/int
import gleam/list
import gleam/string

/// The measure over the loaded tables, as the lines the coverage measure prints.
pub fn report(tables tables: store.Tables) -> String {
  let measured = account_inventory.measure(tables:)
  let items =
    list.count(measured.taken, fn(one) {
      case one.1 {
        account_inventory.GrantsItem(..) -> True
        account_inventory.GrantsCurrency(..)
        | account_inventory.GrantsEntitlement(..) -> False
      }
    })
  let entitlements =
    list.count(measured.taken, fn(one) {
      case one.1 {
        account_inventory.GrantsEntitlement(..) -> True
        account_inventory.GrantsItem(..)
        | account_inventory.GrantsCurrency(..) -> False
      }
    })
  let refused =
    measured.refused
    |> list.group(fn(one) { account_inventory.describe(why: one.1) })
    |> dict.to_list
    |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
    |> list.map(fn(line) {
      "- refused, "
      <> line.0
      <> ": "
      <> int.to_string(list.length(line.1))
      <> " rows, "
      <> {
        list.map(line.1, fn(one) { one.0 })
        |> list.sort(int.compare)
        |> list.map(int.to_string)
        |> string.join(", ")
      }
    })
  string.join(
    [
      "Account items by what a take does (AccountItem rows: "
        <> int.to_string(measured.rows)
        <> "):",
      "- gives an item: " <> int.to_string(items),
      "- gives an account currency: "
        <> int.to_string(list.length(measured.taken) - items - entitlements),
      "- gives an account entitlement: " <> int.to_string(entitlements),
      ..refused
    ],
    "\n",
  )
}
