//// The character's rested pool and the time of its last save on the real store, against a
//// migrated database of the test's own (`test/support/database_support.gleam`). Expected values
//// come from these places.
//// - `priv/migrations/0071_character_rest_experience.sql`: a `rest_experience` column of 0 and a
////   `last_saved_at` column of the database's own `now()`, neither null, so a row that is older
////   than the columns holds an empty pool and counts its time away from the migration.
//// - `load_character.sql`, `create_character.sql`, `save_place.sql` and the store's contract in
////   the doc comments of `CharacterLoaded.saved_at_unix_ms`, `CreateCharacter` and `SavePlace`
////   (`genesis_prime/platform/store/store`): the create writes the time it is given as the
////   first time of the last save; the load answers the time of the last save in Unix
////   milliseconds and does not move it; the one
////   fenced statement that saves the place writes the pool and the time it is given together, and
////   a save the fence refuses (an older login, or a save number not above the stored one) writes
////   neither.
//// - The marked guess that the time away is measured from the last save: bezgelor's design, which
////   the client has no rule for.
//// The bounds below leave room for the seconds a slow machine spends between the statements; a
//// time the database made itself is never compared for equality.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/platform/store/store.{
  type AccountId, type SessionEpoch, CharacterCreated, ForMove, ForWorld,
  LoadCharacter, Move, NothingSaved, PlaceSaved, SavePlace, World,
}
import gleam/option.{None}
import platform/store/account_store_support.{type Store}
import support/character_support
import support/place_support
import tools/owned_test

/// The seconds slower than the time asked for that a step may be, in these tests' bounds.
const slack = 600

/// The time a save of these tests is given, in Unix milliseconds, with a millisecond part that
/// shows the time is kept to the millisecond.
const given_time = 1_800_000_123_457

/// The time of a save a fence refuses, which no load may answer.
const refused_time = 1_900_000_000_000

/// The time a second create of a test is given, in Unix milliseconds, earlier than `given_time`
/// and with its own millisecond part.
const second_time = 1_700_000_000_999

/// What a load of the character gave: the epoch it raised, the pool and the time of the last
/// save in Unix milliseconds.
type Loaded {
  Loaded(epoch: SessionEpoch, rest_experience: Int, saved_at_unix_ms: Int)
}

fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> Loaded {
  let assert ForWorld(store.CharacterLoaded(
    session_epoch:,
    rest_experience:,
    saved_at_unix_ms:,
    ..,
  )) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  Loaded(epoch: session_epoch, rest_experience:, saved_at_unix_ms:)
}

/// A save of the character holding this pool, at `saved_at_unix_ms`, under the login `epoch` and
/// the save number `sequence`.
fn saved(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: SessionEpoch,
  sequence sequence: Int,
  saved_at_unix_ms saved_at_unix_ms: Int,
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
        saved_at_unix_ms:,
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
        path_experience: character_support.no_path_experience,
        level: 1,
        quests: [],
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      )),
    )
    as "a save is answered with the answer of the move"
  answer
}

/// Whether the time `saved_at_unix_ms` is `seconds_ago` seconds before the machine's clock, or
/// up to the slack more.
fn saved_ago(
  saved_at_unix_ms saved_at_unix_ms: Int,
  seconds_ago seconds_ago: Int,
) -> Bool {
  let away =
    { account_store_support.machine_unix_ms() - saved_at_unix_ms } / 1000
  away >= seconds_ago && away < seconds_ago + slack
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
  assert saved_ago(held.saved_at_unix_ms, seconds_ago: 7200)
    as "and its time away counts from the migration's time, two hours back"
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: held.epoch,
      sequence: 1,
      saved_at_unix_ms: given_time,
      rest_experience: 321,
    )
    == PlaceSaved
    as "its first save stores a pool"
  assert loaded(store:, account:, character_id: mine).rest_experience == 321
    as "and the next load answers with the pool the save stored"
  account_store_support.stop(store)
}

pub fn the_load_returns_the_time_of_the_last_save_as_the_save_was_given_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let first = loaded(store:, account:, character_id: mine)
  assert saved_ago(first.saved_at_unix_ms, seconds_ago: 0)
    as "a character made just now was last saved just now"
  account_store_support.set_saved_back(
    pool: store.pool,
    character_id: mine,
    seconds: 3600,
  )
  let again = loaded(store:, account:, character_id: mine)
  assert saved_ago(again.saved_at_unix_ms, seconds_ago: 3600)
    as "the load answers the time of the last save: an hour back"
  let once_more = loaded(store:, account:, character_id: mine)
  assert once_more.saved_at_unix_ms == again.saved_at_unix_ms
    as "the load did not move the time"
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: once_more.epoch,
      sequence: 1,
      saved_at_unix_ms: given_time,
      rest_experience: 100,
    )
    == PlaceSaved
    as "a save of the held login in the next save number is stored"
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: once_more.epoch,
      sequence: 1,
      saved_at_unix_ms: refused_time,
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
      saved_at_unix_ms: refused_time,
      rest_experience: 999,
    )
    == NothingSaved
    as "a save of an older login is refused by the fence"
  let last = loaded(store:, account:, character_id: mine)
  assert last.saved_at_unix_ms == given_time
    as "the load answers the time the one stored save was given, to the millisecond, and no refused save moved it"
  assert last.rest_experience == 100
    as "and the pool beside it, which no refused save changed"
  account_store_support.stop(store)
}

pub fn a_character_is_created_with_the_saved_time_it_is_given_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let created = fn(name: String, saved_at_unix_ms: Int) -> Int {
    let assert CharacterCreated(character_id:) =
      account_store_support.create_saved_at(
        store:,
        account:,
        character: account_store_support.a_new_character(name),
        slots: 2,
        saved_at_unix_ms:,
      )
      as "a create with a free slot is stored"
    store.character_id_number(character_id)
  }
  let first = created("Ab Cd", given_time)
  let second = created("Ef Gh", second_time)
  assert loaded(store:, account:, character_id: first).saved_at_unix_ms
    == given_time
    as "a character created with a time loads with that time, to the millisecond, not the database's own"
  assert loaded(store:, account:, character_id: second).saved_at_unix_ms
    == second_time
    as "a second create with another time loads with its own"
  assert loaded(store:, account:, character_id: first).rest_experience == 0
    as "a created character holds an empty pool, as the column's default gives"
  account_store_support.stop(store)
}
