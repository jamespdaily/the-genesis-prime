//// The character's rested pool and the time of its last save on the real store, against a
//// migrated database of the test's own (`test/support/database_support.gleam`). Expected values
//// come from these places.
//// - `priv/migrations/0071_character_rest_experience.sql`: a `rest_experience` column of 0 and a
////   `last_saved_at` column of the database's own `now()`, neither null, so a row that is older
////   than the columns holds an empty pool and counts its time away from the migration.
//// - `load_character.sql`, `save_place.sql` and the store's contract in the doc comments of
////   `CharacterLoaded.seconds_since_save` and `SavePlace` (`genesis_prime/platform/store/store`):
////   the load answers the whole seconds from the last save to the database's own clock and does not
////   move that time; the one fenced statement that saves the place writes the pool and the time
////   together, and a save the fence refuses (an older login, or a save number not above the stored
////   one) writes neither.
//// - The marked guess that the time away is measured from the last save: bezgelor's design, which
////   the client has no rule for (the issue's decisions).
//// The bounds below leave room for the seconds a slow machine spends between the statements; a
//// test never compares a time for equality.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/platform/store/store.{
  type AccountId, type SessionEpoch, ForMove, ForWorld, LoadCharacter, Move,
  NothingSaved, PlaceSaved, SavePlace, World,
}
import gleam/option.{None}
import platform/store/account_store_support.{type Store}
import support/place_support
import tools/owned_test

/// The seconds slower than the time asked for that a step may be, in these tests' bounds.
const slack = 600

/// What a load of the character gave: the epoch it raised, the pool and the seconds since the
/// last save.
type Loaded {
  Loaded(epoch: SessionEpoch, rest_experience: Int, seconds_since_save: Int)
}

fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> Loaded {
  let assert ForWorld(store.CharacterLoaded(
    session_epoch:,
    rest_experience:,
    seconds_since_save:,
    ..,
  )) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  Loaded(epoch: session_epoch, rest_experience:, seconds_since_save:)
}

/// A save of the character holding this pool, under the login `epoch` and the save number
/// `sequence`.
fn saved(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: SessionEpoch,
  sequence sequence: Int,
  rest_experience rest_experience: Int,
) -> store.MoveAnswer {
  let assert ForMove(answer) =
    account_store_support.ask(
      store:,
      request: Move(SavePlace(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        save_sequence: sequence,
        place: place_support.at(
          world_id: 3460,
          world_zone_id: 6009,
          x: 10.0,
          y: 20.0,
          z: 30.0,
        ),
        health: None,
        experience: 0,
        rest_experience:,
        level: 1,
        quests: [],
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      )),
    )
    as "a save is answered with the answer of the move"
  answer
}

/// Whether `seconds` is at least `least` and less than `least` and the slack.
fn near(seconds seconds: Int, least least: Int) -> Bool {
  seconds >= least && seconds < least + slack
}

pub fn a_character_saved_before_the_pool_existed_loads_with_an_empty_pool_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  assert account_store_support.column_default_of(
      pool: store.pool,
      column: "rest_experience",
    )
    == #("0", "NO")
    as "migration 0071: every row older than the column took the pool 0, which no row leaves null"
  assert account_store_support.column_default_of(
      pool: store.pool,
      column: "last_saved_at",
    )
    == #("now()", "NO")
    as "migration 0071: every row older than the column took the database's own time of the migration"
  // A row nothing has saved since the columns were added: the migration's time, which this sets
  // two hours back to stand for a migration run two hours ago.
  account_store_support.set_saved_back(
    pool: store.pool,
    character_id: mine,
    seconds: 7200,
  )
  let held = loaded(store:, account:, character_id: mine)
  assert held.rest_experience == 0
    as "a character from before the pool existed loads with an empty pool"
  assert near(held.seconds_since_save, least: 7200)
    as "and its time away counts from the migration's time, two hours back"
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: held.epoch,
      sequence: 1,
      rest_experience: 321,
    )
    == PlaceSaved
    as "its first save stores a pool"
  assert loaded(store:, account:, character_id: mine).rest_experience == 321
    as "and the next load answers with the pool the save stored"
  account_store_support.stop(store)
}

pub fn the_load_returns_the_seconds_since_the_last_save_from_the_database_clock_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let first = loaded(store:, account:, character_id: mine)
  assert first.seconds_since_save < slack
    as "a character made just now was last saved just now"
  account_store_support.set_saved_back(
    pool: store.pool,
    character_id: mine,
    seconds: 3600,
  )
  let again = loaded(store:, account:, character_id: mine)
  assert near(again.seconds_since_save, least: 3600)
    as "the load answers the whole seconds from the last save to the database's clock: an hour"
  assert near(
    account_store_support.rest_row_of(pool: store.pool, character_id: mine).1,
    least: 3600,
  )
    as "the load did not move the time"
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: again.epoch,
      sequence: 1,
      rest_experience: 100,
    )
    == PlaceSaved
    as "a save of the held login in the next save number is stored"
  let #(pool, seconds) =
    account_store_support.rest_row_of(pool: store.pool, character_id: mine)
  assert seconds < slack
    as "a save moves the last save to the database's own now"
  assert pool == 100 as "and stores the pool beside it"
  account_store_support.set_saved_back(
    pool: store.pool,
    character_id: mine,
    seconds: 3600,
  )
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: again.epoch,
      sequence: 1,
      rest_experience: 999,
    )
    == NothingSaved
    as "a save number that is not above the stored one is refused by the fence"
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: first.epoch,
      sequence: 2,
      rest_experience: 999,
    )
    == NothingSaved
    as "a save of an older login is refused by the fence"
  let #(pool, seconds) =
    account_store_support.rest_row_of(pool: store.pool, character_id: mine)
  assert near(seconds, least: 3600)
    as "a refused save does not move the last save"
  assert pool == 100 as "and does not change the pool"
  account_store_support.stop(store)
}
