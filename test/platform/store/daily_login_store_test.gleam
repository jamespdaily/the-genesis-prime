//// An account's daily login on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The store's contract in the doc comments of `HeldDailyLogin`, `SavePlace.daily_login`,
////   `ClaimDailyLogin`, `ItemsAnswer` and `CharacterLoaded` (`genesis_prime/platform/store/store`):
////   the row belongs to the account, so two characters of it share one; a counted day is saved
////   with the character's place and never lowers the row (a day not later than the row's changes
////   nothing, and `claimed_through` is never touched by a save); a claim sets the row, raises or
////   makes the stacks and keeps the held days in one transaction, only while the row's
////   `claimed_through` is the request's.
//// - The client's day numbers are 32-bit words (`opcode.0x96e`), so the rows hold whole numbers.
//// A save does not raise the epoch, a load does, so the rows are read straight from the tables.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type AccountId, type HeldDailyLogin, AccountId, CharacterLoaded,
  ClaimDailyLogin, DailyLoginAlreadyClaimed, DailyLoginClaimed, ForItems,
  ForMove, HeldDailyDay, HeldDailyLogin, Items, ItemsNotSaved, Move, NewStack,
  PlaceSaved, Placed, SavePlace, StackGrowth,
}
import gleam/dynamic/decode
import gleam/list
import gleam/option.{None}
import platform/store/account_store_support.{type Store}
import pog
import support/database_support
import support/place_support
import tools/owned_test

const day_one =
  HeldDailyLogin(
    login_days: 1,
    streak: 1,
    last_login_day: 20_202,
    claimed_through: 0,
  )

const two_days =
  HeldDailyLogin(
    login_days: 2,
    streak: 2,
    last_login_day: 20_203,
    claimed_through: 0,
  )

/// What the account's row holds, read straight from the table, or `Error(Nil)` for no row.
fn row_of(
  store store: Store,
  account account: AccountId,
) -> Result(HeldDailyLogin, Nil) {
  let AccountId(account_id) = account
  let assert Ok(returned) =
    pog.query(
      "select login_days, streak, last_login_day, claimed_through from account_daily_login where account_id = $1",
    )
    |> pog.parameter(pog.int(account_id))
    |> pog.returning({
      use login_days <- decode.field(0, decode.int)
      use streak <- decode.field(1, decode.int)
      use last_login_day <- decode.field(2, decode.int)
      use claimed_through <- decode.field(3, decode.int)
      decode.success(HeldDailyLogin(
        login_days:,
        streak:,
        last_login_day:,
        claimed_through:,
      ))
    })
    |> pog.execute(store.pool)
    as "the daily login row was read"
  list.first(returned.rows)
}

/// The days the account keeps in its inventory, in day order, read straight from the table.
fn held_days_of(
  store store: Store,
  account account: AccountId,
) -> List(store.HeldDailyDay) {
  let AccountId(account_id) = account
  let assert Ok(returned) =
    pog.query(
      "select login_day, account_item_id from account_daily_login_held where account_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(account_id))
    |> pog.returning({
      use login_day <- decode.field(0, decode.int)
      use account_item_id <- decode.field(1, decode.int)
      decode.success(HeldDailyDay(login_day:, account_item_id:))
    })
    |> pog.execute(store.pool)
    as "the held day rows were read"
  returned.rows
}

/// The Item2 of each stack of the test's day item 83615 the character holds, read straight from
/// the table, in guid order (a new character holds its starting gear, which is left out).
fn stacks_of(store store: Store, character_id character_id: Int) -> List(Int) {
  let assert Ok(returned) =
    pog.query(
      "select item2_id from character_item where character_id = $1 and item2_id = 83615 order by item_guid",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use item2_id <- decode.field(0, decode.int)
      decode.success(item2_id)
    })
    |> pog.execute(store.pool)
    as "the item rows were read"
  returned.rows
}

