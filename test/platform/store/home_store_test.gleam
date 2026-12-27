//// The reads of another player's home on the real store, against a migrated database of the
//// test's own (`test/support/database_support.gleam`). Expected values come from these places.
//// - `priv/migrations/0113_residence_decor.sql`: a decor in the crate is type 0; a placed one is
////   4, 6 or 8.
//// - `priv/migrations/0121_residence_plug.sql`: the house plot's plug is index 0 of
////   `residence_plug`.
//// - `priv/migrations/0074`: an ignore entry is `friendship_type` 1, and a friend is 0.
//// - `priv/migrations/0005`: two names that differ only in case are one name.

import genesis_prime/character/character_name
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/data/table/id.{HousingDecorInfoId}
import genesis_prime/platform/store/store.{
  type HeldDecor, ByCharacter, ByName, ByResidence, Decor, DecorPosition,
  DecorRotation, DecorSaved, EveryRow, FindHome, ForDecor, ForHomes,
  ForResidence, FreeDecor, Home, HomeFound, HomeRead, Homes, HousedResidence,
  NewDecor, NoHome, NoOwner, OnlyRows, Placement, ReadHome, ResidenceSettled,
  SaveDecor, SaveHousePlug, SettleCharacter,
}
import gleam/option.{None, Some}
import platform/store/account_store_support.{type Store}
import platform/store/craft_store_support
import tools/owned_test

const the_property = 35

const house_plug = 296

fn homes(store: Store, request: store.HomeRequest) -> store.HomeAnswer {
  let assert ForHomes(answer) =
    account_store_support.ask(store:, request: Homes(request))
    as "a read of a home is answered for homes"
  answer
}

fn decor(placed: Bool) -> store.NewDecor {
  NewDecor(
    housing_decor_info_id: HousingDecorInfoId(27),
    color_shift_id: 0,
    placed: case placed {
      False -> None
      True ->
        Some(Placement(
          placed_type: FreeDecor,
          mannequin_word: 0,
          plot_index: 0,
          scale: 1.0,
          position: DecorPosition(x: 1.0, y: 0.0, z: 0.0),
          rotation: DecorRotation(x: 0.0, y: 0.0, z: 0.0, w: 1.0),
          parent_decor_id: None,
        ))
    },
  )
}

fn friendship(
  store: Store,
  character: Int,
  other: Int,
  friendship_type: Int,
) -> Nil {
  craft_store_support.seed(
    pool: store.pool,
    sql: "insert into character_friendship (character_id, other_character_id, friendship_type) values ($1, $2, $3) on conflict (character_id, other_character_id) do update set friendship_type = $3",
    params: [character, other, friendship_type],
  )
}

pub fn a_home_is_found_by_name_character_or_id_test() {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  // The owner is "Zed Qu", the reader "Abe Cd", who holds no home.
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let owner = store.character_id(mine)
  let reader = store.character_id(theirs)
  let epoch =
    account_store_support.login_epoch(store:, account:, character_id: owner)
  let assert ForResidence(ResidenceSettled(residence:)) =
    account_store_support.ask(
      store:,
      request: store.Residence(SettleCharacter(
        account_id: account,
        character_id: owner,
        session_epoch: epoch,
        housing_property_info_id: the_property,
      )),
    )
  let residence_id = residence.residence_id
  let assert ForDecor(DecorSaved(added: [standing, crated])) =
    account_store_support.ask(
      store:,
      request: Decor(
        SaveDecor(
          account_id: account,
          character_id: owner,
          session_epoch: epoch,
          residence_id:,
          added: [decor(True), decor(False)],
          changed: [],
          removed: [],
          currencies: [],
          account_currencies: [],
        ),
      ),
    )
    as "a placed decor and a crated one"
  let assert ForDecor(DecorSaved(..)) =
    account_store_support.ask(
      store:,
      request: Decor(
        SaveHousePlug(
          account_id: account,
          character_id: owner,
          session_epoch: epoch,
          residence_id:,
          plot_index: 0,
          known: None,
          plug: Some(house_plug),
          changed: [],
          currencies: [],
        ),
      ),
    )
    as "the house stands"
  let home =
    Home(
      residence: HousedResidence(residence_id, the_property, house_plug),
      owner:,
      owner_name: "Zed Qu",
    )
  let find = fn(by) { homes(store, FindHome(by:, reader:)) }
  let by_name = ByName(folded: character_name.fold(name: "ZED qu"))

  assert find(by_name)
    == HomeFound(
      home:,
      ignored: False,
      level: residence_privacy_level.Public,
      link: None,
    )
    as "another case"
  assert find(ByCharacter(owner))
    == HomeFound(
      home:,
      ignored: False,
      level: residence_privacy_level.Public,
      link: None,
    )
  assert find(ByResidence(residence_id))
    == HomeFound(
      home:,
      ignored: False,
      level: residence_privacy_level.Public,
      link: None,
    )
  assert find(ByName(folded: character_name.fold(name: "No One"))) == NoOwner
  assert find(ByCharacter(store.character_id(999_999))) == NoOwner
  assert find(ByResidence(residence_id + 100)) == NoOwner
  assert find(ByCharacter(reader)) == NoHome(owner_name: "Abe Cd")

  friendship(store, mine, theirs, 0)
  friendship(store, theirs, mine, 1)
  assert find(by_name)
    == HomeFound(
      home:,
      ignored: False,
      level: residence_privacy_level.Public,
      link: None,
    )
    as "a friend, and one the reader ignores, is not ignoring the reader"
  friendship(store, mine, theirs, 1)
  assert find(by_name)
    == HomeFound(
      home:,
      ignored: True,
      level: residence_privacy_level.Public,
      link: None,
    )

  let read = fn(residence_id, rows) {
    homes(store, ReadHome(residence_id:, reader:, rows:))
  }
  let shown = fn(rows: List(HeldDecor)) {
    HomeRead(
      home:,
      ignored: True,
      level: residence_privacy_level.Public,
      link: None,
      decor: rows,
    )
  }
  assert read(residence_id, EveryRow) == shown([standing])
    as "a crated decor stays out"
  assert read(residence_id, OnlyRows([crated.decor_id, standing.decor_id]))
    == shown([standing])
    as "of two ids, one crated"
  assert read(residence_id, OnlyRows([crated.decor_id])) == shown([])
  assert read(residence_id, OnlyRows([])) == shown([])
  assert read(residence_id + 100, EveryRow) == NoOwner
}
