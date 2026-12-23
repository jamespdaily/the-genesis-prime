//// Every row of the client's AccountItem table against what a take of it does. Expected values
//// were worked out from the table itself (2,219 rows): 65 rows are refused. 55 rows name an
//// entitlement, of which 7 are a character's (`entitlementScopeEnum` not 2), 2 give character
//// slots (entitlement 12) and 11 a prerequisite of type 270; with the 38 other rows of types 270
//// and 241 that makes 49 rows of an unread prerequisite. Rows 22, 30 and 31 name account
//// currencies 1 to 3, row 5 an instant event, row 170 nothing at all, and rows 62 and 378 an
//// Item2 the client's own table does not hold. Every other row is taken.

import genesis_prime/character/account_inventory.{
  CharacterEntitlement, CharacterSlots, CurrencyNotTakeable, GrantsCurrency,
  GrantsEntitlement, GrantsItem, GrantsNothing, InstantEventNotRun,
  ItemNotInTables, PrerequisiteNotRead,
}
import genesis_prime/character/quest/quest
import genesis_prime/data/table/account_item
import genesis_prime/data/table/entitlement
import genesis_prime/data/table/id.{EntitlementId, Item2Id}
import gleam/int
import gleam/list
import gleam/result
import support/client_tables
import tools/owned_test
import unitest

pub fn every_account_item_row_is_taken_or_listed_as_a_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let measured = account_inventory.measure(tables:)
  let rows = account_item.all(tables)
  assert measured.rows == 2219
  assert list.length(rows) == 2219
  let ids =
    list.append(
      list.map(measured.taken, fn(one) { one.0 }),
      list.map(measured.refused, fn(one) { one.0 }),
    )
  assert list.sort(ids, int.compare)
    == list.map(rows, fn(row) { row.id }) |> list.sort(int.compare)
    as "each row is taken or refused, once"
  assert list.filter(rows, fn(row) {
      row.prerequisite_id != 0
      && result.is_error(quest.loaded_prerequisite(
        tables:,
        prerequisite_id: row.prerequisite_id,
      ))
    })
    == []
    as "every prerequisite a row names loads, so no row listed as taken is refused by all"
  assert list.filter(measured.taken, fn(one) {
      let assert Ok(row) = list.find(rows, fn(row) { row.id == one.0 })
      let given = case one.1 {
        GrantsItem(item2_id: Item2Id(item2_id)) -> #(item2_id, 0, 0, 0, 0)
        GrantsCurrency(account_currency_type_id:, amount:) -> #(
          0,
          account_currency_type_id,
          amount,
          0,
          0,
        )
        GrantsEntitlement(entitlement_id:, count:, max_count:) -> {
          let assert Ok(named) =
            entitlement.get(tables:, id: EntitlementId(entitlement_id))
            as "a taken entitlement has its row"
          assert max_count == named.max_count
          #(0, 0, 0, entitlement_id, count)
        }
      }
      let named = case row.account_currency_enum, row.entitlement_id {
        0, 0 -> #(row.item2_id, 0, 0, 0, 0)
        0, id -> #(row.item2_id, 0, 0, id, row.entitlement_count)
        currency, _ -> #(
          row.item2_id,
          currency,
          row.account_currency_amount,
          0,
          0,
        )
      }
      given != named
    })
    == []
    as "a taken row gives what it names and nothing more"
  assert list.filter(measured.refused, fn(one) {
      one.1 == PrerequisiteNotRead(types: [])
    })
    == []
    as "a row refused for its prerequisite names the types not read"
  let refused_as = fn(kind) {
    list.filter_map(measured.refused, fn(one) {
      case kind(one.1) {
        True -> Ok(one.0)
        False -> Error(Nil)
      }
    })
    |> list.sort(int.compare)
  }
  assert list.length(measured.refused) == 65
  assert list.count(measured.taken, fn(one) {
      case one.1 {
        GrantsEntitlement(..) -> True
        _ -> False
      }
    })
    == 35
    as "55 entitlement rows less the 20 refused"
  assert refused_as(fn(why) { why == CharacterEntitlement })
    == [2, 3, 20, 21, 23, 93, 2584]
  assert refused_as(fn(why) { why == CharacterSlots }) == [32, 133]
  assert list.length(
      refused_as(fn(why) {
        case why {
          PrerequisiteNotRead(..) -> True
          _ -> False
        }
      }),
    )
    == 49
  assert refused_as(fn(why) {
      case why {
        CurrencyNotTakeable(..) -> True
        _ -> False
      }
    })
    == [22, 30, 31]
  assert refused_as(fn(why) { why == InstantEventNotRun }) == [5]
  assert refused_as(fn(why) { why == GrantsNothing }) == [170]
  assert refused_as(fn(why) {
      case why {
        ItemNotInTables(..) -> True
        _ -> False
      }
    })
    == [62, 378]
}
