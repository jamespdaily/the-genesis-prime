//// The daily login window's rule (`genesis_prime/character/daily_login`): which login days an
//// account has counted, which days wait for a claim and where each claimed day goes, over
//// hand-built rows of the two tables. Expected values come from these places.
//// - `0x140006890` and `0x140005540`: the client counts a login day when its day timer fires, adds
////   1 to the total and to the second day count, and sends the claim (0x78F) when
////   `0x1403e0840` selects a reward for the days after the last rewarded one up to the total.
//// - `0x1403e0840`: a row is a reward only when its type is 0 and its AccountItem row exists.
//// - `AccountItem.flags`: bit 1 is multiRedeem; Jim's decision of 2026-12-13 keeps such a day in
////   the account inventory and puts a plain day in the bags, one item (marked guesses).
//// - The day number is the number of whole UTC days since 1970-01-01, a day starting at UTC
////   midnight (Jim's decision of 2026-12-13).
//// - `0x140080810`: field 6 of 0x96E is the 3-bit key status, whose value 5 is Disabled
////   (`ui_key_status`); the premium key is a later step.
//// - DailyLoginReward names Item2 83632 on days 11 and 21 and 84946 on days 12 and 22; the two
////   stack to 100 and 30 (`Item2.maxStackCount`). `claim_daily_login.sql` raises a stored stack
////   only when its guid and held count match, so a claim names each held stack once.
//// The clock below is 2025-04-24 20:26:40 UTC, 73,600,000 ms into UTC day 20,202.

import genesis_prime/character/daily_login.{type Claim, UnreadDay}
import genesis_prime/character/item/item_placement
import genesis_prime/data/message/account_operation_result
import genesis_prime/data/message/daily_login_update
import genesis_prime/data/table/account_item.{type AccountItem, AccountItem}
import genesis_prime/data/table/daily_login_reward.{
  type DailyLoginReward, DailyLoginReward,
}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldDailyLogin, type HeldItem, HeldDailyDay, HeldDailyLogin, HeldItem,
  NewStack, Placed, StackGrowth,
}
import gleam/int
import gleam/list
import qcheck
import support/fixture_tables
import tools/owned_test

/// 2025-04-24 20:26:40 UTC in Unix milliseconds: day 20,202 of the epoch, 73,600,000 ms in.
const clock = 1_745_526_400_000

const today = 20_202

const day_ms = 86_400_000

/// A DailyLoginReward row for `day` naming AccountItem `item`, of this type and tier.
fn row(
  day day: Int,
  item item: Int,
  type_enum type_enum: Int,
  tier tier: Int,
) -> DailyLoginReward {
  DailyLoginReward(
    id: 1000 + day,
    login_day: day,
    daily_login_reward_type_enum: type_enum,
    reward_object_value: item,
    daily_login_reward_tier_enum: tier,
  )
}

/// An AccountItem row with these flags, Item2 and prerequisite; every other column is 0 or empty.
fn account_item(
  id id: Int,
  flags flags: Int,
  item2 item2: Int,
  prerequisite prerequisite: Int,
) -> AccountItem {
  AccountItem(
    id:,
    flags:,
    item2_id: item2,
    entitlement_id: 0,
    entitlement_count: 0,
    entitlement_scope_enum: 0,
    instant_event_enum: 0,
    account_currency_enum: 0,
    account_currency_amount: 0,
    button_icon: "",
    prerequisite_id: prerequisite,
    account_item_cooldown_group_id: 0,
    store_display_info_id: 0,
    store_identifier_upsell: "",
    creature2_display_group_id_gacha: 0,
    entitlement_id_purchase: 0,
    generic_unlock_set_id: 0,
  )
}

/// The AccountItem rows: 11 to 14 are plain items (flags 1, Item2 101 to 104), 15 is a milestone
/// (flags 3, Item2 105, prerequisite 9), 16 a milestone of flags 2 alone (Item2 106).
fn account_items() -> List(AccountItem) {
  [
    account_item(id: 11, flags: 1, item2: 101, prerequisite: 0),
    account_item(id: 12, flags: 1, item2: 102, prerequisite: 0),
    account_item(id: 13, flags: 1, item2: 103, prerequisite: 0),
    account_item(id: 14, flags: 1, item2: 104, prerequisite: 0),
    account_item(id: 15, flags: 3, item2: 105, prerequisite: 9),
    account_item(id: 16, flags: 2, item2: 106, prerequisite: 0),
  ]
}

