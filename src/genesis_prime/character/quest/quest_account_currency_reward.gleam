//// The account currencies a quest turn-in gives: its Quest2Reward rows of type 7.
////
//// ```text
//// given rows ─▶ type 7 ─▶ an AccountCurrencyType row? ─┬─ no ─▶ left_out (its number, for the log line)
////                                                      └─ yes ─▶ added by currency, first row first
////                                                                ─▶ a change of the amount to add, unless it is 0
//// ```
////
//// - A row of type 7 has its AccountCurrencyType id in `objectId` and its amount in
////   `objectAmount` (`Quest2Reward.quest2RewardTypeId`; Dialog.lua 376 to 406 shows it as
////   `eAccountCurrencyType`); the client's native reward builder passes it to Lua unchanged
////   (`0x140665c80`).
//// - The server keeps an account currency the client's AccountCurrencyType table has a row
////   for. The table has rows 1 to 9 and 11 to 18, so the numbers 0, 10 and 19 and over are
////   left out.
//// - A change is the amount to add, not a total: the account's total is shared by every
////   character of the account and the store adds to the one it holds
////   (`add_account_currency.sql`), so the rule reads no held amount. The client's table has
////   no cap column, so no cap is applied.
//// - The rows of one currency are added into one change, the currencies in the order of their
////   first row: the statement takes one change for each currency. No real quest has two such
////   rows; this is the server's marked choice.
//// - A currency whose amount adds up to 0 gives no change.

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/quest/quest_reward_sum
import genesis_prime/data/table/account_currency_type
import genesis_prime/data/table/id.{AccountCurrencyTypeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/store/store
import gleam/list
import gleam/result

/// What a turn-in gives in account currencies: the amounts to add, and the AccountCurrencyType
/// numbers of the type 7 rows the server does not keep, in row order.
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
        result.is_ok(account_currency_type.get(
          tables:,
          id: AccountCurrencyTypeId(object_id),
        ))
      },
    )
  Rewarded(
    changes: list.filter_map(sums, fn(sum) {
      case sum.1 {
        0 -> Error(Nil)
        amount ->
          Ok(store.AccountCurrencyChange(
            account_currency_type_id: sum.0,
            amount:,
          ))
      }
    }),
    left_out:,
  )
}

/// The changes of `rewarded` with the essence changes `essence` joined: a currency in both
/// has one change of the sum, and a change of 0 is dropped.
pub fn joined(
  rewarded rewarded: Rewarded,
  essence essence: List(store.AccountCurrencyChange),
) -> Rewarded {
  case essence {
    [] -> rewarded
    [_, ..] -> panic as "the essence is not joined to the account currencies"
  }
}
