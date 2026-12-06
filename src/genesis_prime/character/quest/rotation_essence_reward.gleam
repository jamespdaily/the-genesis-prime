//// The rotation essence a quest turn-in gives: its Quest2Reward rows of type 10.

import genesis_prime/character/quest/quest_reward_kind
import genesis_prime/character/reward/rotation.{type Rotation}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2_reward.{type Quest2Reward}
import genesis_prime/platform/store/store
import gleam/list

/// What a turn-in gives in rotation essence: the account change to add, and the
/// Quest2Reward ids of the type 10 rows that give nothing because no essence is open to the
/// character's level.
pub type Rewarded {
  Rewarded(changes: List(store.AccountCurrencyChange), left_out: List(Int))
}

/// The essences open to a character of `level`, in ascending AccountCurrencyType id; an error
/// when none is.
pub fn pool(
  tables _tables: table_store.Tables,
  level _level: Int,
) -> Result(Rotation, Nil) {
  panic as "the rotation essence pool is not built"
}

/// The essence the day's reset picks from the pool of `level`; an error when the pool is
/// empty.
pub fn picked(
  tables _tables: table_store.Tables,
  level _level: Int,
  reset_time _reset_time: Int,
) -> Result(Int, Nil) {
  panic as "the rotation essence pick is not built"
}

/// The account change the type 10 rows among `given` add: each row's amount of the picked
/// essence.
pub fn rewarded(
  tables _tables: table_store.Tables,
  given given: List(Quest2Reward),
  level _level: Int,
  reset_time _reset_time: Int,
) -> Rewarded {
  case
    list.any(given, fn(reward) {
      quest_reward_kind.is_rotation_essence(quest_reward_kind.of_row(reward))
    })
  {
    False -> Rewarded(changes: [], left_out: [])
    True -> panic as "the rotation essence reward is not built"
  }
}