fn item_of(id: Int) -> Result(AccountItem, Nil) {
  list.find(account_items(), fn(item) { item.id == id })
}

/// The reward rows in the file's order: days 1 to 4 plain, day 5 a milestone with a
/// prerequisite, day 6 a milestone of flags 2, day 7 of type 1, day 8 naming an AccountItem row
/// that does not exist.
fn rows() -> List(DailyLoginReward) {
  [
    row(day: 1, item: 11, type_enum: 0, tier: 0),
    row(day: 2, item: 12, type_enum: 0, tier: 0),
    row(day: 3, item: 13, type_enum: 0, tier: 0),
    row(day: 4, item: 14, type_enum: 0, tier: 0),
    row(day: 5, item: 15, type_enum: 0, tier: 1),
    row(day: 6, item: 16, type_enum: 0, tier: 1),
    row(day: 7, item: 11, type_enum: 1, tier: 0),
    row(day: 8, item: 99, type_enum: 0, tier: 0),
  ]
}

fn rewards() -> List(daily_login.Reward) {
  daily_login.classify(rows: rows(), item_of:)
}

fn held(total total: Int, claimed claimed: Int) -> HeldDailyLogin {
  HeldDailyLogin(
    login_days: total,
    streak: total,
    last_login_day: today,
    claimed_through: claimed,
  )
}

/// A placement that always fits: the new stack of `amount` of the Item2 at bag slot 0.
fn fits(
  bags: Nil,
  item2_id: Int,
  amount: Int,
) -> Result(#(store.Placed, Nil), item_placement.Failure) {
  Ok(#(
    Placed(item2_id: Item2Id(item2_id), grow: [], make: [
      NewStack(
        location: 1,
        bag_index: 0,
        stack_count: amount,
        words: store.plain_words,
      ),
    ]),
    bags,
  ))
}

fn no_room(
  _bags: Nil,
  _item2_id: Int,
  _amount: Int,
) -> Result(#(store.Placed, Nil), item_placement.Failure) {
  Error(item_placement.NoRoom)
}

fn claimed(
  held held: HeldDailyLogin,
  place place: fn(Nil, Int, Int) ->
    Result(#(store.Placed, Nil), item_placement.Failure),
) -> Claim {
  let assert Ok(claim) =
    daily_login.claim(rewards: rewards(), held:, bags: Nil, place:)
    as "days wait, so the claim is made"
  claim
}

// ---- counting days ----

pub fn first_entry_of_a_day_counts_one_login_day_test() -> Nil {
  use <- owned_test.run(10_000)
  assert daily_login.day_number(unix_ms: clock) == today
    as "the clock is in UTC day 20,202"
  assert daily_login.counted(
      held: store.no_daily_login,
      unix_ms: clock,
      last_day: 365,
    )
    == HeldDailyLogin(
      login_days: 1,
      streak: 1,
      last_login_day: today,
      claimed_through: 0,
    )
    as "an account with no day counted counts day 1 of its logins, a streak of 1, and claims none"
  assert daily_login.counted(
      held: HeldDailyLogin(
        login_days: 7,
        streak: 3,
        last_login_day: today - 1,
        claimed_through: 5,
      ),
      unix_ms: clock,
      last_day: 365,
    )
    == HeldDailyLogin(
      login_days: 8,
      streak: 4,
      last_login_day: today,
      claimed_through: 5,
    )
    as "the next UTC day adds one to the total and to the streak, and leaves what was claimed"
}

pub fn second_entry_same_day_counts_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let first =
    daily_login.counted(
      held: store.no_daily_login,
      unix_ms: clock,
      last_day: 365,
    )
  assert first.login_days == 1 as "the first entry counts the day"
  assert daily_login.counted(
      held: first,
      unix_ms: clock + 3_600_000,
      last_day: 365,
    )
    == first
    as "an entry an hour later in the same UTC day counts nothing"
  assert daily_login.counted(
      held: first,
      unix_ms: clock + day_ms - 73_600_001,
      last_day: 365,
    )
    == first
    as "an entry in the last millisecond of the UTC day counts nothing either"
}

