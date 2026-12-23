//// The place a player left for a plot, on the real store against a migrated database of the
//// test's own: a place save writes it with the place, in one statement, and a load reads it
//// back. Expected values come from these places.
//// - `save_place.sql`: a save writes only under the current login and a save number above the
////   last one stored for it, so a save it refuses writes neither place.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/store/store.{
  CharacterLoaded, ForMove, NothingSaved, PlaceSaved,
}
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support
import support/character_support
import support/place_support
import tools/owned_test

fn plot() -> Place {
  place_support.at(
    world_id: 1229,
    world_zone_id: 1136,
    x: 1573.5,
    y: -708.0,
    z: 1322.5,
  )
}

fn elsewhere() -> Place {
  place_support.at(world_id: 22, world_zone_id: 2, x: 1.0, y: 2.0, z: 3.0)
}

pub fn a_place_save_writes_the_return_place_with_it_and_an_old_login_writes_neither_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 7)
  // A load is the login a save is made under.
  let load = fn() {
    let assert CharacterLoaded(character:, session_epoch:, return_place:, ..) =
      account_store_support.load_character(
        store:,
        account:,
        character_id: store.character_id(mine),
      )
      as "the character loads"
    #(session_epoch, #(character.place, return_place))
  }
  let save = fn(epoch, sequence, place: Place, return_place: Option(Place)) {
    let assert store.Move(store.SavePlace(..) as asked) =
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
      request: store.Move(store.SavePlace(..asked, place:, return_place:)),
    )
  }
  let #(first, pair) = load()
  assert pair.1 == None as "a new character has left no place"
  assert save(first, 1, plot(), Some(place_support.left_for_a_plot()))
    == ForMove(PlaceSaved)
  let #(_, pair) = load()
  assert pair == #(Some(plot()), Some(place_support.left_for_a_plot()))
    as "one save writes both places"
  assert save(first, 2, elsewhere(), Some(elsewhere())) == ForMove(NothingSaved)
    as "a save of the login before writes nothing"
  let #(third, pair) = load()
  assert pair == #(Some(plot()), Some(place_support.left_for_a_plot()))
    as "neither place changed"
  assert save(third, 5, plot(), Some(place_support.left_for_a_plot()))
    == ForMove(PlaceSaved)
  assert save(third, 4, elsewhere(), Some(elsewhere())) == ForMove(NothingSaved)
    as "a lower save number writes nothing"
  let #(fourth, pair) = load()
  assert pair == #(Some(plot()), Some(place_support.left_for_a_plot()))
    as "neither place changed"
  assert save(fourth, 1, elsewhere(), None) == ForMove(PlaceSaved)
  let #(_, pair) = load()
  assert pair == #(Some(elsewhere()), None)
    as "a save with no return place writes none"
  account_store_support.stop(store)
}
