//// The active action set on the real store against a migrated database of the test's own: a
//// place save writes `character.active_action_set` and a load reads it back. The client numbers
//// its four sets 0 to 3 (`opcode.0x174`, three bits, `0x1403cd800`), and a character saved
//// before the column is on set 0.

import genesis_prime/platform/store/store.{CharacterLoaded, ForMove}
import platform/store/account_store_support
import support/character_support
import tools/owned_test

pub fn the_active_set_is_saved_with_the_place_and_loaded_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 7)
  // A load is the login a save is made under, and reads the active set.
  let load = fn() {
    let assert CharacterLoaded(session_epoch:, action_sets:, ..) =
      account_store_support.load_character(
        store:,
        account:,
        character_id: store.character_id(mine),
      )
      as "the character loads"
    #(session_epoch, action_sets.active)
  }
  // A save of the login on set `active`, under the save number.
  let save = fn(epoch, sequence, active) {
    let assert store.Move(store.SavePlace(..) as place) =
      account_store_support.save_at_a_spot(
        account:,
        character_id: mine,
        epoch:,
        sequence:,
        saved_at_unix_ms: 0,
        rest_experience: 0,
        path_experience: character_support.no_path_experience,
      )
      as "a save is a move"
    account_store_support.ask(
      store:,
      request: store.Move(
        store.SavePlace(
          ..place,
          action_sets: store.ActionSets(..place.action_sets, active:),
        ),
      ),
    )
  }
  let #(first, active) = load()
  assert active == 0 as "a character starts on set 0"
  assert save(first, 1, 2) == ForMove(store.PlaceSaved)
  let #(second, active) = load()
  assert active == 2
  assert save(second, 2, 1) == ForMove(store.PlaceSaved)
  let #(_, active) = load()
  assert active == 1
  account_store_support.stop(store)
}