pub fn missed_days_do_not_reset_the_total_test() -> Nil {
  use <- owned_test.run(10_000)
  let away =
    HeldDailyLogin(
      login_days: 7,
      streak: 3,
      last_login_day: today - 12,
      claimed_through: 4,
    )
  assert daily_login.counted(held: away, unix_ms: clock, last_day: 365)
    == HeldDailyLogin(
      login_days: 8,
      streak: 1,
      last_login_day: today,
      claimed_through: 4,
    )
    as "twelve missed days add one day to the total, start the streak again and leave the claim"
}

pub fn total_stops_at_the_last_day_row_test() -> Nil {
  use <- owned_test.run(10_000)
  assert daily_login.last_day(rewards: rewards()) == 6
    as "the last day the client counts is day 6: day 7 is of type 1 and day 8 has no AccountItem row"
  let full =
    HeldDailyLogin(
      login_days: 6,
      streak: 6,
      last_login_day: today - 1,
      claimed_through: 6,
    )
  assert daily_login.counted(held: full, unix_ms: clock, last_day: 6)
    == HeldDailyLogin(
      login_days: 6,
      streak: 7,
      last_login_day: today,
      claimed_through: 6,
    )
    as "the total stays at the last day row; the day is counted as seen, so it is not counted twice"
}

// ---- the days waiting and what a claim does with them ----

pub fn waiting_days_run_from_after_claimed_through_to_total_test() -> Nil {
  use <- owned_test.run(10_000)
  let days = fn(held) {
    list.map(daily_login.waiting(held:, rewards: rewards()), fn(reward) {
      reward.login_day
    })
  }
  assert days(held(total: 4, claimed: 1)) == [2, 3, 4]
    as "claimed through 1 and 4 days counted: days 2 to 4 wait"
  assert days(held(total: 3, claimed: 3)) == []
    as "everything counted is claimed"
  assert days(held(total: 0, claimed: 0)) == []
    as "nothing counted waits for nothing"
  assert days(held(total: 6, claimed: 0)) == [1, 2, 3, 4, 5, 6]
    as "a new account's first claim after six days takes all six"
}

pub fn a_row_the_client_does_not_count_is_not_granted_test() -> Nil {
  use <- owned_test.run(10_000)
  assert list.map(rewards(), fn(reward) { reward.login_day })
    == [1, 2, 3, 4, 5, 6]
    as "day 7 (type 1) and day 8 (no AccountItem row 99) are not rewards: 0x1403e0840 skips them"
  let claim = claimed(held: held(total: 8, claimed: 0), place: fits)
  assert list.map(claim.placed, fn(placed) { placed.item2_id.value })
    == [101, 102, 103, 104]
    as "a claim over days 1 to 8 grants the four plain items and none for days 7 and 8"
  assert claim.held_days
    == [
      HeldDailyDay(login_day: 5, account_item_id: 15),
      HeldDailyDay(login_day: 6, account_item_id: 16),
    ]
    as "and keeps the two milestone days for the account"
}

pub fn claim_takes_every_waiting_day_in_one_claim_test() -> Nil {
  use <- owned_test.run(10_000)
  let claim = claimed(held: held(total: 4, claimed: 1), place: fits)
  assert list.map(claim.placed, fn(placed) { placed.item2_id.value })
    == [102, 103, 104]
    as "days 2 to 4 are all granted by the one claim, in day order"
}

pub fn claim_sets_claimed_through_to_total_test() -> Nil {
  use <- owned_test.run(10_000)
  let claim = claimed(held: held(total: 4, claimed: 1), place: fits)
  assert claim.daily_login
    == HeldDailyLogin(
      login_days: 4,
      streak: 4,
      last_login_day: today,
      claimed_through: 4,
    )
    as "claimed through becomes the total; the counted days and the streak stay"
}

pub fn update_carries_claimed_through_not_the_waiting_count_test() -> Nil {
  use <- owned_test.run(10_000)
  let update =
    daily_login.update(held: held(total: 4, claimed: 1), unix_ms: clock)
  assert update.last_rewarded_day == 1
    as "opcode.0x96e word 2 is the last rewarded login day (0x1400070f0 starts the selection after it), not the 3 days that wait"
  assert update.login_days_total == 4 as "word 0 is the total of login days"
  assert update.field_2 == 4
    as "the second day count is the streak (marked open)"
  assert update.field_4 == 0 as "the unread fourth value is 0 (marked open)"
  assert update.ms_until_next_day == 12_800_000
    as "word 4 is the time to the next UTC midnight: 86,400,000 less 73,600,000"
}