/// A save of the character's place at a fixed spot under the login `epoch`, number `sequence`,
/// with the account's daily login `daily_login`.
fn save(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  sequence sequence: Int,
  daily_login daily_login: HeldDailyLogin,
) -> store.MoveAnswer {
  let assert ForMove(answer) =
    account_store_support.ask(
      store:,
      request: Move(SavePlace(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        save_sequence: sequence,
        saved_at_unix_ms: 0,
        place: place_support.at(
          world_id: 3460,
          world_zone_id: 6009,
          x: 10.0,
          y: 20.0,
          z: 30.0,
        ),
        health: None,
        experience: 0,
        rest_experience: 0,
        path_experience: store.PathExperience(0, 0, 0, 0),
        level: 1,
        quests: [],
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
        daily_login:,
      )),
    )
    as "a save is answered with the answer of the move"
  answer
}

fn claim(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  expected expected: Int,
  daily_login daily_login: HeldDailyLogin,
  placed placed: List(store.Placed),
  held_days held_days: List(store.HeldDailyDay),
) -> store.ItemsAnswer {
  let assert ForItems(answer) =
    account_store_support.ask(
      store:,
      request: Items(ClaimDailyLogin(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        expected_claimed_through: expected,
        daily_login:,
        placed:,
        held_days:,
      )),
    )
    as "a claim is answered with the answer of the items"
  answer
}

fn a_new_stack_of(item2 item2: Int, bag_index bag_index: Int) -> store.Placed {
  Placed(item2_id: Item2Id(item2), grow: [], make: [
    NewStack(location: 1, bag_index:, stack_count: 1, words: store.plain_words),
  ])
}

fn loaded_login(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> HeldDailyLogin {
  let assert CharacterLoaded(daily_login:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
  daily_login
}

pub fn claim_saves_through_day_and_items_in_one_transaction_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      daily_login: two_days,
    )
    == PlaceSaved
    as "the counted days are saved with the place"
  assert row_of(store:, account:) == Ok(two_days)
    as "the account's row holds two days and none claimed"
  let after = HeldDailyLogin(..two_days, claimed_through: 2)
  let assert DailyLoginClaimed(made: [made], daily_login:) =
    claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 0,
      daily_login: after,
      placed: [a_new_stack_of(item2: 83_615, bag_index: 0)],
      held_days: [HeldDailyDay(login_day: 2, account_item_id: 187)],
    )
    as "the claim is saved and gives the stack it made"
  assert made.item2_id == Item2Id(83_615) as "the made stack is the day's item"
  assert daily_login == after as "the answer carries the row after the claim"
  assert row_of(store:, account:) == Ok(after)
    as "the row holds claimed_through 2"
  assert held_days_of(store:, account:)
    == [HeldDailyDay(login_day: 2, account_item_id: 187)]
    as "the held day is kept for the account"
  assert stacks_of(store:, character_id: mine) == [83_615]
    as "the character holds the stack"
  // A claim whose stack cannot be raised (no such stack) changes nothing, neither the row nor
  // the held days: the claim is one transaction.
  let later = HeldDailyLogin(..after, login_days: 3, claimed_through: 3)
  assert claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 2,
      daily_login: later,
      placed: [
        Placed(
          item2_id: Item2Id(83_615),
          grow: [
            StackGrowth(item_guid: 987_654_321, held_count: 1, new_count: 2),
          ],
          make: [],
        ),
      ],
      held_days: [HeldDailyDay(login_day: 3, account_item_id: 188)],
    )
    == ItemsNotSaved
    as "a stack that is not the character's refuses the whole claim"
  assert row_of(store:, account:) == Ok(after)
    as "the row is as the first claim left it"
  assert held_days_of(store:, account:)
    == [HeldDailyDay(login_day: 2, account_item_id: 187)]
    as "no held day was added"
  assert stacks_of(store:, character_id: mine) == [83_615]
    as "no stack was made"
  account_store_support.stop(store)
}

