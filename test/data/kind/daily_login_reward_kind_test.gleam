//// The decode of a DailyLoginReward type number into one kind
//// (genesis_prime/data/kind/daily_login_reward_kind). Expected value and its source:
//// - `0x1403e0840`: the client's reader takes a row of type 0 as an AccountItem reward and
////   skips every other type.

import genesis_prime/data/kind/daily_login_reward_kind.{AccountItemReward, Other}
import gleam/list
import tools/owned_test

pub fn type_0_is_an_account_item_reward_and_any_other_number_carries_itself_test() -> Nil {
  use <- owned_test.run(10_000)
  assert daily_login_reward_kind.kind_of(number: 0) == AccountItemReward
    as "0x1403e0840: a row of type 0 is an AccountItem reward"
  let others = [1, 2, 3, 99, -1]
  assert list.map(others, fn(number) {
      daily_login_reward_kind.kind_of(number:)
    })
    == list.map(others, fn(number) { Other(number:) })
    as "0x1403e0840: the client skips every other type, so each carries its number"
}
