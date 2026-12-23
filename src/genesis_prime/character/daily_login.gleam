//// The rule of the daily login window: which login days an account has counted, which days wait
//// for a claim, where each claimed day goes and the frames the client's window reads.
////
//// What the client does, from its code (the facts are in `client-facts.toml`):
//// - Its day timer adds 1 to the login day total and to the second day count and re-arms for
////   86,400,000 ms (`0x140006890`, `0x140005540`).
//// - A reward is a DailyLoginReward row of type 0 whose AccountItem row exists (`0x1403e0840`);
////   the days it offers are those after the last rewarded day up to the total (`0x1400070f0`).
//// - 0x96E holds five words, the key float and the 3-bit key status, whose value 5 is Disabled
////   (`ui_key_status`); 0x970 answers an operation with a result.
////
//// Marked guesses, Jim's decisions of 2026-12-13: a login day starts at UTC midnight, a plain day
//// puts its one item in the bags, a milestone day (AccountItem.flags bit 1, multiRedeem) stays in
//// the account's inventory, and so does a plain day whose item does not fit the bags. The second
//// day count (field 2 of 0x96E) is the streak of consecutive UTC days. The prerequisite of an
//// AccountItem row is not checked.

import genesis_prime/character/item/item_placement
import genesis_prime/data/gap
import genesis_prime/data/kind/daily_login_reward_kind.{AccountItemReward}
import genesis_prime/data/message/account_operation_result.{
  AccountOperationResult,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/daily_login_update.{type DailyLoginUpdate}
import genesis_prime/data/table/account_item.{type AccountItem}
import genesis_prime/data/table/daily_login_reward.{type DailyLoginReward}
import genesis_prime/data/table/id.{AccountItemId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_frame
import gleam/int
import gleam/list
import gleam/result

/// The client's key status 5, Disabled: the premium lockbox key is a later step, and the client
/// never asks for a key while it reads this.
pub const key_status_disabled = 5

/// The client's operation 16, RequestDailyLoginRewards.
pub const operation_request_rewards = 16

/// The client's result 0, Ok.
pub const result_ok = 0

/// The client's result 1, GenericFail.
pub const result_generic_fail = 1

/// The client's result 13, AlreadyClaimed.
pub const result_already_claimed = 13

/// Milliseconds in one UTC day.
pub const ms_per_day = 86_400_000

/// The AccountItem flag bit the client names multiRedeem (`AccountItem.flags.multiRedeem`).
const multi_redeem_bit = 2

/// One login day's reward the client counts: the day, the AccountItem row it names, that row's
/// Item2 and whether the account keeps it (the row's multiRedeem flag).
pub type Reward {
  Reward(login_day: Int, account_item_id: Int, item2_id: Int, held: Bool)
}

/// What a claim of the waiting days does: the account's row after it, the stacks the bags take,
/// the days the account keeps and, among those, the days whose item the tables do not read.
pub type Claim {
  Claim(
    daily_login: store.HeldDailyLogin,
    placed: List(store.Placed),
    held_days: List(store.HeldDailyDay),
    unread: List(UnreadDay),
  )
}

/// A plain day whose reward item the tables do not read, so it is kept for the account; `text`
/// says why it is not read.
pub type UnreadDay {
  UnreadDay(login_day: Int, item2_id: Int, text: String)
}

/// The claim found no day waiting.
pub type NothingWaiting {
  NothingWaiting
}

/// The number of whole UTC days since 1970-01-01 that `unix_ms` is in.
pub fn day_number(unix_ms unix_ms: Int) -> Int {
  unix_ms / ms_per_day
}

/// The milliseconds from `unix_ms` to the next UTC midnight.
pub fn ms_to_next_day(unix_ms unix_ms: Int) -> Int {
  ms_per_day - unix_ms % ms_per_day
}

/// The account's row after a sitting at `unix_ms`: the first sitting of a UTC day adds one login
/// day (to the last day row at most) and the streak grows when the day before was counted too,
/// else starts again at 1. A second sitting of the day, or one on an earlier day than the last
/// counted, changes nothing. What was claimed stays.
pub fn counted(
  held held: store.HeldDailyLogin,
  unix_ms unix_ms: Int,
  last_day last_day: Int,
) -> store.HeldDailyLogin {
  let today = day_number(unix_ms:)
  case held.last_login_day >= today {
    True -> held
    False ->
      store.HeldDailyLogin(
        ..held,
        login_days: int.min(
          held.login_days + 1,
          int.max(last_day, held.login_days),
        ),
        streak: case held.last_login_day == today - 1 {
          True -> held.streak + 1
          False -> 1
        },
        last_login_day: today,
      )
  }
}

/// Whether an entry of the row stays in the account inventory after a take.
pub fn is_multi_claim(row row: AccountItem) -> Bool {
  int.bitwise_and(row.flags, multi_redeem_bit) != 0
}

/// The rewards the client counts, by login day: a row of type 0 whose AccountItem row `item_of`
/// finds (`0x1403e0840` skips any other).
pub fn classify(
  rows rows: List(DailyLoginReward),
  item_of item_of: fn(Int) -> Result(AccountItem, Nil),
) -> List(Reward) {
  rows
  |> list.filter(fn(row) {
    daily_login_reward_kind.kind_of(number: row.daily_login_reward_type_enum)
    == AccountItemReward
  })
  |> list.filter_map(fn(row) {
    use item <- result.map(item_of(row.reward_object_value))
    Reward(
      login_day: row.login_day,
      account_item_id: item.id,
      item2_id: item.item2_id,
      held: is_multi_claim(row: item),
    )
  })
  |> list.sort(fn(a, b) { int.compare(a.login_day, b.login_day) })
}

/// The rewards of the loaded tables.
pub fn rewards(tables tables: table_store.Tables) -> List(Reward) {
  classify(rows: daily_login_reward.all(tables), item_of: fn(id) {
    account_item.get(tables:, id: AccountItemId(id))
  })
}

/// The last login day that has a reward, 0 when there is none.
pub fn last_day(rewards rewards: List(Reward)) -> Int {
  list.fold(rewards, 0, fn(last, reward) { int.max(last, reward.login_day) })
}

/// The rewards of the days after the last claimed one up to the days counted, in day order.
pub fn waiting(
  held held: store.HeldDailyLogin,
  rewards rewards: List(Reward),
) -> List(Reward) {
  list.filter(rewards, fn(reward) {
    reward.login_day > held.claimed_through
    && reward.login_day <= held.login_days
  })
}

/// The claim of every waiting day. `place` puts `amount` of one Item2 into the bags `bags` stand
/// for and answers the placement and the bags after it, or why it does not place.
/// A plain day whose item is placed goes to the bags; a milestone day, and a plain day whose item
/// does not fit or is not read, stay with the account, the unread ones listed in `unread`.
/// Claimed through moves to the days counted either way.
pub fn claim(
  rewards rewards: List(Reward),
  held held: store.HeldDailyLogin,
  bags bags: bags,
  place place: fn(bags, Int, Int) ->
    Result(#(store.Placed, bags), item_placement.Failure),
) -> Result(Claim, NothingWaiting) {
  case waiting(held:, rewards:) {
    [] -> Error(NothingWaiting)
    days -> {
      let so_far =
        list.fold(
          days,
          Claiming(placed: [], kept: [], unread: [], bags:),
          fn(so_far, reward) { claim_day(reward:, so_far:, place:) },
        )
      Ok(Claim(
        daily_login: store.HeldDailyLogin(
          ..held,
          claimed_through: held.login_days,
        ),
        placed: list.reverse(so_far.placed),
        held_days: list.reverse(so_far.kept),
        unread: list.reverse(so_far.unread),
      ))
    }
  }
}

/// A claim part way through its days: the placements (one for each Item2), kept days and unread
/// days (newest first) and the bags after them.
type Claiming(bags) {
  Claiming(
    placed: List(store.Placed),
    kept: List(store.HeldDailyDay),
    unread: List(UnreadDay),
    bags: bags,
  )
}

/// One waiting day added to a claim: a plain day whose item fits goes to the bags, any other
/// stays with the account.
fn claim_day(
  reward reward: Reward,
  so_far so_far: Claiming(bags),
  place place: fn(bags, Int, Int) ->
    Result(#(store.Placed, bags), item_placement.Failure),
) -> Claiming(bags) {
  let placement = case reward.held {
    True -> Error(item_placement.NoRoom)
    False -> place(so_far.bags, reward.item2_id, 1)
  }
  case placement {
    Ok(#(one, bags)) ->
      Claiming(..so_far, placed: joined(placed: so_far.placed, one:), bags:)
    Error(failure) ->
      Claiming(
        ..so_far,
        kept: [
          store.HeldDailyDay(
            login_day: reward.login_day,
            account_item_id: reward.account_item_id,
          ),
          ..so_far.kept
        ],
        unread: case failure {
          item_placement.Unread(text:) if !reward.held -> [
            UnreadDay(
              login_day: reward.login_day,
              item2_id: reward.item2_id,
              text:,
            ),
            ..so_far.unread
          ]
          item_placement.Unread(..) | item_placement.NoRoom -> so_far.unread
        },
      )
  }
}

/// The placements with `one` added to the entry of its Item2, so the save names each stack once.
fn joined(
  placed placed: List(store.Placed),
  one one: store.Placed,
) -> List(store.Placed) {
  case list.any(placed, fn(other) { other.item2_id == one.item2_id }) {
    False -> [one, ..placed]
    True ->
      list.map(placed, fn(other) {
        case other.item2_id == one.item2_id {
          False -> other
          True -> {
            let grown = list.fold(one.grow, other, with_growth)
            store.Placed(..grown, make: list.append(grown.make, one.make))
          }
        }
      })
  }
}

/// The entry after a later day grows a stack of its Item2. Guid 0 is a stack the claim is still
/// to make, the one that held that count, so its new count rises. A held stack keeps the count
/// the database holds and takes the latest new count.
fn with_growth(entry: store.Placed, growth: store.StackGrowth) -> store.Placed {
  case growth.item_guid {
    0 ->
      store.Placed(
        ..entry,
        make: list.map(entry.make, fn(stack) {
          case stack.stack_count == growth.held_count {
            True -> store.NewStack(..stack, stack_count: growth.new_count)
            False -> stack
          }
        }),
      )
    guid ->
      case list.any(entry.grow, fn(held) { held.item_guid == guid }) {
        False -> store.Placed(..entry, grow: list.append(entry.grow, [growth]))
        True ->
          store.Placed(
            ..entry,
            grow: list.map(entry.grow, fn(held) {
              case held.item_guid == guid {
                True -> store.StackGrowth(..held, new_count: growth.new_count)
                False -> held
              }
            }),
          )
      }
  }
}

/// The 0x96E the account's row gives at `unix_ms`. Field 2 is the streak and field 4 is 0, both
/// marked open in the schema; the key is never due, so its float is 0 and its status Disabled.
pub fn update(
  held held: store.HeldDailyLogin,
  unix_ms unix_ms: Int,
) -> DailyLoginUpdate {
  daily_login_update.DailyLoginUpdate(
    login_days_total: held.login_days,
    field_2: held.streak,
    last_rewarded_day: held.claimed_through,
    field_4: 0,
    ms_until_next_day: ms_to_next_day(unix_ms:),
    days_until_next_key: 0,
    key_status: key_status_disabled,
  )
}

/// The frame of a 0x96E.
pub fn update_frame(update update: DailyLoginUpdate) -> Frame {
  Frame(
    message_id: daily_login_update.message_id,
    body: bit_stream.must(update, daily_login_update.encode),
  )
}

/// The frame of a 0x970 that answers `operation` with `result`.
pub fn result_frame(operation operation: Int, result result: Int) -> Frame {
  Frame(
    message_id: account_operation_result.message_id,
    body: bit_stream.must(
      AccountOperationResult(operation:, result:),
      account_operation_result.encode,
    ),
  )
}

/// The frames a saved claim writes, in order: each stack made (0x111) and each stack that grew
/// (0x17F), `added` (the entries the account's inventory gained), the update of the row after
/// the claim, and the result Ok.
pub fn claimed_frames(
  tables tables: table_store.Tables,
  placed placed: List(store.Placed),
  made made: List(store.HeldItem),
  held held: store.HeldDailyLogin,
  added added: List(Frame),
  unix_ms unix_ms: Int,
) -> List(Frame) {
  list.flatten([
    item_frame.placed_frames(
      tables:,
      made:,
      grow: list.flat_map(placed, fn(one) { one.grow }),
      now_unix_ms: unix_ms,
      reason: item_frame.script,
    ),
    added,
    [
      update_frame(update: update(held:, unix_ms:)),
      result_frame(operation: operation_request_rewards, result: result_ok),
    ],
  ])
}

/// What the server does not do that the client does, or that the client's code does not show,
/// for the daily login window.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Daily login",
      missing: "a plain day's item goes to the bags as one item, a marked guess: the client's code does not show where the claim's items go, and no count column is read; a claim that finds the bags full keeps the day in the account inventory",
    ),
    gap.Entry(
      area: "Daily login",
      missing: "the prerequisite of a reward day: a day whose AccountItem names one is kept for the account with no check, because the check belongs to the take",
    ),
    gap.Entry(
      area: "Daily login",
      missing: "the premium lockbox key: the update tells the key status Disabled, so the client never asks for a key, and its claim (0x79E) is logged unhandled",
    ),
    gap.Entry(
      area: "Daily login",
      missing: "the second day count of the update (the streak of consecutive UTC days, a marked guess) and the fourth value of it, which no reader of the client uses, so the server writes 0",
    ),
    gap.Entry(
      area: "Daily login",
      missing: "the reason the client shows for the claim's items: the server uses Script (10), a marked guess, because the client's list of reasons has none for a daily login",
    ),
  ]
}
