//// A character's path mission progress on the real store, against a migrated database of the
//// test's own (`test/support/database_support.gleam`). Expected values come from these places.
//// - `opcode.0x6b5`, `opcode.0x6bb` (reader `0x14008d580`): one mission is its id in 15 bits,
////   completed in one bit and two 32-bit words, so a row whose id is outside 1 to 32,767 or
////   whose word is outside 0 to 4,294,967,295 could never be sent and is refused by a named
////   check.
//// - `opcode.0x6bc` (`CreatePlayerPath` `0x14056e070`): the client keeps one experience total
////   for each path, so a completion's row and the total it gives are written together.
//// - The contract of `SavePathMissions` in `genesis_prime/platform/store/store`: only the
////   current login writes, a repeat changes nothing, and the load answers the stored rows.

import genesis_prime/platform/store/store.{
  type AccountId, type HeldPathMission, type PathExperience, type SessionEpoch,
  ForPathMissions, HeldPathMission, PathExperience,
}
import gleam/dynamic/decode
import gleam/list
import platform/store/account_store_support.{type Store}
import pog
import tools/owned_test

const nothing_earned =
  PathExperience(soldier: 0, settler: 0, scientist: 0, explorer: 0)

const completion_earned =
  PathExperience(soldier: 25, settler: 0, scientist: 0, explorer: 0)

fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(SessionEpoch, PathExperience, List(HeldPathMission)) {
  let assert store.CharacterLoaded(
    session_epoch:,
    path_experience:,
    path_missions:,
    ..,
  ) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
    as "the account has the character"
  #(session_epoch, path_experience, path_missions)
}

fn saved(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: SessionEpoch,
  missions missions: List(HeldPathMission),
  path_experience path_experience: PathExperience,
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: store.PathMissions(store.SavePathMissions(
      account_id: account,
      character_id: store.character_id(character_id),
      session_epoch: epoch,
      missions:,
      path_experience:,
    )),
  )
}

/// The rows and the four totals the database holds for the character.
fn stored(
  store store: Store,
  character_id character_id: Int,
) -> #(List(HeldPathMission), PathExperience) {
  let assert Ok(returned) =
    pog.query(
      "select path_mission_id, completed, objective_word, state_word from character_path_mission where character_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use path_mission_id <- decode.field(0, decode.int)
      use completed <- decode.field(1, decode.bool)
      use objective_word <- decode.field(2, decode.int)
      use state_word <- decode.field(3, decode.int)
      decode.success(HeldPathMission(
        path_mission_id:,
        completed:,
        objective_word:,
        state_word:,
      ))
    })
    |> pog.execute(store.pool)
    as "the mission rows were read"
  let total = fn(column) {
    account_store_support.character_int(store:, column:, character_id:)
  }
  #(
    returned.rows,
    PathExperience(
      soldier: total("soldier_experience"),
      settler: total("settler_experience"),
      scientist: total("scientist_experience"),
      explorer: total("explorer_experience"),
    ),
  )
}

pub fn a_completion_writes_the_row_and_the_totals_together_for_the_current_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, other) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(old_epoch, _, _) = loaded(store:, account:, character_id: mine)
  let #(epoch, _, _) = loaded(store:, account:, character_id: mine)
  let completion = [
    HeldPathMission(
      path_mission_id: 1790,
      completed: True,
      objective_word: 1,
      state_word: 0,
    ),
    HeldPathMission(
      path_mission_id: 32_767,
      completed: False,
      objective_word: 4_294_967_295,
      state_word: 4_294_967_295,
    ),
  ]
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch: old_epoch,
      missions: completion,
      path_experience: completion_earned,
    )
    == ForPathMissions(store.PathMissionsNotHeld)
    as "an older login writes neither the rows nor the totals"
  assert stored(store:, character_id: mine) == #([], nothing_earned)
  let other_account =
    account_store_support.insert_account(store:, login_name: "other-path")
  assert saved(
      store:,
      account: other_account,
      character_id: mine,
      epoch:,
      missions: completion,
      path_experience: completion_earned,
    )
    == ForPathMissions(store.PathMissionsNotHeld)
    as "another account writes neither"
  assert stored(store:, character_id: mine) == #([], nothing_earned)
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch:,
      missions: completion,
      path_experience: completion_earned,
    )
    == ForPathMissions(store.PathMissionsSaved)
  assert stored(store:, character_id: mine) == #(completion, completion_earned)
    as "the current login writes the rows and the totals"
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch:,
      missions: completion,
      path_experience: completion_earned,
    )
    == ForPathMissions(store.PathMissionsAlreadyStored)
    as "a repeat changes nothing"
  let row = fn(id, word) {
    HeldPathMission(
      path_mission_id: id,
      completed: True,
      objective_word: word,
      state_word: 0,
    )
  }
  list.each(
    [
      #(row(0, 1), "character_path_mission_id_in_range"),
      #(row(32_768, 1), "character_path_mission_id_in_range"),
      #(
        row(1792, 4_294_967_296),
        "character_path_mission_objective_word_in_range",
      ),
      #(
        HeldPathMission(..row(1792, 1), state_word: 4_294_967_296),
        "character_path_mission_state_word_in_range",
      ),
    ],
    fn(case_) {
      let #(refused, constraint) = case_
      assert saved(
          store:,
          account:,
          character_id: mine,
          epoch:,
          missions: [refused],
          path_experience: PathExperience(..completion_earned, soldier: 50),
        )
        == ForPathMissions(store.PathMissionsRefused(constraint:))
        as constraint
      assert stored(store:, character_id: mine)
        == #(completion, completion_earned)
        as { constraint <> ": neither the row nor the total is written" }
    },
  )
  let #(_, path_experience, path_missions) =
    loaded(store:, account:, character_id: mine)
  assert #(path_missions, path_experience) == #(completion, completion_earned)
    as "the next login loads them"
  assert loaded(store:, account:, character_id: other).2 == []
    as "the other character holds no row"
  account_store_support.stop(store)
}

pub fn a_place_save_sent_before_a_completion_does_not_lower_its_total_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _, _) = loaded(store:, account:, character_id: mine)
  let completion = [
    HeldPathMission(
      path_mission_id: 1790,
      completed: True,
      objective_word: 1,
      state_word: 0,
    ),
  ]
  assert saved(
      store:,
      account:,
      character_id: mine,
      epoch:,
      missions: completion,
      path_experience: completion_earned,
    )
    == ForPathMissions(store.PathMissionsSaved)
  // A retry of a periodic save sends the request made before the completion: its save number
  // is still the newest, since the mission's statement raises none, and it holds the old total.
  assert account_store_support.saved_at_a_spot(
      store:,
      account:,
      character_id: mine,
      epoch:,
      sequence: 1,
      saved_at_unix_ms: 1_800_000_000_000,
      rest_experience: 0,
      path_experience: nothing_earned,
    )
    == store.PlaceSaved
    as "the place is stored"
  assert stored(store:, character_id: mine) == #(completion, completion_earned)
    as "and the total the completion stored stays"
  account_store_support.stop(store)
}
