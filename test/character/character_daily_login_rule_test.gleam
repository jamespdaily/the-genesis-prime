//// The character's rule for the daily login window (`character_rule.step` on `DailyLoginEntered`,
//// `DailyLoginRequested` and the day timer), over the shared fixture tables (the client's
//// DailyLoginReward table whole and the AccountItem rows it names). Expected values come from
//// these places.
//// - `0x140005540`: the client counts a login day when its day timer fires (adds 1 to the total
////   and the second count, rearms 86,400,000 ms) and sends 0x78F when `0x1403e0840` selects a
////   reward for the days after the last rewarded one up to the total. The server counts the day
////   itself, so a claim that follows the client's own midnight is granted.
//// - `opcode.0x96e`: the update's fifth word is the milliseconds until the next login day; a
////   login day starts at UTC midnight (Jim's decision of 2026-12-13).
//// - `opcode.0x970`: the claim's answer is operation 16 with result 0 (Ok) or 1 (GenericFail).
//// - The fixture's days 1 to 5 name AccountItem 180, 612, 607, 184 and 181, whose Item2 are
////   83615, 84949, 84958, 84959 and 84947 (`tools/table_rows`); every one is a plain day.
//// The test clock is 2025-04-24 20:26:40 UTC: UTC day 20,202, 73,600,000 ms in, so 12,800,000 ms
//// remain.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ask, StartsDailyLoginTimer,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/account_operation_result.{
  AccountOperationResult,
}
import genesis_prime/data/message/daily_login_update.{DailyLoginUpdate}
import genesis_prime/data/table/id
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, Now}
import genesis_prime/platform/store/store.{
  type HeldDailyLogin, DailyLoginClaimed, ForItems, HeldDailyLogin,
}
import gleam/list
import support/character_rule_driver_support
import tools/owned_test

const ms_to_midnight = 12_800_000

const day_ms = 86_400_000

const key_disabled = 5

const operation_request_rewards = 16

const result_ok = 0

const result_generic_fail = 1

/// The test clock moved `ms` milliseconds on (a FILETIME tick is 100 nanoseconds).
fn clock_after(ms ms: Int) -> Now {
  Now(monotonic_ms: ms, filetime: world_entry_support.filetime + ms * 10_000)
}

/// A player whose account holds `held` when it enters the world.
fn player_holding(held held: HeldDailyLogin) -> #(State, Rules) {
  let #(player, rules) = character_rule_driver_support.a_player_with(quests: [])
  #(State(..player.character, daily_login: held), rules)
}

fn taking(
  state state: State,
  rules rules: Rules,
  at now: Now,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(state:, rules:, now:, message:)
}

fn frames_of(outs outs: List(Out)) -> List(Frame) {
  character_rule_driver_support.link_frames(outs:)
}

fn entered(held held: HeldDailyLogin) -> #(State, Rules, List(Out)) {
  let #(state, rules) = player_holding(held:)
  let #(state, outs) =
    taking(
      state:,
      rules:,
      at: clock_after(ms: 0),
      message: character_message.DailyLoginEntered,
    )
  #(state, rules, outs)
}

const day_timer =
  character_message.Timer(timer: character_message.DailyLoginTimer)

fn timer_outs(outs outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      StartsDailyLoginTimer(after_ms:) -> Ok(after_ms)
      _ -> Error(Nil)
    }
  })
}

pub fn claim_with_nothing_waiting_is_refused_and_state_resent_test() -> Nil {
  use <- owned_test.run(60_000)
  // Day 1 is counted and already claimed: nothing waits.
  let #(state, rules, _) =
    entered(held: HeldDailyLogin(
      login_days: 1,
      streak: 1,
      last_login_day: 20_202,
      claimed_through: 1,
    ))
  let #(_, outs) =
    taking(
      state:,
      rules:,
      at: clock_after(ms: 1000),
      message: character_message.DailyLoginRequested,
    )
  assert list.any(outs, fn(out) {
      case out {
        Ask(..) -> True
        _ -> False
      }
    })
    == False
    as "a claim with nothing waiting asks the store nothing"
  let frames = frames_of(outs:)
  assert world_entry_support.daily_login_updates(frames:)
    == [
      DailyLoginUpdate(
        login_days_total: 1,
        field_2: 1,
        last_rewarded_day: 1,
        field_4: 0,
        ms_until_next_day: ms_to_midnight - 1000,
        days_until_next_key: 0.0,
        key_status: key_disabled,
      ),
    ]
    as "the state is sent again, with claimed_through 1"
  assert world_entry_support.account_operation_results(frames:)
    == [
      AccountOperationResult(
        operation: operation_request_rewards,
        result: result_generic_fail,
      ),
    ]
    as "the result is operation 16, GenericFail"
  assert character_rule_driver_support.written_ids(outs:) == [0x096E, 0x0970]
    as "the update comes before the result"
}

