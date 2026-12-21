//// The account currencies a quest turn-in gives: its Quest2Reward rows of type 7.
////
//// ```text
//// given rows ─▶ type 7 ─▶ an AccountCurrencyType row, and the AccountItem row it names? ─┬─ no ─▶ left_out (its number, for the log line)
////                                                                                      └─ yes ─▶ added by currency, first row first
////                                                                                                ─▶ a change of the amount to add, unless it is 0
//// ```
////
//// - A row of type 7 has its AccountCurrencyType id in `objectId` and its amount in
////   `objectAmount` (`Quest2Reward.quest2RewardTypeId`; Dialog.lua 376 to 406 shows it as
////   `eAccountCurrencyType`); the client's native reward builder passes it to Lua unchanged
////   (`0x140665c80`).
//// - The server keeps an account currency the way the client's loader does: only when the
////   currency's AccountCurrencyType row exists and names an AccountItem row in `accountItemId`
////   (`0x1405a7c90.rewards`: the lookup of that AccountItem row fails and the row is
////   skipped). The table has rows 1 to 9 and 11 to 18, so the numbers 0, 10 and 19 and over
////   are left out, and so are 1, 2 and 4, whose `accountItemId` is 0 (AccountItem has no row 0).
//// - A change is the amount to add, not a total: the account's total is shared by every
////   character of the account and the store adds to the one it holds
////   (`add_account_currency.sql`), so the rule reads no held amount. The client's table has
////   no cap column, so no cap is applied.
//// - The rows of one currency are added into one change, the currencies in the order of their
////   first row: the statement takes one change for each currency. No real quest has two such
////   rows; this is the server's marked choice.
//// - A currency whose amount adds up to 0 gives no change.
//// - The change of a rotation essence reward (`rotation_essence_reward`) joins these by the same
////   rule (`joined`): a currency in both is one change of the sum. No real quest has both a
////   type 7 and a type 10 row; this is the server's marked choice.

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/quest/quest_reward_sum
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/account_item
import genesis_prime/data/table/id.{AccountCurrencyTypeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/store/store
import gleam/list
import gleam/result

/// What a turn-in gives in account currencies: the amounts to add, and the AccountCurrencyType
/// numbers of the type 7 rows the server does not keep (the client does not keep them either),
/// in row order.
pub type Rewarded {
  Rewarded(changes: List(store.AccountCurrencyChange), left_out: List(Int))
}

/// The account currencies the rows among `given` add to.
pub fn rewarded(
  tables tables: table_store.Tables,
  given given: List(Quest2Reward),
) -> Rewarded {
  let #(sums, left_out) =
    quest_reward_sum.kept_by_object(
      given:,
      is_kind: fn(reward) {
        quest_reward_kind.is_account_currency(quest_reward_kind.of_row(reward))
      },
      has_row: fn(object_id) {
        account_currency_type.get(tables:, id: AccountCurrencyTypeId(object_id))
        |> result.try(fn(currency) {
          account_item.get(
            tables:,
            id: account_currency_type.account_item_id(currency),
          )
        })
        |> result.is_ok
      },
    )
  Rewarded(changes: changes_of(sums:), left_out:)
}

/// The changes of amounts by currency, each a `#(AccountCurrencyType id, amount)`: one change
/// for each currency whose amount is not 0.
pub fn changes_of(
  sums sums: List(#(Int, Int)),
) -> List(store.AccountCurrencyChange) {
  list.filter_map(sums, fn(sum) {
    case sum.1 {
      0 -> Error(Nil)
      amount ->
        Ok(store.AccountCurrencyChange(account_currency_type_id: sum.0, amount:))
    }
  })
}

/// The changes of `rewarded` with the essence changes `essence` joined: a currency in both
/// has one change of the sum, at the place of its first change, and a change of 0 is dropped.
pub fn joined(
  rewarded rewarded: Rewarded,
  essence essence: List(store.AccountCurrencyChange),
) -> Rewarded {
  let sums =
    list.map(list.append(rewarded.changes, essence), fn(change) {
      #(change.account_currency_type_id, change.amount)
    })
  Rewarded(
    ..rewarded,
    changes: changes_of(sums: quest_reward_sum.by_object(sums)),
  )
}
