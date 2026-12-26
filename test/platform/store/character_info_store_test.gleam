//// The character info lookup on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - `read_character_info.sql` and the contract in the doc comments of `ReadInfo` and `InfoAnswer`
////   (`genesis_prime/platform/store/store`): one read by the character's primary key, whoever
////   holds the character, which changes nothing.
//// - `load_character.sql`: a load raises `session_epoch` and is the login's own, so a lookup
////   that raised it would end the owner's saves (`save_place.sql` fences by the epoch).
//// - `delete_character.sql`: a delete removes the row, so a deleted id has no row to read.
//// - `character_support.insert`: the stored faction 166 and level 9 of the characters it makes.

import genesis_prime/character/character_rule.{Online}
import genesis_prime/platform/store/store.{
  Deleted, ForInfo, ForSelect, InfoFound, InfoNotFound, Select,
}
import gleam/list
import platform/store/account_store_support.{type Store}
import support/character_info_support as info_support
import support/character_rule_driver_support as driver
import tools/owned_test

const medic = 4

/// The time the character's row holds as its last save, in milliseconds.
fn saved_ms(store store: Store, character_id character_id: Int) -> Int {
  account_store_support.character_int(
    store:,
    column: "(extract(epoch from last_saved_at) * 1000)::bigint",
    character_id:,
  )
}

fn read(
  store store: Store,
  character_id character_id: Int,
) -> store.InfoAnswer {
  let assert ForInfo(answer) =
    account_store_support.ask(
      store:,
      request: store.Info(
        store.ReadInfo(character_id: store.character_id(character_id)),
      ),
    )
    as "a lookup is answered with the answer of the info group"
  answer
}

pub fn read_character_info_returns_the_row_fields_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_, mine, theirs) =
    account_store_support.two_characters(store:, class_id: medic)
  assert read(store:, character_id: mine)
    == InfoFound(
      store.CharacterInfo(
        ..info_support.row(
          character_id: mine,
          name: "Zed Qu",
          faction_id: 166,
          class_id: medic,
          path: 2,
          level: 9,
        ),
        last_saved_ms: saved_ms(store:, character_id: mine),
      ),
    )
    as "the row holds the name, the faction 166, the class, the path 2 and the level 9 character_support.insert stores"
  assert read(store:, character_id: theirs)
    == InfoFound(
      store.CharacterInfo(
        ..info_support.row(
          character_id: theirs,
          name: "Abe Cd",
          faction_id: 166,
          class_id: medic,
          path: 2,
          level: 9,
        ),
        last_saved_ms: saved_ms(store:, character_id: theirs),
      ),
    )
    as "the id picks the row: the other character of the account answers with its own name"
  assert read(store:, character_id: 9_999_999) == InfoNotFound
    as "an id no row holds is not found"
  assert read(store:, character_id: 9_223_372_036_854_775_808) == InfoNotFound
    as "an id above the bigint range the client's 64 bits can reach is not found, not a query error"
  account_store_support.stop(store)
}

pub fn lookup_leaves_the_owners_login_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: medic)
  let #(owners_epoch, _) =
    account_store_support.login(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert account_store_support.character_int(
      store:,
      column: "session_epoch",
      character_id: mine,
    )
    == owners_epoch
    as "the owner's login holds the epoch the row has"
  let assert InfoFound(_) = read(store:, character_id: mine)
    as "the lookup finds the character"
  assert account_store_support.character_int(
      store:,
      column: "session_epoch",
      character_id: mine,
    )
    == owners_epoch
    as "load_character.sql raises the epoch for the login that takes the character; a lookup is not a login, so the owner's saves still find their row"
  account_store_support.stop(store)
}

pub fn deleted_character_is_answered_not_found_without_a_registry_lookup_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: medic)
  let assert ForSelect(Deleted(store.CharacterDeleted)) =
    account_store_support.ask(
      store:,
      request: Select(store.DeleteCharacter(account, store.character_id(theirs))),
    )
    as "the account's character is deleted"
  let gone = read(store:, character_id: theirs)
  assert gone == InfoNotFound
    as "delete_character.sql removes the row, so the deleted id has none"
  assert read(store:, character_id: mine) != InfoNotFound
    as "the other character of the account stays"
  // The rule given that answer writes not found and never asks the registry: the
  // registry is asked only through `Online`.
  let #(player, rules) = driver.a_medic_at(level: 3)
  let #(asking, _) =
    info_support.informed(
      state: player.character,
      rules:,
      asked: info_support.request(
        kind: 1,
        realm: info_support.realm(),
        character_id: theirs,
      ),
      own_realm: info_support.realm(),
    )
  let #(_, outs) = info_support.answered(state: asking, rules:, answer: gone)
  assert list.any(outs, fn(out) {
      case out {
        Online(..) -> True
        _ -> False
      }
    })
    == False
    as "no row, so the registry is not asked whether the character is online"
  let assert [answer] = info_support.written_answers(outs:)
    as "the lookup is answered at once"
  assert answer.result == 1 as "opcode.0x598: result 1 is not found"
  assert answer.character_id == theirs
    as "the answer names the character that was asked about"
  account_store_support.stop(store)
}

pub fn the_info_read_answers_the_last_saved_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_, mine, theirs) =
    account_store_support.two_characters(store:, class_id: medic)
  account_store_support.set_saved_back(
    pool: store.pool,
    character_id: theirs,
    seconds: 172_800,
  )
  let assert InfoFound(away) = read(store:, character_id: theirs)
    as "the character is found"
  let assert InfoFound(here) = read(store:, character_id: mine)
    as "the character is found"
  assert away.last_saved_ms == saved_ms(store:, character_id: theirs)
  assert here.last_saved_ms == saved_ms(store:, character_id: mine)
  // Two days apart, less the moment between the inserts and the update.
  let apart = here.last_saved_ms - away.last_saved_ms
  assert apart > 172_700_000 && apart <= 172_800_000
  account_store_support.stop(store)
}
