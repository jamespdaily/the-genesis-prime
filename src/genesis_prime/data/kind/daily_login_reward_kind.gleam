//// The kind of a DailyLoginReward row's type number, decoded once: the one place the server
//// names the numbers of the client's `DailyLoginRewardTypeEnum`. A rule that sorts the rows
//// matches on `Kind`.
////
//// ```text
//// DailyLoginReward.dailyLoginRewardTypeEnum -> kind_of -> Kind -> a rule's case
//// ```
////
//// - Type 0 names an AccountItem row in `rewardObjectValue`; the client's reader of the rows
////   skips any other type (`0x1403e0840`).
//// - This module imports nothing, so any game module can name a kind.

/// What a rule reads a DailyLoginReward row's type number as.
pub type Kind {
  /// Type 0: the reward is an AccountItem row (`0x1403e0840`).
  AccountItemReward
  /// Any other number: the client's reader skips the row (`0x1403e0840`).
  Other(number: Int)
}

/// The kind of a DailyLoginReward row's type number (`0x1403e0840`).
pub fn kind_of(number number: Int) -> Kind {
  case number {
    0 -> AccountItemReward
    other -> Other(number: other)
  }
}
