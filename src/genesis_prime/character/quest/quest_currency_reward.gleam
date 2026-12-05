//// The currencies besides credits a quest turn-in gives: its Quest2Reward rows of type 3 whose
//// object is a currency but credits. The credits are the turn-in's own
//// (`genesis_prime/character/quest/quest_turn_in`).
////
//// ```text
//// given rows ─▶ type 3, not credits ─▶ a CurrencyType row? ─┬─ no ─▶ left_out (its number, for the log line)
////                                                            └─ yes ─▶ added by currency, first row first
////                                                                      ─▶ held + amount, stopped at the cap
////                                                                      ─▶ a change, unless the total is the same
//// ```
////
//// - A row of type 3 has its currency type in `objectId` and its amount in `objectAmount`
////   (`Quest2Reward.quest2RewardTypeId`, Dialog.lua 376 to 406); the client's native reward
////   builder passes it to Lua unchanged (`0x140665c80`).
//// - The server keeps a currency the client's CurrencyType table has a row for. The table
////   has rows 1 to 7 and 9 to 14, so the numbers 0, 8 and 15 and over are left out
////   (`opcode.0x919.credits`: the client keeps types 1 to 14 and logs and drops the rest).
//// - A total stops at the currency's cap (`currency.cap`), because the client does not clamp
////   a total (`opcode.0x919.credits`). A change is the held amount and the total after, so the
////   store's fence can refuse a save over an amount the rule did not read, and the gain the
////   client prints is the total after minus the held amount.
//// - The rows of one currency are added into one change, the currencies in the order of their
////   first row: the client reads an absolute total, so one total for each currency is what it
////   needs. No real quest has two such rows; this is the server's marked choice.
//// - A currency whose total does not change (held at the cap, or a row of 0) gives no change,
////   so the turn-in sends it no frame.

import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/quest/quest_reward_sum
import genesis_prime/data/table/currency_type
import genesis_prime/data/table/id.{CurrencyTypeId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/store/store
import gleam/list
import gleam/result

/// What a turn-in gives in other currencies: the changes, and the currency numbers of the
/// type 3 rows the server does not keep, in row order.
pub type Rewarded {
  Rewarded(changes: List(store.CurrencyChange), left_out: List(Int))
}

/// The other currencies the rows among `given` give a character holding `held`.
pub fn rewarded(
  tables tables: table_store.Tables,
  given given: List(Quest2Reward),
  held held: Currencies,
) -> Rewarded {
  let #(kept, left_out) =
    list.filter(given, fn(reward) {
      quest_reward_kind.is_other_currency(quest_reward_kind.of_row(reward))
    })
    |> list.partition(fn(reward) {
      result.is_ok(currency_type.get(
        tables:,
        id: CurrencyTypeId(reward.object_id),
      ))
    })
  Rewarded(
    changes: list.map(kept, fn(reward) {
      #(reward.object_id, reward.object_amount)
    })
      |> quest_reward_sum.by_object
      |> list.filter_map(fn(sum) {
        let held_amount =
          currency.held(currencies: held, currency_type_id: sum.0)
        let after =
          currency.added(
            held: held_amount,
            paid: sum.1,
            cap: currency.cap(tables:, currency_type_id: sum.0),
          )
        case after == held_amount {
          True -> Error(Nil)
          False ->
            Ok(store.CurrencyChange(
              currency_type_id: sum.0,
              held: held_amount,
              after:,
            ))
        }
      }),
    left_out: list.map(left_out, fn(reward) { reward.object_id }),
  )
}
