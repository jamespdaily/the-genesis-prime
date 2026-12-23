//// What a player may give away, over every Item2 row of the client's tables. The expected
//// answer is worked here from the rows' own columns, as the client's two functions read them:
//// - `0x14056a2b0` (CanGiveItemTo): nothing without the Trading reward property, no worn bag
////   and no item whose own flags hold 128; a holder of the same account takes an item bound to
////   the account (Item2.flags 0x40000, or the item's own flag 64); of the rest none that is
////   soulbound, and no crafting material without TradeskillMatTrading. [client]
//// - `0x14056a3f0` (IsSoulbound): a row with bindFlags 8, Item2.flags 64 or 128, an expiry
////   time, or joined type, category and family flags without 128 is soulbound whatever the
////   item's flags; any other item is soulbound while its own flag 1 is set. [client]
//// - `0x1404445d0.proxy`: a proxy row (Item2.flags 0x4000) is read as the row GameFormula 1214
////   names, which binds on pickup, with the joined flags 0x10004. [client]

import genesis_prime/character/item/giving
import genesis_prime/character/item/supply_satchel
import genesis_prime/data/table/id.{Item2CategoryId, Item2FamilyId, Item2TypeId}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/item2_category
import genesis_prime/data/table/item2_family
import genesis_prime/data/table/item2_type
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/reward_property.{ItemAllowances}
import genesis_prime/shared/unit/faction_level
import gleam/int
import gleam/list
import support/client_tables
import tools/owned_test
import unitest

/// Whether the client holds an item of this row soulbound whatever its own flags.
fn always_soulbound(tables: table_store.Tables, row: Item2) -> Bool {
  let assert Ok(type_row) =
    item2_type.get(tables:, id: Item2TypeId(row.item2_type_id))
  let assert Ok(category) =
    item2_category.get(tables:, id: Item2CategoryId(row.item2_category_id))
  let assert Ok(family) =
    item2_family.get(tables:, id: Item2FamilyId(row.item2_family_id))
  let joined =
    int.bitwise_or(type_row.flags, int.bitwise_or(category.flags, family.flags))
  int.bitwise_and(row.flags, 0x4000) != 0
  || int.bitwise_and(row.bind_flags, 8) != 0
  || int.bitwise_and(row.flags, 0xC0) != 0
  || row.expiration_time_minutes > 0
  || int.bitwise_and(joined, 0x80) == 0
}

/// One way of asking: the item's own flags, whether the holder is of the same account and
/// whether the player holds TradeskillMatTrading.
type Asked {
  Asked(item_flags: Int, same_account: Bool, material_trading: Bool)
}

fn asks() -> List(Asked) {
  use item_flags <- list.flat_map([0, 1, 64, 65, 128])
  use same_account <- list.flat_map([False, True])
  use material_trading <- list.map([False, True])
  Asked(item_flags:, same_account:, material_trading:)
}

pub fn what_may_be_given_away_matches_the_clients_test_for_every_item_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_tables")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let rows =
    list.map(item2.all(tables), fn(row) {
      #(row, always_soulbound(tables, row))
    })
  // The rows that can be traded while their own flags bind nothing.
  assert list.length(rows) == 72_106
  assert list.count(rows, fn(row) { !row.1 }) == 30_762

  let wrong =
    list.flat_map(asks(), fn(asked) {
      let allowed =
        ItemAllowances(
          bag_slots: 4,
          bank_bag_slots: 4,
          trading: True,
          material_trading: asked.material_trading,
          realm_bank_slots: 20,
        )
      let holds = fn(bit) { int.bitwise_and(asked.item_flags, bit) != 0 }
      list.filter_map(rows, fn(entry) {
        let #(row, bound) = entry
        let id = item2.id(row)
        let material =
          supply_satchel.material_of(tables:, item2_id: id) != Error(Nil)
        let account_bound =
          int.bitwise_and(row.flags, 0x40000) != 0 || holds(64)
        let expected =
          !holds(128)
          && {
            asked.same_account
            && account_bound
            || !bound
            && !holds(1)
            && { asked.material_trading || !material }
          }
        let answered =
          giving.may_give(
            tables:,
            allowed:,
            item2_id: id,
            item_flags: asked.item_flags,
            worn_bag: False,
            same_account: asked.same_account,
          )
        case answered == Ok(expected) {
          True -> Error(Nil)
          False -> Ok(#(id, asked, expected, answered))
        }
      })
    })
  assert list.take(wrong, 5) == []

  // Without the Trading property nothing is given, nor is a worn bag.
  let assert Ok(#(free, _)) = list.find(rows, fn(row) { !row.1 })
  let allowed =
    ItemAllowances(
      bag_slots: 4,
      bank_bag_slots: 4,
      trading: True,
      material_trading: True,
      realm_bank_slots: 20,
    )
  let answer = fn(allowed, worn_bag) {
    giving.may_give(
      tables:,
      allowed:,
      item2_id: item2.id(free),
      item_flags: 0,
      worn_bag:,
      same_account: True,
    )
  }
  assert answer(allowed, False) == Ok(True)
  assert answer(allowed, True) == Ok(False)
  assert answer(ItemAllowances(..allowed, trading: False), False) == Ok(False)
}

/// The server's own rule, a marked guess (`giving.goods_may_pass`): the client tests no faction.
pub fn goods_pass_only_within_a_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  let exile = faction_level.exile_faction
  let dominion = faction_level.dominion_faction
  list.each(
    [
      #(exile, exile, True),
      #(dominion, dominion, True),
      #(exile, dominion, False),
      #(dominion, exile, False),
    ],
    fn(row) {
      let #(from_faction_id, to_faction_id, passes) = row
      assert giving.goods_may_pass(from_faction_id:, to_faction_id:) == passes
    },
  )
}