pub fn update_timer_milliseconds_is_time_to_next_day_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, _, outs) = entered(held: store.no_daily_login)
  let assert [update] =
    world_entry_support.daily_login_updates(frames: frames_of(outs:))
    as "entry writes one update"
  assert update.ms_until_next_day == ms_to_midnight
    as "field 5 is the milliseconds to the next UTC midnight"
  assert update.login_days_total == 1 as "the first entry counts one day"
  assert timer_outs(outs:) == [ms_to_midnight]
    as "the day timer starts for the same milliseconds"
}

pub fn a_day_boundary_while_connected_adds_the_day_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, _) = entered(held: store.no_daily_login)
  let #(state, outs) =
    taking(
      state:,
      rules:,
      at: clock_after(ms: ms_to_midnight),
      message: day_timer,
    )
  assert world_entry_support.daily_login_updates(frames: frames_of(outs:))
    == [
      DailyLoginUpdate(
        login_days_total: 2,
        field_2: 2,
        last_rewarded_day: 0,
        field_4: 0,
        ms_until_next_day: day_ms,
        days_until_next_key: 0.0,
        key_status: key_disabled,
      ),
    ]
    as "the day after counts a second day and a streak of 2"
  assert timer_outs(outs:) == [day_ms]
    as "the timer rearms for one day, as the client's does"
  assert state.daily_login
    == HeldDailyLogin(
      login_days: 2,
      streak: 2,
      last_login_day: 20_203,
      claimed_through: 0,
    )
    as "the character holds the counted day"
}

pub fn a_day_boundary_before_entry_sends_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = player_holding(held: store.no_daily_login)
  let #(after, outs) =
    taking(
      state:,
      rules:,
      at: clock_after(ms: ms_to_midnight),
      message: day_timer,
    )
  assert frames_of(outs:) == [] as "a timer before entry writes nothing"
  assert timer_outs(outs:) == [] as "and starts no timer"
  assert after.daily_login == store.no_daily_login as "and counts no day"
  // The entry that follows counts the day itself, so the early timer lost nothing.
  let #(_, entry) =
    taking(
      state: after,
      rules:,
      at: clock_after(ms: ms_to_midnight),
      message: character_message.DailyLoginEntered,
    )
  let assert [update] =
    world_entry_support.daily_login_updates(frames: frames_of(outs: entry))
    as "the entry writes the state"
  assert update.login_days_total == 1 && update.field_2 == 1
    as "one day counted, not two"
}

pub fn claim_of_the_day_the_client_counted_itself_is_granted_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, _) = entered(held: store.no_daily_login)
  // The client's own timer fired at midnight; its 0x78F reaches the server before the server's
  // timer does, so the server counts the day when it takes the claim.
  let #(_, outs) =
    taking(
      state:,
      rules:,
      at: clock_after(ms: ms_to_midnight + 5),
      message: character_message.DailyLoginRequested,
    )
  let assert [
    Ask(
      request: store.Items(store.ClaimDailyLogin(
        expected_claimed_through: 0,
        daily_login:,
        placed:,
        held_days: [],
        ..,
      )),
      ..,
    ),
  ] =
    list.filter(outs, fn(out) {
      case out {
        Ask(..) -> True
        _ -> False
      }
    })
    as "the claim asks the store to save days 1 and 2"
  assert daily_login
    == HeldDailyLogin(
      login_days: 2,
      streak: 2,
      last_login_day: 20_203,
      claimed_through: 2,
    )
    as "the row after the claim holds the counted day and claimed_through 2"
  assert list.map(placed, fn(one) { one.item2_id.value }) == [83_615, 84_949]
    as "days 1 and 2 name Item2 83615 and 84949"
}

pub fn claim_answers_with_items_then_update_then_result_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, _) = entered(held: store.no_daily_login)
  let #(asked, outs) =
    taking(
      state:,
      rules:,
      at: clock_after(ms: 1000),
      message: character_message.DailyLoginRequested,
    )
  let assert [
    Ask(request: store.Items(store.ClaimDailyLogin(daily_login:, ..)), ..),
  ] =
    list.filter(outs, fn(out) {
      case out {
        Ask(..) -> True
        _ -> False
      }
    })
    as "the claim asks the store"
  let made = [
    store.HeldItem(
      item_guid: 9001,
      item2_id: id_of(83_615),
      location: 1,
      bag_index: 7,
      stack_count: 1,
      words: store.plain_words,
    ),
  ]
  let #(_, answered) =
    taking(
      state: asked,
      rules:,
      at: clock_after(ms: 2000),
      message: character_message.Answered(
        outcome: character_ask.Answered(
          answer: ForItems(answer: DailyLoginClaimed(made:, daily_login:)),
        ),
      ),
    )
  let frames = frames_of(outs: answered)
  assert character_rule_driver_support.written_ids(outs: answered)
    == [0x0111, 0x096E, 0x0970]
    as "the new item, then the update, then the result"
  let assert [update] = world_entry_support.daily_login_updates(frames:)
  assert update.last_rewarded_day == 1
    as "the update carries claimed_through, not the waiting count"
  assert world_entry_support.account_operation_results(frames:)
    == [
      AccountOperationResult(
        operation: operation_request_rewards,
        result: result_ok,
      ),
    ]
    as "the result is operation 16, Ok"
}

fn id_of(value: Int) -> id.Item2Id {
  id.Item2Id(value)
}
