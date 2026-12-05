//// The account currencies a quest turn-in gives: its Quest2Reward rows of type 7.

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/store/store
import gleam/list

/// What a turn-in gives in account currencies: the amounts to add, and the AccountCurrencyType
/// numbers of the type 7 rows the server does not keep, in row order.
pub type Rewarded {
  Rewarded(changes: List(store.AccountCurrencyChange), left_out: List(Int))
}

/// The account currencies the rows among `given` add to.
pub fn rewarded(
  tables _tables: table_store.Tables,
  given given: List(Quest2Reward),
) -> Rewarded {
  case
    list.any(given, fn(reward) {
      quest_reward_kind.is_account_currency(quest_reward_kind.of_row(reward))
    })
  {
    False -> Rewarded(changes: [], left_out: [])
    True -> panic as "the account currency reward is not built"
  }
}
