//// A character's experience on each of the four paths on the real store, against a migrated
//// database of the test's own (`test/support/database_support.gleam`). Expected values come from
//// these places.
//// - Fact `opcode.0x6bc` (reader `0x14008d480`; `CreatePlayerPath` `0x14056e070`): the client
////   keeps the experience of the path n (0 Soldier, 1 Settler, 2 Scientist, 3 Explorer) as a
////   signed 32-bit integer, so a total is 0 to 2,147,483,647 and the client derives the level
////   from it. A value the client cannot hold is never stored.
//// - `priv/migrations/0076_character_path_experience.sql`: four `bigint` columns, each 0 for a
////   row that is older than the columns and never null, each with a named check of that range. A
////   `bigint` is used because the store's driver sends an out-of-range value for an `integer`
////   column as its low 32 bits (2^32 + 5 would be stored as 5; measured on the dev database), so
////   only a wider column lets the check see the value that was sent.
//// - `save_place.sql`, `load_character.sql` and the contract in the doc comments of
////   `PathExperience`, `SavePlace`, `TurnInQuest` and `CharacterLoaded`
////   (`genesis_prime/platform/store/store`): the one fenced statement that saves the place writes
////   the four values with it, a save the fence refuses (an older login, or a save number not
////   above the stored one) writes none, a check that refuses a value is answered by its name
////   (`PlaceRefused`) and writes nothing of the save, and the turn-in's place save is the same
////   statement. The load answers the four stored values and does not change them.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/platform/store/store.{
  type AccountId, type PathExperience, type SessionEpoch, ForItems, ForMove,
  ForWorld, LoadCharacter, Move, NothingSaved, PathExperience, PlaceRefused,
  PlaceSaved, SavePlace, TurnedIn, World,
}
import gleam/list
import gleam/option.{None}
import platform/store/account_store_support.{type Store}
import support/place_support
import tools/owned_test

/// The most a path holds: the largest signed 32-bit integer.
const largest = 2_147_483_647

/// The paths in the order the client numbers them.
const paths = [0, 1, 2, 3]

/// The column of the path n of the character table.
fn column_of(path path: Int) -> String {
  case path {
    0 -> "soldier_experience"
    1 -> "settler_experience"
    2 -> "scientist_experience"
    _ -> "explorer_experience"
  }
}

/// The name of the check that refuses a value of the path n outside the client's range.
fn constraint_of(path path: Int) -> String {
  case path {
    0 -> "character_soldier_experience_is_in_range"
    1 -> "character_settler_experience_is_in_range"
    2 -> "character_scientist_experience_is_in_range"
    _ -> "character_explorer_experience_is_in_range"
  }
}

/// `experience` with the path n set to `value`.
fn with_path(
  experience experience: PathExperience,
  path path: Int,
  value value: Int,
) -> PathExperience {
  case path {
    0 -> PathExperience(..experience, soldier: value)
    1 -> PathExperience(..experience, settler: value)
    2 -> PathExperience(..experience, scientist: value)
    _ -> PathExperience(..experience, explorer: value)
  }
}

/// Four values that differ from each other and from the other rows of these tests.
const distinct =
  PathExperience(
    soldier: 1111,
    settler: 22_222,
    scientist: 333_333,
    explorer: 4_444_444,
  )

/// What a load of the character gave: the epoch it raised and the four values.
type Loaded {
  Loaded(epoch: SessionEpoch, path_experience: PathExperience)
}

fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> Loaded {
  let assert ForWorld(store.CharacterLoaded(
    session_epoch:,
    path_experience:,
    ..,
  )) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  Loaded(epoch: session_epoch, path_experience:)
}

/// A save of the character holding these values, under the login `epoch` and the save number
/// `sequence`.
fn saved(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: SessionEpoch,
  sequence sequence: Int,
  path_experience path_experience: PathExperience,
) -> store.MoveAnswer {
  let assert ForMove(answer) =
    account_store_support.ask(
      store:,
      request: Move(SavePlace(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        save_sequence: sequence,
        saved_at_unix_ms: 1_800_000_000_000,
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
        path_experience:,
        level: 1,
        quests: [],
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      )),
    )
    as "a save is answered with the answer of the move"
  answer
}

/// The four values the character's row holds, read from the table.
fn stored(
  store store: Store,
  character_id character_id: Int,
) -> PathExperience {
  let read = fn(path) {
    account_store_support.character_int(
      store:,
      column: column_of(path:),
      character_id:,
    )
  }
  PathExperience(
    soldier: read(0),
    settler: read(1),
    scientist: read(2),
    explorer: read(3),
  )
}

pub fn path_experience_is_saved_with_the_place_and_loaded_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, other) =
    account_store_support.two_characters(store:, class_id: 4)
  let rows = [
    distinct,
    PathExperience(soldier: 0, settler: 0, scientist: 0, explorer: 0),
    PathExperience(
      soldier: largest,
      settler: largest,
      scientist: largest,
      explorer: largest,
    ),
  ]
  list.each(rows, fn(row) {
    let held = loaded(store:, account:, character_id: mine)
    assert saved(
        store:,
        account:,
        character_id: mine,
        epoch: held.epoch,
        sequence: 1,
        path_experience: row,
      )
      == PlaceSaved
      as "a save of the held login in its first save number is stored"
    assert loaded(store:, account:, character_id: mine).path_experience == row
      as "the next load answers the four values the save stored, each on its own path"
    assert stored(store:, character_id: mine) == row
      as "and the table holds them in the column of their path"
  })
  assert loaded(store:, account:, character_id: other).path_experience
    == PathExperience(soldier: 0, settler: 0, scientist: 0, explorer: 0)
    as "a save of one character leaves the other's values as they were"
  account_store_support.stop(store)
}