pub fn plain_item_day_goes_to_bags_test() -> Nil {
  use <- owned_test.run(10_000)
  let claim = claimed(held: held(total: 1, claimed: 0), place: fits)
  assert claim.placed
    == [
      Placed(item2_id: Item2Id(101), grow: [], make: [
        NewStack(
          location: 1,
          bag_index: 0,
          stack_count: 1,
          words: store.plain_words,
        ),
      ]),
    ]
    as "day 1's AccountItem 11 names Item2 101, which is placed in the bags"
  assert claim.held_days == [] as "a plain day keeps nothing in the account"
}

pub fn item_count_of_a_day_is_one_test() -> Nil {
  use <- owned_test.run(10_000)
  let claim = claimed(held: held(total: 4, claimed: 0), place: fits)
  let counts =
    list.flat_map(claim.placed, fn(placed) {
      list.map(placed.make, fn(stack) { stack.stack_count })
    })
  assert counts == [1, 1, 1, 1]
    as "one item a day: the AccountItem row has no count column (entitlementCount is of entitlements)"
}

pub fn multi_redeem_day_is_held_for_the_account_test() -> Nil {
  use <- owned_test.run(10_000)
  let claim = claimed(held: held(total: 6, claimed: 4), place: fits)
  assert claim.placed == []
    as "days 5 and 6 are multiRedeem (flags bit 1): nothing goes to the bags"
  assert claim.held_days
    == [
      HeldDailyDay(login_day: 5, account_item_id: 15),
      HeldDailyDay(login_day: 6, account_item_id: 16),
    ]
    as "flags 3 and flags 2 are both held for the account"
}

pub fn day_with_prerequisite_is_held_unchecked_test() -> Nil {
  use <- owned_test.run(10_000)
  let claim = claimed(held: held(total: 5, claimed: 4), place: no_room)
  assert claim.held_days == [HeldDailyDay(login_day: 5, account_item_id: 15)]
    as "day 5's AccountItem 15 names prerequisite 9, which the claim does not check: the day is held"
  assert claim.daily_login.claimed_through == 5
    as "and claimed through moves over it"
}

pub fn full_bags_keep_the_day_in_the_account_inventory_test() -> Nil {
  use <- owned_test.run(10_000)
  let claim = claimed(held: held(total: 3, claimed: 0), place: no_room)
  assert claim.placed == [] as "nothing fits, so nothing is placed"
  assert claim.held_days
    == [
      HeldDailyDay(login_day: 1, account_item_id: 11),
      HeldDailyDay(login_day: 2, account_item_id: 12),
      HeldDailyDay(login_day: 3, account_item_id: 13),
    ]
    as "each plain day whose item does not fit stays in the account inventory"
  assert claim.daily_login.claimed_through == 3
    as "and the days still count as claimed"
}

/// An item the tables do not read is no item that does not fit: its day is kept for the account
/// too, but the claim lists it so the rule logs it.
pub fn an_unread_item_keeps_its_day_and_is_listed_test() -> Nil {
  use <- owned_test.run(10_000)
  let unread = fn(_bags, item2_id, _amount) {
    case item2_id {
      102 -> Error(item_placement.Unread(text: "Item2Type row 7 is missing"))
      _ -> Error(item_placement.NoRoom)
    }
  }
  let claim = claimed(held: held(total: 3, claimed: 0), place: unread)
  assert list.map(claim.held_days, fn(day) { day.login_day }) == [1, 2, 3]
    as "an unread plain day stays with the account like one that does not fit"
  assert claim.unread
    == [
      UnreadDay(login_day: 2, item2_id: 102, text: "Item2Type row 7 is missing"),
    ]
    as "only the day whose item is unread is listed, not the ones that do not fit"
  let milestone = claimed(held: held(total: 5, claimed: 4), place: unread)
  assert milestone.unread == []
    as "a milestone day places nothing, so nothing is read and nothing listed"
}

