//// A home's privacy and the list of random homes on the real store, against a migrated database
//// of the test's own. Expected values come from these places.
//// - `priv/migrations/0145_residence_privacy.sql`: the level is 0 Public to 3 Private, 0 when
////   the home is made; `0140_residence_neighbour.sql`: the level a character has in a home.
//// - The doc comments of `HomeRequest`, `HomeAnswer` and `ResidenceRequest`
////   (`genesis_prime/platform/store/store`): only public homes are listed, never the asker's
////   own and none twice, all of them when no more are open than are listed.

import genesis_prime/data/message/neighbour_level.{Account, Normal, Roommate}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel, NeighborsOnly, Private, Public, RoommatesOnly,
}
import genesis_prime/platform/store/store.{
  ByCharacter, CharacterLoaded, EveryRow, FindHome, ForResidence, HomeFound,
  HomeRead, ListOpenHomes, OpenHomes, PrivacySaved, ReadHome, ResidenceNotHeld,
  SetPrivacy,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import platform/store/account_store_support.{type Store}
import platform/store/craft_store_support
import support/character_support
import support/number_support
import tools/owned_test

/// A character of `account` with a home, named after `number`: its id and residence id.
fn homed(store: Store, account: store.AccountId, number: Int) -> #(Int, Int) {
  // Letters only, so the names are ones a character can have.
  let letter = fn(n) {
    let assert Ok(point) = string.utf_codepoint(97 + n)
    string.from_utf_codepoints([point])
  }
  let name = "Home " <> letter(number / 26) <> letter(number % 26)
  let character =
    character_support.insert(
      pool: store.pool,
      account:,
      name:,
      // No Novice set is this class's, so the character is seeded with no gear.
      class_id: 6,
      path: 2,
    )
  let residence =
    character_support.give_residence(
      pool: store.pool,
      character_id: character,
      housing_property_info_id: 35,
    )
  #(character, residence)
}

fn close(store: Store, character: Int, level: Int) -> Nil {
  craft_store_support.seed(
    pool: store.pool,
    sql: "update residence set privacy = $2 where character_id = $1",
    params: [character, level],
  )
}

/// The next residence is made with this id.
fn next_residence_id(store: Store, id: Int) -> Nil {
  craft_store_support.seed(
    pool: store.pool,
    sql: "select setval(pg_get_serial_sequence('\"character\".residence', 'residence_id'), $1, false)",
    params: [id],
  )
}

/// The owners the list holds, in id order.
fn listed(store: Store, asker: Int) -> List(Int) {
  let assert OpenHomes(homes: found) =
    account_store_support.homes(
      store,
      ListOpenHomes(asker: store.character_id(asker), most: 50, points: 75),
    )
    as "a list of homes"
  list.map(found, fn(home) { store.character_id_number(home.owner) })
  |> list.sort(int.compare)
}

pub fn open_homes_are_listed_at_random_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account = account_store_support.insert_account(store:, login_name: "l1")
  let #(asker, _) = homed(store, account, 0)
  assert listed(store, asker) == [] as "no open home but the asker's own"
  let #(open, _) = homed(store, account, 1)
  list.each([1, 2, 3], fn(level) {
    let #(closed, _) = homed(store, account, 1 + level)
    close(store, closed, level)
  })
  assert listed(store, asker) == [open] as "only the public home, once"
  let assert OpenHomes(homes: [only]) =
    account_store_support.homes(
      store,
      ListOpenHomes(asker: store.character_id(asker), most: 50, points: 75),
    )
  assert only.owner_name == "Home ab" as "with its owner's name"
  // Fifty open homes with their ids far apart, the asker's own open with a lower id.
  let others =
    number_support.counting(from: 10, count: 49)
    |> list.map(fn(number) {
      next_residence_id(store, number * 1_000_000)
      homed(store, account, number).0
    })
  let fifty = list.sort([open, ..others], int.compare)
  assert list.length(fifty) == 50
  list.each(number_support.counting(from: 1, count: 5), fn(_) {
    assert listed(store, asker) == fifty
      as "every one of 50 open homes is listed"
  })
  let #(_, _) = homed(store, account, 60)
  let #(_, _) = homed(store, account, 61)
  list.each(number_support.counting(from: 1, count: 5), fn(_) {
    let found = listed(store, asker)
    assert list.length(found) <= 50 as "more than 50 gives at most 50"
    // 75 points over 52 homes find about 35; one point for all would find one.
    assert list.length(found) > 10 as "the homes are drawn one by one"
    assert list.unique(found) == found as "none twice"
    assert !list.contains(found, asker) as "never the asker's own"
  })
}

