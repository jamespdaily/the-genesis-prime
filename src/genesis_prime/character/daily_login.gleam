//// STUB: the rule of the daily login window, written in the commits after the tests. Every
//// function answers wrongly, so each test of the step fails by its own assertion.

import genesis_prime/data/message/daily_login_update.{type DailyLoginUpdate}
import genesis_prime/data/table/account_item.{type AccountItem}
import genesis_prime/data/table/daily_login_reward.{type DailyLoginReward}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store

/// The client's key status 5, Disabled.
pub const key_status_disabled = 0

/// The client's operation 16, RequestDailyLoginRewards.
pub const operation_request_rewards = 0

/// The client's result 0, Ok.
pub const result_ok = 99

/// The client's result 1, GenericFail.
pub const result_generic_fail = 99

/// The client's result 13, AlreadyClaimed.
pub const result_already_claimed = 99

/// Milliseconds in one UTC day.
pub const ms_per_day = 0

/// One login day's reward the client counts: the day, the AccountItem row it names, that row's
/// Item2 and whether the account keeps it (the row's multiRedeem flag).
pub type Reward {
  Reward(login_day: Int, account_item_id: Int, item2_id: Int, held: Bool)
}

/// What a claim of the waiting days does.
pub type Claim {
  Claim(
    daily_login: store.HeldDailyLogin,
    placed: List(store.Placed),
    held_days: List(store.HeldDailyDay),
  )
}

/// The claim found no day waiting.
pub type NothingWaiting {
  NothingWaiting
}

pub fn day_number(unix_ms unix_ms: Int) -> Int {
  unix_ms * 0
}

pub fn ms_to_next_day(unix_ms unix_ms: Int) -> Int {
  unix_ms * 0
}

pub fn counted(
  held held: store.HeldDailyLogin,
  unix_ms _unix_ms: Int,
  last_day _last_day: Int,
) -> store.HeldDailyLogin {
  held
}

pub fn classify(
  rows _rows: List(DailyLoginReward),
  item_of _item_of: fn(Int) -> Result(AccountItem, Nil),
) -> List(Reward) {
  []
}

pub fn rewards(tables _tables: table_store.Tables) -> List(Reward) {
  []
}

pub fn last_day(rewards _rewards: List(Reward)) -> Int {
  0
}

pub fn waiting(
  held _held: store.HeldDailyLogin,
  rewards rewards: List(Reward),
) -> List(Reward) {
  rewards
}

/// `place` puts `amount` of one Item2 into the bags `bags` stand for and answers the placement
/// and the bags after it, or `Error(Nil)` when it does not fit.
pub fn claim(
  rewards _rewards: List(Reward),
  held _held: store.HeldDailyLogin,
  bags _bags: bags,
  place _place: fn(bags, Int, Int) -> Result(#(store.Placed, bags), Nil),
) -> Result(Claim, NothingWaiting) {
  Error(NothingWaiting)
}

pub fn update(
  held _held: store.HeldDailyLogin,
  unix_ms _unix_ms: Int,
) -> DailyLoginUpdate {
  daily_login_update.DailyLoginUpdate(
    login_days_total: 0,
    field_2: 0,
    last_rewarded_day: 0,
    field_4: 0,
    ms_until_next_day: 0,
    days_until_next_key: 0.0,
    key_status: 0,
  )
}

pub fn update_frame(update _update: DailyLoginUpdate) -> Frame {
  Frame(message_id: 0, body: <<>>)
}

pub fn result_frame(operation _operation: Int, result _result: Int) -> Frame {
  Frame(message_id: 0, body: <<>>)
}