pub fn lockbox_key_status_is_disabled_test() -> Nil {
  use <- owned_test.run(10_000)
  assert daily_login.key_status_disabled == 5
    as "opcode.0x96e word 6: the client's key status 5 is Disabled, 4 is Available"
  let update =
    daily_login.update(held: held(total: 1, claimed: 0), unix_ms: clock)
  assert update.key_status == 5
    as "the update says Disabled, so the client never sends 0x79E"
  assert update.days_until_next_key == 0 as "no key is due, so the float is 0"
  let frame = daily_login.update_frame(update:)
  assert frame.message_id == daily_login_update.message_id
    as "the frame is 0x96E"
  assert daily_login_update.decode(frame.body) == Ok(update)
    as "and carries the update"
  let result =
    daily_login.result_frame(
      operation: daily_login.operation_request_rewards,
      result: daily_login.result_generic_fail,
    )
  assert result.message_id == account_operation_result.message_id
  assert account_operation_result.decode(result.body)
    == Ok(account_operation_result.AccountOperationResult(
      operation: 16,
      result: 1,
    ))
    as "opcode.0x970: operation 16 (RequestDailyLoginRewards), result 1 (GenericFail)"
  Nil
}

// ---- days of one item ----

/// Item2 83632 stacks to 100, 84946 to 30 and 84958 not at all (1).
const of_a_hundred = 83_632

const of_thirty = 84_946

const of_one = 84_958

/// A stack of the Item2 in bag slot `bag_index`.
fn held_stack(
  guid guid: Int,
  item2 item2: Int,
  bag_index bag_index: Int,
  count count: Int,
) -> HeldItem {
  HeldItem(
    item_guid: guid,
    item2_id: Item2Id(item2),
    location: 1,
    bag_index:,
    stack_count: count,
    words: store.plain_words,
  )
}

/// The claim of the days, each `#(login day, Item2)`, over bags of `size` slots that `items` fill,
/// with the real tables and placement.
fn claimed_into(
  days days: List(#(Int, Int)),
  items items: List(HeldItem),
  size size: Int,
) -> Claim {
  let tables = fixture_tables.shared()
  let rewards =
    list.map(days, fn(day) {
      daily_login.Reward(
        login_day: day.0,
        account_item_id: day.0,
        item2_id: day.1,
        held: False,
      )
    })
  let total = daily_login.last_day(rewards:)
  let assert Ok(claim) =
    daily_login.claim(
      rewards:,
      held: held(total:, claimed: 0),
      bags: items,
      place: fn(bags, item2_id, amount) {
        item_placement.place(
          tables:,
          items: bags,
          size:,
          item2_id: Item2Id(item2_id),
          amount:,
          unix_ms: clock,
        )
      },
    )
    as "days wait, so the claim is made"
  claim
}

/// What a claim saves of its stacks: for each entry its Item2, each growth as
/// `#(guid, held count, new count)` and each new stack's count.
fn stack_changes(
  claim claim: Claim,
) -> List(#(Int, List(#(Int, Int, Int)), List(Int))) {
  list.map(claim.placed, fn(placed) {
    #(
      placed.item2_id.value,
      list.map(placed.grow, fn(growth) {
        let StackGrowth(item_guid:, held_count:, new_count:) = growth
        #(item_guid, held_count, new_count)
      }),
      list.map(placed.make, fn(stack) { stack.stack_count }),
    )
  })
}

