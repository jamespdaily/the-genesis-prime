//// The client's DailyLoginReward and AccountItem tables as the daily login rule reads them
//// (`genesis_prime/character/daily_login`). Expected values come from these places.
//// - `DailyLoginReward.loginDay` (`DailyLoginReward.loginDay` in the fact file) and the selector
////   `0x1403e0840`: a row counts when its type is 0 and the AccountItem row it names exists.
//// - `AccountItem.flags` (fact `AccountItem.flags`): bit 0 cannot be gifted, bit 1 multiRedeem.
//// - Measured over the client's tables with `tools/table_rows`: 365 rows, loginDay 1 to 365 once
////   each, every type 0; 330 of tier 0 naming a flags-1 AccountItem with no prerequisite; 35 of
////   tier 1 (days 10, 20, to 180, 200, 220, to 360 and 365) naming a flags-3 or flags-2 row,
////   every one multiRedeem.
//// - Days 1 to 5 name AccountItem 180, 612, 607, 184 and 181, in no id order: the rule sorts by
////   loginDay.
//// The real-table checks skip where `GENESIS_NO_CLIENT=1`.

import genesis_prime/character/daily_login.{type Reward, Reward}
import genesis_prime/data/table/account_item
import genesis_prime/data/table/daily_login_reward
import genesis_prime/data/table/id.{AccountItemId}
import gleam/int
import gleam/list
import gleam/set
import support/client_tables
import tools/owned_test
import unitest

/// The whole numbers from `first` to `last`, both included.
fn days(first: Int, last: Int) -> List(Int) {
  int.range(from: first, to: last + 1, with: [], run: fn(so_far, day) {
    [day, ..so_far]
  })
  |> list.reverse
}

/// The milestone days the client's table marks tier 1: every tenth day to 180, days 200 and 220,
/// every tenth day from 230 to 360, and 365 (35 days).
fn milestone_days() -> List(Int) {
  list.flatten([
    days(1, 18) |> list.map(fn(n) { n * 10 }),
    [200, 220],
    days(23, 36) |> list.map(fn(n) { n * 10 }),
    [365],
  ])
}

pub fn daily_login_records_match_the_client_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let rows = daily_login_reward.all(tables)
  assert list.length(rows) == 365 as "the table has 365 rows"
  assert list.map(rows, fn(row) { row.login_day })
    |> list.sort(int.compare)
    == days(1, 365)
    as "loginDay 1 to 365 once each"
  assert list.all(rows, fn(row) { row.daily_login_reward_type_enum == 0 })
    as "every row is type 0"
  let rewards = daily_login.rewards(tables)
  assert list.map(rewards, fn(reward) { reward.login_day }) == days(1, 365)
    as "the rule's rewards run in loginDay order"
  let first_five =
    list.take(rewards, 5)
    |> list.map(fn(reward) { reward.account_item_id })
  assert first_five == [180, 612, 607, 184, 181]
    as "days 1 to 5 name the AccountItem rows the client's table names"
  let held_days =
    list.filter(rewards, fn(reward) { reward.held })
    |> list.map(fn(reward) { reward.login_day })
  assert held_days == milestone_days()
    as "the held days are the 35 milestone days of tier 1"
  let assert Ok(day_10) =
    list.find(rewards, fn(reward) { reward.login_day == 10 })
  assert day_10
    == Reward(login_day: 10, account_item_id: 187, item2_id: 53_695, held: True)
    as "day 10 is AccountItem 187, flags 3, Item2 53695"
  let tier_1 =
    list.filter(rows, fn(row) { row.daily_login_reward_tier_enum == 1 })
    |> list.map(fn(row) { row.login_day })
  assert list.sort(tier_1, int.compare)
    == list.sort(milestone_days(), int.compare)
    as "the tier 1 rows are the milestone days"
}

pub fn every_row_of_the_table_is_classified_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.every_table()
  let rows = daily_login_reward.all(tables)
  let rewards =
    daily_login.classify(rows:, item_of: fn(id) {
      account_item.get(tables:, id: AccountItemId(id))
    })
  assert list.length(rewards) == list.length(rows)
    as "every row names an existing AccountItem row, so every row is counted"
  let named = set.from_list(list.map(rows, fn(row) { row.reward_object_value }))
  assert set.from_list(
      list.map(rewards, fn(reward: Reward) { reward.account_item_id }),
    )
    == named
    as "each reward is the AccountItem row its DailyLoginReward row names"
  list.each(rewards, fn(reward) {
    let assert Ok(item) =
      account_item.get(tables:, id: AccountItemId(reward.account_item_id))
    assert reward.item2_id == item.item2_id
      as {
        "day " <> int.to_string(reward.login_day) <> ": the Item2 is the row's"
      }
    assert reward.held == { int.bitwise_and(item.flags, 2) != 0 }
      as {
        "day "
        <> int.to_string(reward.login_day)
        <> ": held is the multiRedeem bit"
      }
    assert reward.item2_id != 0
      as {
        "day " <> int.to_string(reward.login_day) <> ": the row names an item"
      }
  })
  assert list.count(rewards, fn(reward) { reward.held }) == 35
    as "35 days are multiRedeem"
  assert list.count(rewards, fn(reward) { !reward.held }) == 330
    as "330 days are plain"
}