pub fn two_characters_of_an_account_claim_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let my_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  let their_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(theirs),
    )
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: my_epoch,
      sequence: 1,
      daily_login: two_days,
    )
    == PlaceSaved
  let after = HeldDailyLogin(..two_days, claimed_through: 2)
  let first =
    claim(
      store:,
      account:,
      character_id: mine,
      epoch: my_epoch,
      expected: 0,
      daily_login: after,
      placed: [a_new_stack_of(item2: 83_615, bag_index: 0)],
      held_days: [],
    )
  let second =
    claim(
      store:,
      account:,
      character_id: theirs,
      epoch: their_epoch,
      expected: 0,
      daily_login: after,
      placed: [a_new_stack_of(item2: 83_615, bag_index: 0)],
      held_days: [],
    )
  let assert DailyLoginClaimed(made: [_], daily_login: _) = first
    as "the first claim wins"
  assert second == DailyLoginAlreadyClaimed(daily_login: after)
    as "the second claim finds claimed_through moved and answers the stored row"
  assert stacks_of(store:, character_id: mine) == [83_615]
    as "the first character holds its stack"
  assert stacks_of(store:, character_id: theirs) == []
    as "the second character got nothing"
  account_store_support.stop(store)
}

pub fn two_characters_of_an_account_count_one_day_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  assert loaded_login(store:, account:, character_id: mine)
    == store.no_daily_login
    as "an account with no row loads no day"
  let my_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: my_epoch,
      sequence: 1,
      daily_login: day_one,
    )
    == PlaceSaved
    as "the first character saves the day it counted"
  assert loaded_login(store:, account:, character_id: theirs) == day_one
    as "the second character of the account loads the same row, so it counts nothing"
  let their_epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(theirs),
    )
  assert save(
      store:,
      account:,
      character_id: theirs,
      epoch: their_epoch,
      sequence: 1,
      daily_login: day_one,
    )
    == PlaceSaved
    as "the second character saves the row it loaded"
  assert row_of(store:, account:) == Ok(day_one)
    as "the account still counts one login day"
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch: my_epoch,
      sequence: 2,
      daily_login: HeldDailyLogin(
        login_days: 0,
        streak: 0,
        last_login_day: 0,
        claimed_through: 0,
      ),
    )
    == PlaceSaved
    as "a character that never counted a day saves the empty row"
  assert row_of(store:, account:) == Ok(day_one) as "and the row is not lowered"
  account_store_support.stop(store)
}

pub fn login_days_survive_a_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert save(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      daily_login: two_days,
    )
    == PlaceSaved
  account_store_support.stop(store)
  let restarted = account_store_support.start_store_in(database:, pool_size: 2)
  assert loaded_login(store: restarted, account:, character_id: mine)
    == two_days
    as "a new store on the same database loads the counted days"
  account_store_support.stop(restarted)
}

pub fn a_held_milestone_day_is_kept_for_the_account_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let epoch =
    account_store_support.login_epoch(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  let tenth = HeldDailyLogin(10, 10, 20_211, 10)
  let assert DailyLoginClaimed(made: [], daily_login: _) =
    claim(
      store:,
      account:,
      character_id: mine,
      epoch:,
      expected: 0,
      daily_login: tenth,
      placed: [],
      held_days: [HeldDailyDay(login_day: 10, account_item_id: 187)],
    )
    as "a claim of a milestone day alone makes no stack"
  assert held_days_of(store:, account:)
    == [HeldDailyDay(login_day: 10, account_item_id: 187)]
    as "day 10 is kept as AccountItem 187 for the account"
  assert stacks_of(store:, character_id: mine) == []
    as "the character's bags hold nothing"
  assert stacks_of(store:, character_id: theirs) == []
    as "nor do the other character's"
  // The account's inventory list and the take that moves a held day into the bags are a later
  // step: no message the server sends lists the held days yet.
  account_store_support.stop(store)
}