pub fn days_of_one_item_are_saved_as_one_stack_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let two_days = [#(11, of_a_hundred), #(21, of_a_hundred)]
  let stack_of = fn(count) {
    [held_stack(guid: 500, item2: of_a_hundred, bag_index: 0, count:)]
  }
  let thirties = fn(last) {
    list.map(
      int.range(from: 1, to: last + 1, with: [], run: list.prepend)
        |> list.reverse,
      fn(day) { #(day, of_thirty) },
    )
  }
  let cases = [
    #("not held", two_days, [], 16, [#(of_a_hundred, [], [2])], []),
    #(
      "a stack holds 5",
      two_days,
      stack_of(5),
      16,
      [#(of_a_hundred, [#(500, 5, 7)], [])],
      [],
    ),
    #(
      "a stack holds 99 with a free slot",
      two_days,
      stack_of(99),
      2,
      [#(of_a_hundred, [#(500, 99, 100)], [1])],
      [],
    ),
    #(
      "a stack holds 99 with no free slot",
      two_days,
      stack_of(99),
      1,
      [#(of_a_hundred, [#(500, 99, 100)], [])],
      [21],
    ),
    #(
      "two items on two days each",
      [
        #(11, of_a_hundred),
        #(12, of_thirty),
        #(21, of_a_hundred),
        #(22, of_thirty),
      ],
      [],
      16,
      [#(of_a_hundred, [], [2]), #(of_thirty, [], [2])],
      [],
    ),
    #(
      "31 days of a stack of 30",
      thirties(31),
      [],
      16,
      [#(of_thirty, [], [30, 1])],
      [],
    ),
  ]
  use #(name, days, items, size, changes, kept) <- list.each(cases)
  let claim = claimed_into(days:, items:, size:)
  assert stack_changes(claim:) == changes as name
  assert list.map(claim.held_days, fn(day) { day.login_day }) == kept as name
}

/// The bags `place` answers are what a claim's next day reads. A stack still to be made has no
/// guid, so a growth of one must leave the other, full one as it was.
pub fn a_growth_of_a_planned_stack_leaves_the_full_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let put = fn(items, amount) {
    let assert Ok(#(_, bags)) =
      item_placement.place(
        tables: fixture_tables.shared(),
        items:,
        size: 16,
        item2_id: Item2Id(of_thirty),
        amount:,
        unix_ms: clock,
      )
      as "the bags have room"
    bags
  }
  assert list.map(put(put([], 31), 1), fn(item) { item.stack_count }) == [30, 2]
    as "31 make stacks of 30 and 1, and one more raises the second"
}

/// The Item2 ids a generated claim is drawn from, with the most one stack of each holds.
const drawn = [#(of_a_hundred, 100), #(of_thirty, 30), #(of_one, 1)]

fn a_drawn_item() -> qcheck.Generator(#(Int, Int)) {
  let assert [first, ..rest] = drawn
  qcheck.from_generators(qcheck.return(first), list.map(rest, qcheck.return))
}

/// A held stack's Item2 and count, the count often at or next to the limit.
fn a_held_count() -> qcheck.Generator(#(Int, Int)) {
  use #(item2, limit) <- qcheck.bind(a_drawn_item())
  use count <- qcheck.map(
    qcheck.from_generators(qcheck.bounded_int(from: 1, to: limit), [
      qcheck.return(limit),
      qcheck.return(int.max(1, limit - 1)),
    ]),
  )
  #(item2, count)
}

pub fn a_claims_stack_changes_match_the_bags_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(300),
    qcheck.tuple3(
      qcheck.generic_list(
        elements_from: a_drawn_item(),
        length_from: qcheck.bounded_int(from: 1, to: 80),
      ),
      qcheck.generic_list(
        elements_from: a_held_count(),
        length_from: qcheck.bounded_int(from: 0, to: 3),
      ),
      qcheck.bounded_int(from: 0, to: 4),
    ),
    fn(drawn_claim) {
      let #(wanted, held_counts, free) = drawn_claim
      let items =
        list.index_map(held_counts, fn(one, bag_index) {
          held_stack(
            guid: 500 + bag_index,
            item2: one.0,
            bag_index:,
            count: one.1,
          )
        })
      let claim =
        claimed_into(
          days: list.index_map(wanted, fn(one, at) { #(at + 1, one.0) }),
          items:,
          size: list.length(items) + free,
        )
      let growths =
        list.flat_map(claim.placed, fn(placed) {
          list.map(placed.grow, fn(growth) { #(placed.item2_id, growth) })
        })
      let grown = list.map(growths, fn(one) { { one.1 }.item_guid })
      assert list.unique(grown) == grown as "each growth names a stack once"
      list.each(growths, fn(one) {
        let #(item2_id, growth) = one
        let assert Ok(stack) =
          list.find(items, fn(item) { item.item_guid == growth.item_guid })
          as "each growth names a held stack"
        assert stack.item2_id == item2_id as "of the placement's Item2"
        assert stack.stack_count == growth.held_count as "with its held count"
      })
      list.each(claim.placed, fn(placed) {
        let assert Ok(limit) = list.key_find(drawn, placed.item2_id.value)
        assert list.all(placed.grow, fn(growth) { growth.new_count <= limit })
          as "no grown stack passes the limit"
        assert list.all(placed.make, fn(stack) { stack.stack_count <= limit })
          as "no new stack passes the limit"
      })
      let put =
        list.fold(claim.placed, 0, fn(sum, placed) {
          let grew =
            list.fold(placed.grow, sum, fn(sum, growth) {
              sum + growth.new_count - growth.held_count
            })
          list.fold(placed.make, grew, fn(sum, stack) {
            sum + stack.stack_count
          })
        })
      assert put + list.length(claim.held_days) == list.length(wanted)
        as "each waiting day's item is placed or kept"
    },
  )
}