pub fn a_character_with_no_saved_path_experience_loads_zero_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  list.each(paths, fn(path) {
    assert account_store_support.column_default_of(
        pool: store.pool,
        column: column_of(path:),
      )
      == #("0", "NO")
      as "migration 0076: every row older than the column took 0, which no row leaves null"
  })
  assert loaded(store:, account:, character_id: mine).path_experience
    == PathExperience(soldier: 0, settler: 0, scientist: 0, explorer: 0)
    as "a character made without the columns loads 0 on all four paths"
  account_store_support.stop(store)
}

pub fn a_negative_path_experience_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let held = loaded(store:, account:, character_id: mine)
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: held.epoch,
      sequence: 1,
      path_experience: distinct,
    )
    == PlaceSaved
    as "the values a refused save must leave are stored"
  list.each(paths, fn(path) {
    assert saved(
        store:,
        account:,
        character_id: mine,
        epoch: held.epoch,
        sequence: 2,
        path_experience: with_path(experience: distinct, path:, value: -1),
      )
      == PlaceRefused(constraint: constraint_of(path:))
      as "a value below 0 on the path is refused by that path's check, as a negative rested pool is"
    assert stored(store:, character_id: mine) == distinct
      as "and the refused save stored nothing, not the other three values either"
  })
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: held.epoch,
      sequence: 2,
      path_experience: distinct,
    )
    == PlaceSaved
    as "a save the checks accept is stored in the save number the refused ones left unused"
  account_store_support.stop(store)
}

pub fn a_path_experience_past_the_columns_range_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let held = loaded(store:, account:, character_id: mine)
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: held.epoch,
      sequence: 1,
      path_experience: distinct,
    )
    == PlaceSaved
    as "the values a refused save must leave are stored"
  // 2^31 is the first value the client cannot hold; 2^32 + 5 is one whose low 32 bits are 5,
  // which a driver that sends only the low bits would store as 5.
  list.each([2_147_483_648, 4_294_967_301], fn(value) {
    list.each(paths, fn(path) {
      assert saved(
          store:,
          account:,
          character_id: mine,
          epoch: held.epoch,
          sequence: 2,
          path_experience: with_path(experience: distinct, path:, value:),
        )
        == PlaceRefused(constraint: constraint_of(path:))
        as "a value past 2,147,483,647 on the path is refused by that path's check"
      assert stored(store:, character_id: mine) == distinct
        as "and nothing of it is stored: the low bits of the value are not kept"
    })
  })
  account_store_support.stop(store)
}

pub fn a_stale_epoch_saves_no_path_experience_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let older = loaded(store:, account:, character_id: mine)
  let held = loaded(store:, account:, character_id: mine)
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: held.epoch,
      sequence: 1,
      path_experience: distinct,
    )
    == PlaceSaved
    as "the login that holds the character stores its values"
  let theirs = PathExperience(soldier: 5, settler: 6, scientist: 7, explorer: 8)
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: older.epoch,
      sequence: 1,
      path_experience: theirs,
    )
    == NothingSaved
    as "a save under the epoch an older login held is refused by the fence"
  assert stored(store:, character_id: mine) == distinct
    as "and the stored values stay"
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: held.epoch,
      sequence: 1,
      path_experience: theirs,
    )
    == NothingSaved
    as "a retry of the save number the login already stored is refused too"
  assert stored(store:, character_id: mine) == distinct
    as "and the stored values stay after it"
  account_store_support.stop(store)
}

pub fn a_turn_in_saves_and_keeps_the_path_experience_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, other) =
    account_store_support.two_characters(store:, class_id: 4)
  let held = loaded(store:, account:, character_id: mine)
  let epoch = store.session_epoch_number(held.epoch)
  assert account_store_support.ask(
      store:,
      request: account_store_support.turn_in_request(
        account:,
        character_id: store.character_id(mine),
        epoch:,
        sequence: 1,
        quests: [],
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
        credits_held: 0,
        credits_after: 0,
        currencies: [],
        placed: [],
        reputations: [],
        account_currencies: [],
        achievements: [],
        path_experience: distinct,
      ),
    )
    == ForItems(TurnedIn(credits: 0, made: [], account_currencies: []))
    as "a turn-in that carries the four values is saved"
  assert stored(store:, character_id: mine) == distinct
    as "the turn-in's place save wrote the four values, each in the column of its path"
  assert loaded(store:, account:, character_id: mine).path_experience
    == distinct
    as "the next load answers the values the turn-in passed back"
  assert loaded(store:, account:, character_id: other).path_experience
    == PathExperience(soldier: 0, settler: 0, scientist: 0, explorer: 0)
    as "and the other character's values are as they were"
  account_store_support.stop(store)
}
