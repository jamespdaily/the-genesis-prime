//// The dungeon copy a saved place lies in, on the real store against a migrated database of the
//// test's own: a place save writes it with the place, in one statement, and a load reads it
//// back. Expected values come from these places.
//// - The issue's decision: a copy's instance is the character's id alone and the group's id
////   below zero in a group, and a place outside a dungeon keeps none.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/store/store.{CharacterLoaded, ForMove, PlaceSaved}
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support
import support/character_support
import support/place_support
import tools/owned_test

fn in_kel_voreth(x: Float) -> Place {
  // Values a 32-bit column holds exactly.
  place_support.at(
    world_id: 1336,
    world_zone_id: 1662,
    x:,
    y: -873.75,
    z: 64.875,
  )
}

fn outside() -> Place {
  place_support.at(world_id: 22, world_zone_id: 2, x: 1.0, y: 2.0, z: 3.0)
}

pub fn a_saved_place_keeps_the_copy_it_lies_in_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 7)
  let load = fn() {
    let assert CharacterLoaded(character:, session_epoch:, copy:, ..) =
      account_store_support.load_character(
        store:,
        account:,
        character_id: store.character_id(mine),
      )
      as "the character loads"
    #(session_epoch, #(character.place, copy))
  }
  assert load().1.1 == None as "a new character is in no copy"
  // Each load takes the character for a new login, whose saves are numbered from 1.
  let save = fn(place: Place, copy: Option(Int)) {
    let epoch = load().0
    let assert store.Move(store.SavePlace(..) as asked) =
      account_store_support.save_at_a_spot(
        account:,
        character_id: mine,
        epoch:,
        sequence: 1,
        saved_at_unix_ms: 0,
        rest_experience: 0,
        path_experience: character_support.no_path_experience,
      )
      as "a save is a move"
    assert account_store_support.ask(
        store:,
        request: store.Move(store.SavePlace(..asked, place:, copy:)),
      )
      == ForMove(PlaceSaved)
    load().1
  }
  list.each(
    [
      #(in_kel_voreth(1.0), Some(mine), "the player's own copy"),
      #(in_kel_voreth(2.0), Some(-5_000_000_001), "a group's copy"),
      #(outside(), None, "the open world, after the move out of the copy"),
      #(in_kel_voreth(3.0), Some(-6), "back in a copy"),
    ],
    fn(row) {
      let #(place, copy, why) = row
      assert save(place, copy) == #(Some(place), copy) as why
    },
  )
  account_store_support.stop(store)
}