fn neighbour_row(
  store: Store,
  residence: Int,
  character: Int,
  permission: Int,
) -> Nil {
  craft_store_support.seed(
    pool: store.pool,
    sql: "insert into residence_neighbour (residence_id, character_id, permission) values ($1, $2, $3) on conflict (residence_id, character_id) do update set permission = $3",
    params: [residence, character, permission],
  )
}

pub fn a_home_is_read_with_its_level_and_the_readers_link_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account = account_store_support.insert_account(store:, login_name: "l1")
  let #(owner, residence) = homed(store, account, 0)
  let #(reader, readers_home) = homed(store, account, 1)
  let asked = fn() {
    let by = ByCharacter(store.character_id(owner))
    let assert HomeFound(level:, link:, ..) =
      account_store_support.homes(
        store,
        FindHome(by:, reader: store.character_id(reader)),
      )
    let assert HomeRead(level: read_level, link: read_link, ..) =
      account_store_support.homes(
        store,
        ReadHome(
          residence_id: residence,
          reader: store.character_id(reader),
          rows: EveryRow,
        ),
      )
    assert #(read_level, read_link) == #(level, link) as "both reads alike"
    #(level, link)
  }
  assert asked() == #(Public, None) as "a new home, a stranger"
  list.each(
    [#(1, NeighborsOnly), #(2, RoommatesOnly), #(3, Private), #(0, Public)],
    fn(row) {
      close(store, owner, row.0)
      assert asked() == #(row.1, None)
    },
  )
  // The reader's own home lists the owner: that row gives no right in the owner's.
  neighbour_row(store, readers_home, owner, 1)
  assert asked() == #(Public, None)
  list.each([#(0, Normal), #(1, Roommate), #(2, Account)], fn(row) {
    neighbour_row(store, residence, reader, row.0)
    assert asked() == #(Public, Some(row.1))
  })
}

pub fn a_level_is_saved_only_for_the_current_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account = account_store_support.insert_account(store:, login_name: "l1")
  let #(owner, _) = homed(store, account, 0)
  let #(reader, _) = homed(store, account, 1)
  let character = store.character_id(owner)
  let first =
    account_store_support.login_epoch(store:, account:, character_id: character)
  let level_of = fn() {
    let by = ByCharacter(character)
    let assert HomeFound(level:, ..) =
      account_store_support.homes(
        store,
        FindHome(by:, reader: store.character_id(reader)),
      )
    level
  }
  let save = fn(account_id, session_epoch, level: ResidencePrivacyLevel) {
    let assert ForResidence(answer) =
      account_store_support.ask(
        store:,
        request: store.Residence(SetPrivacy(
          account_id:,
          character_id: character,
          session_epoch:,
          level:,
        )),
      )
    answer
  }
  assert save(account, first, Private) == PrivacySaved
  assert level_of() == Private
  let assert CharacterLoaded(privacy:, session_epoch: second, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: character,
    )
  assert privacy == Private as "the next login holds the saved level"
  assert save(account, first, Public) == ResidenceNotHeld
    as "an older login saves nothing"
  assert level_of() == Private
  let stranger = account_store_support.insert_account(store:, login_name: "l2")
  assert save(stranger, second, Public) == ResidenceNotHeld
    as "nor does another account"
  assert level_of() == Private
  assert save(account, second, NeighborsOnly) == PrivacySaved
  assert level_of() == NeighborsOnly
}
