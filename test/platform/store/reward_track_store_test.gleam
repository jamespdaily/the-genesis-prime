//// The held reward tracks on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - `priv/migrations/0059_character_reward_track.sql`: one row for each character and reward
////   track, deleted with the character, with a check on each of the three numbers.
//// - The limits are the client's: a RewardTrack id is 14 bits and not 0 (0x7CD reads it in 14 bits and
////   `opcode.0x7d0` takes 0 as "every track"), the points are one 32-bit word, and the
////   claimed mask is the 10 bits of the at most ten milestones (0x1404d2150).
//// - The store's contract in the doc comments of `CharacterLoaded`
////   (`genesis_prime/platform/store/store`): the rows come back ordered by track.

import genesis_prime/platform/store/store.{
  type AccountId, CharacterLoaded, ForWorld, HeldRewardTrack, LoadCharacter,
  World,
}
import gleam/dynamic/decode
import gleam/list
import gleam/result
import platform/store/account_store_support.{type Store}
import pog
import support/character_support
import tools/owned_test

fn characters(store store: Store) -> #(AccountId, Int, Int) {
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let insert = fn(name) {
    character_support.insert(
      pool: store.pool,
      account:,
      name:,
      class_id: 1,
      path: 2,
    )
  }
  #(account, insert("Zed Qu"), insert("Abe Cd"))
}

/// A row planted in the table, or the error the database gave.
fn plant(
  store store: Store,
  character_id character_id: Int,
  reward_track_id reward_track_id: Int,
  points points: Int,
  claimed_mask claimed_mask: Int,
) -> Result(Nil, pog.QueryError) {
  pog.query(
    "insert into character_reward_track (character_id, reward_track_id, points, claimed_mask) values ($1, $2, $3, $4)",
  )
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(reward_track_id))
  |> pog.parameter(pog.int(points))
  |> pog.parameter(pog.int(claimed_mask))
  |> pog.execute(store.pool)
  |> result.replace(Nil)
}

/// The held tracks a load of the character gives.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> List(store.HeldRewardTrack) {
  let assert ForWorld(CharacterLoaded(reward_tracks:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  reward_tracks
}

pub fn the_reward_track_table_keeps_its_checks_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) = characters(store:)
  // The row planted as (track, points, claimed mask), the check that refuses it and why.
  let refused = [
    #(
      0,
      0,
      0,
      "character_reward_track_id_in_range",
      "id 0 is every track in 0x7D0",
    ),
    #(
      16_384,
      0,
      0,
      "character_reward_track_id_in_range",
      "the id is 14 bits (0x14008fcb0): 16384 does not fit",
    ),
    #(
      4,
      -1,
      0,
      "character_reward_track_points_in_range",
      "points are a 32-bit unsigned word: below 0",
    ),
    #(
      4,
      4_294_967_296,
      0,
      "character_reward_track_points_in_range",
      "points are a 32-bit unsigned word: above 4294967295",
    ),
    #(
      4,
      0,
      1024,
      "character_reward_track_claimed_mask_in_range",
      "the mask holds the at most ten milestones, 10 bits: 1023 is the most",
    ),
  ]
  list.each(refused, fn(row) {
    let #(track, points, mask, constraint, why) = row
    let assert Error(pog.ConstraintViolated(constraint: given, ..)) =
      plant(
        store:,
        character_id: mine,
        reward_track_id: track,
        points:,
        claimed_mask: mask,
      )
      as why
    assert given == constraint as why
  })
  assert loaded(store:, account:, character_id: mine) == []
    as "a refused row stores nothing, and a character with no row loads an empty list"
  // The edges the checks allow.
  assert plant(
      store:,
      character_id: mine,
      reward_track_id: 16_383,
      points: 4_294_967_295,
      claimed_mask: 1023,
    )
    == Ok(Nil)
    as "the most each number holds"
  assert plant(
      store:,
      character_id: theirs,
      reward_track_id: 4,
      points: 7,
      claimed_mask: 0,
    )
    == Ok(Nil)
    as "another character's row"
  assert loaded(store:, account:, character_id: mine)
    == [
      HeldRewardTrack(
        reward_track_id: 16_383,
        points: 4_294_967_295,
        claimed_mask: 1023,
      ),
    ]
    as "two characters keep separate rows"
  assert loaded(store:, account:, character_id: theirs)
    == [HeldRewardTrack(reward_track_id: 4, points: 7, claimed_mask: 0)]
    as "and each sees only its own"
  assert pog.query("delete from character where character_id = $1")
    |> pog.parameter(pog.int(mine))
    |> pog.execute(store.pool)
    |> result.is_ok
  let assert Ok(counted) =
    pog.query(
      "select count(*) from character_reward_track where character_id = $1",
    )
    |> pog.parameter(pog.int(mine))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the table is there to count"
  assert counted.rows == [0] as "deleting a character deletes its rows"
  assert loaded(store:, account:, character_id: theirs)
    == [HeldRewardTrack(reward_track_id: 4, points: 7, claimed_mask: 0)]
    as "deleting a character leaves the others' rows"
  account_store_support.stop(store)
}

pub fn reward_tracks_load_with_the_character_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) = characters(store:)
  assert plant(
      store:,
      character_id: mine,
      reward_track_id: 5,
      points: 2500,
      claimed_mask: 3,
    )
    == Ok(Nil)
  assert plant(
      store:,
      character_id: mine,
      reward_track_id: 4,
      points: 1500,
      claimed_mask: 1,
    )
    == Ok(Nil)
  assert loaded(store:, account:, character_id: mine)
    == [
      HeldRewardTrack(reward_track_id: 4, points: 1500, claimed_mask: 1),
      HeldRewardTrack(reward_track_id: 5, points: 2500, claimed_mask: 3),
    ]
    as "the rows come back in the Loaded answer ordered by track, whatever order they were stored in"
  account_store_support.stop(store)
}
