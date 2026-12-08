//// The requests that find a character by name and add, retype and remove an ignore or rival entry,
//// on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). The table, its checks and its cascade are tested in
//// `character_friendship_store_test`; these tests cover the requests. Expected values come from
//// these places.
//// - `priv/migrations/0005_character_name_unique_in_icu.sql`: a character's name is unique under
////   the fold `lower(name collate "und-x-icu")`, which `character_name.fold` computes for the
////   request's name.
//// - `priv/migrations/0074_character_friendship.sql`: one row for each owner and other character,
////   its id from 2^48, deleted with either character, and the checks named below.
//// - The store's contract in the doc comments of `FriendshipsRequest` and `FriendshipsAnswer`
////   (`genesis_prime/platform/store/store`): each write runs only while the character's epoch is
////   the request's; an add of a pair that has its entry changes nothing and answers the entry as
////   stored; a retype or remove of an id the character does not hold is `FriendshipMissing`; a
////   refusing check or foreign key is answered by its name.
//// A write does not raise the epoch, a load does, so the rows are read straight from the table.

import genesis_prime/character/character_name
import genesis_prime/platform/store/store.{
  type AccountId, type FriendshipsAnswer, AddFriendship, CharacterDeleted,
  CharacterFound, CharacterNotFound, DeleteCharacter, Deleted,
  FindCharacterByName, ForFriendships, ForSelect, FriendshipAlreadyStored,
  FriendshipMissing, FriendshipNotHeld, FriendshipRefused, FriendshipSaved,
  Friendships, HeldFriendship, RemoveFriendship, RetypeFriendship, Select,
  Unavailable,
}
import gleam/erlang/process
import gleam/list
import gleam/string
import platform/store/account_store_support.{type Store}
import platform/store/relay
import pog
import support/character_support
import support/database_support
import tools/owned_test

/// The least id the table gives: 2^48, the first id the client does not draw as "(Temporary)"
/// (`0x1405dab80`).
const first_id = 281_474_976_710_656

const other_character_missing = "character_friendship_other_character_exists"

const not_self = "character_friendship_not_self"

const type_named = "character_friendship_type_is_named_by_the_client"

const note_fits = "character_friendship_note_fits_the_client"

const friend = 0

const ignore = 1

const rival = 3

/// The characters of the test: two of the account the store holds, and a third.
type Cast {
  Cast(
    store: Store,
    account: AccountId,
    mine: Int,
    theirs: Int,
    third: Int,
    mine_epoch: store.SessionEpoch,
  )
}

/// An account with three characters (Zed Qu, Abe Cd, Cy Dee) on a store of its own, and the epoch
/// of a login of the first.
fn cast() -> Cast {
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let third =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Cy Dee",
      class_id: 1,
      path: 2,
    )
  let mine_epoch = login(store:, account:, character_id: mine)
  Cast(store:, account:, mine:, theirs:, third:, mine_epoch:)
}

/// The epoch a load of the character raised.
fn login(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> store.SessionEpoch {
  account_store_support.login_epoch(
    store:,
    account:,
    character_id: store.character_id(character_id),
  )
}

fn ask(
  store store: Store,
  request request: store.FriendshipsRequest,
) -> FriendshipsAnswer {
  let assert ForFriendships(answer) =
    account_store_support.ask(store:, request: Friendships(request))
    as "a friendship request is answered with the answer of the friendships"
  answer
}

fn find(store store: Store, name name: String) -> FriendshipsAnswer {
  ask(store:, request: FindCharacterByName(folded_name: name))
}

/// An add by the character `owner` under the epoch, of an entry about `other`.
fn add(
  store store: Store,
  account account: AccountId,
  owner owner: Int,
  epoch epoch: store.SessionEpoch,
  other other: Int,
  friendship_type friendship_type: Int,
  note note: String,
) -> FriendshipsAnswer {
  ask(
    store:,
    request: AddFriendship(
      account_id: account,
      character_id: store.character_id(owner),
      session_epoch: epoch,
      other_character_id: store.character_id(other),
      friendship_type:,
      note:,
    ),
  )
}

fn retype(
  store store: Store,
  account account: AccountId,
  owner owner: Int,
  epoch epoch: store.SessionEpoch,
  friendship_id friendship_id: Int,
  friendship_type friendship_type: Int,
) -> FriendshipsAnswer {
  ask(
    store:,
    request: RetypeFriendship(
      account_id: account,
      character_id: store.character_id(owner),
      session_epoch: epoch,
      friendship_id:,
      friendship_type:,
    ),
  )
}

fn remove(
  store store: Store,
  account account: AccountId,
  owner owner: Int,
  epoch epoch: store.SessionEpoch,
  friendship_id friendship_id: Int,
) -> FriendshipsAnswer {
  ask(
    store:,
    request: RemoveFriendship(
      account_id: account,
      character_id: store.character_id(owner),
      session_epoch: epoch,
      friendship_id:,
    ),
  )
}

/// An add of an entry that the table takes, with the id it was given.
fn added(
  store store: Store,
  account account: AccountId,
  owner owner: Int,
  epoch epoch: store.SessionEpoch,
  other other: Int,
  friendship_type friendship_type: Int,
  note note: String,
) -> Int {
  let assert FriendshipSaved(friendship_id:) =
    add(store:, account:, owner:, epoch:, other:, friendship_type:, note:)
    as "the add is stored"
  friendship_id
}

/// Deletes the character with the store's own request, as the cascade of the table is reached.
fn delete(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> Nil {
  assert account_store_support.ask(
      store:,
      request: Select(DeleteCharacter(account, store.character_id(character_id))),
    )
    == ForSelect(Deleted(CharacterDeleted))
    as "the store deletes the character"
}

pub fn friendship_store_find_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, ..) = cast()
  let accented =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Éb Cd",
      class_id: 1,
      path: 2,
    )
  assert find(store:, name: character_name.fold("zED qU"))
    == CharacterFound(character_id: store.character_id(mine), name: "Zed Qu")
    as "a name in another case finds the character, with its name as stored"
  assert find(store:, name: character_name.fold("ABE CD"))
    == CharacterFound(character_id: store.character_id(theirs), name: "Abe Cd")
    as "and the other character by its own name"
  assert find(store:, name: character_name.fold("éB cD"))
    == CharacterFound(character_id: store.character_id(accented), name: "Éb Cd")
    as "a letter beyond A to Z folds as the unique index folds it"
  assert find(store:, name: character_name.fold("Nobody Here"))
    == CharacterNotFound
    as "no character has the name"
  assert find(store:, name: character_name.fold("Zed Q")) == CharacterNotFound
    as "a name that is only the start of one finds no one"
  account_store_support.stop(store)
}

pub fn friendship_store_add_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, third:, mine_epoch: epoch) = cast()
  let assert FriendshipSaved(friendship_id:) =
    add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: ignore,
      note: "Ward",
    )
    as "an add stores the entry"
  assert friendship_id >= first_id
    as "the id is at least 2^48, so the client does not draw it as temporary"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == [
      HeldFriendship(
        friendship_id:,
        other_character_id: theirs,
        friendship_type: ignore,
        note: "Ward",
      ),
    ]
    as "one row holds the other character, the type and the note given"
  let second =
    added(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: third,
      friendship_type: rival,
      note: "",
    )
  assert second > friendship_id as "a later entry has a later id"
  assert list.length(account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    ))
    == 2
    as "an entry about another character is another row"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: theirs,
    )
    == []
    as "the other character holds nothing of it"
  account_store_support.stop(store)
}

pub fn friendship_store_add_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, mine_epoch: epoch, ..) = cast()
  let friendship_id =
    added(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: ignore,
      note: "first",
    )
  let row =
    HeldFriendship(
      friendship_id:,
      other_character_id: theirs,
      friendship_type: ignore,
      note: "first",
    )
  assert add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: ignore,
      note: "first",
    )
    == FriendshipAlreadyStored(
      friendship_id:,
      friendship_type: ignore,
      note: "first",
    )
    as "the same add again answers the stored entry"
  assert add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: rival,
      note: "second",
    )
    == FriendshipAlreadyStored(
      friendship_id:,
      friendship_type: ignore,
      note: "first",
    )
    as "an add of another type and note answers the stored type and note, which win"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == [row]
    as "no add stored a row or changed the one that was stored"
  account_store_support.stop(store)
}

pub fn friendship_store_add_stale_epoch_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, mine_epoch: first_epoch, ..) =
    cast()
  let later_epoch = login(store:, account:, character_id: mine)
  assert first_epoch != later_epoch as "a later login raised the epoch"
  assert add(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      other: theirs,
      friendship_type: ignore,
      note: "",
    )
    == FriendshipNotHeld
    as "an add with the older epoch is not held"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
    as "and stores no row"
  assert add(
      store:,
      account:,
      owner: mine,
      epoch: later_epoch,
      other: theirs,
      friendship_type: ignore,
      note: "",
    )
    != FriendshipNotHeld
    as "the current login adds"
  assert list.length(account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    ))
    == 1
    as "and its entry is stored"
  account_store_support.stop(store)
}

pub fn friendship_store_add_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, third:, mine_epoch: epoch) = cast()
  delete(store:, account:, character_id: third)
  assert add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: third,
      friendship_type: ignore,
      note: "",
    )
    == FriendshipRefused(constraint: other_character_missing)
    as "a target deleted before the write is refused by the foreign key on the other character"
  assert add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: mine,
      friendship_type: ignore,
      note: "",
    )
    == FriendshipRefused(constraint: not_self)
    as "a character is not its own entry"
  list.each([2, 5, -1], fn(friendship_type) {
    assert add(
        store:,
        account:,
        owner: mine,
        epoch:,
        other: theirs,
        friendship_type:,
        note: "",
      )
      == FriendshipRefused(constraint: type_named)
      as "a type the client does not name is refused by the check that names them"
  })
  list.each(
    [
      #(string.repeat("n", 33), "a note of 33 characters"),
      #("two\nlines", "a note with a line feed"),
      #("one\rline", "a note with a carriage return"),
    ],
    fn(row) {
      let #(note, why) = row
      assert add(
          store:,
          account:,
          owner: mine,
          epoch:,
          other: theirs,
          friendship_type: ignore,
          note:,
        )
        == FriendshipRefused(constraint: note_fits)
        as why
    },
  )
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
    as "no refused add left a row"
  assert add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: ignore,
      note: string.repeat("n", 32),
    )
    != FriendshipNotHeld
    as "the worker went on after the refusals, and a note of 32 characters is stored"
  assert list.length(account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    ))
    == 1
    as "its entry is stored"
  account_store_support.stop(store)
}

/// The type column is a smallint, and the driver keeps the low 16 bits of a larger integer
/// without an error: 65537 would be stored as 1 and 65539 as 3, kinds the client names. A type
/// the client does not name is refused, whatever its low bits.
pub fn friendship_store_add_type_beyond_16_bits_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, mine_epoch: epoch, ..) = cast()
  let assert FriendshipRefused(_) =
    add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: 65_537,
      note: "",
    )
    as "an add of a type beyond 16 bits is refused, not stored as the kind its low bits name"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
    as "and no row is left"
  account_store_support.stop(store)
}

pub fn friendship_store_retype_type_beyond_16_bits_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, mine_epoch: epoch, ..) = cast()
  let friendship_id =
    added(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: ignore,
      note: "",
    )
  let assert FriendshipRefused(_) =
    retype(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id:,
      friendship_type: 65_539,
    )
    as "a retype to a type beyond 16 bits is refused, not stored as the kind its low bits name"
  assert list.map(
      account_store_support.friendships_of(pool: store.pool, character_id: mine),
      fn(row) { row.friendship_type },
    )
    == [ignore]
    as "and the type stays as it was"
  account_store_support.stop(store)
}

pub fn friendship_store_retype_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, mine_epoch: epoch, ..) = cast()
  let their_epoch = login(store:, account:, character_id: theirs)
  let friendship_id =
    added(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: ignore,
      note: "Ward",
    )
  let theirs_id =
    added(
      store:,
      account:,
      owner: theirs,
      epoch: their_epoch,
      other: mine,
      friendship_type: ignore,
      note: "",
    )
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id:,
      friendship_type: rival,
    )
    == FriendshipSaved(friendship_id:)
    as "a retype answers the entry's id"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == [
      HeldFriendship(
        friendship_id:,
        other_character_id: theirs,
        friendship_type: rival,
        note: "Ward",
      ),
    ]
    as "the type changed in place: the id and the note stay"
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id: friendship_id + 1000,
      friendship_type: friend,
    )
    == FriendshipMissing
    as "an id that no entry has is missing"
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id: theirs_id,
      friendship_type: friend,
    )
    == FriendshipMissing
    as "another character's entry is missing for this one"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: theirs,
    )
    == [
      HeldFriendship(
        friendship_id: theirs_id,
        other_character_id: mine,
        friendship_type: ignore,
        note: "",
      ),
    ]
    as "and is not changed"
  account_store_support.stop(store)
}

pub fn friendship_store_retype_stale_epoch_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, mine_epoch: first_epoch, ..) =
    cast()
  let friendship_id =
    added(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      other: theirs,
      friendship_type: ignore,
      note: "",
    )
  let later_epoch = login(store:, account:, character_id: mine)
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      friendship_id:,
      friendship_type: rival,
    )
    == FriendshipNotHeld
    as "a retype with the older epoch is not held"
  assert list.map(
      account_store_support.friendships_of(pool: store.pool, character_id: mine),
      fn(row) { row.friendship_type },
    )
    == [ignore]
    as "and changes nothing"
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch: later_epoch,
      friendship_id:,
      friendship_type: rival,
    )
    == FriendshipSaved(friendship_id:)
    as "the current login retypes"
  assert list.map(
      account_store_support.friendships_of(pool: store.pool, character_id: mine),
      fn(row) { row.friendship_type },
    )
    == [rival]
    as "and the type changed"
  account_store_support.stop(store)
}

pub fn friendship_store_remove_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, mine_epoch: epoch, ..) = cast()
  let their_epoch = login(store:, account:, character_id: theirs)
  let friendship_id =
    added(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: ignore,
      note: "",
    )
  let theirs_id =
    added(
      store:,
      account:,
      owner: theirs,
      epoch: their_epoch,
      other: mine,
      friendship_type: rival,
      note: "Ward",
    )
  let theirs_row =
    HeldFriendship(
      friendship_id: theirs_id,
      other_character_id: mine,
      friendship_type: rival,
      note: "Ward",
    )
  assert remove(store:, account:, owner: mine, epoch:, friendship_id: theirs_id)
    == FriendshipMissing
    as "another character's entry is missing for this one"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: theirs,
    )
    == [theirs_row]
    as "and is not deleted: a remove goes by id and owner"
  assert remove(store:, account:, owner: mine, epoch:, friendship_id:)
    == FriendshipSaved(friendship_id:)
    as "a remove of its own entry answers the id"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
    as "and deletes the row"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: theirs,
    )
    == [theirs_row]
    as "the other character's row stays"
  assert remove(store:, account:, owner: mine, epoch:, friendship_id:)
    == FriendshipMissing
    as "a row already gone is missing"
  account_store_support.stop(store)
}

pub fn friendship_store_remove_stale_epoch_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, mine_epoch: first_epoch, ..) =
    cast()
  let friendship_id =
    added(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      other: theirs,
      friendship_type: ignore,
      note: "",
    )
  let later_epoch = login(store:, account:, character_id: mine)
  assert remove(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      friendship_id:,
    )
    == FriendshipNotHeld
    as "a remove with the older epoch is not held"
  assert list.length(account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    ))
    == 1
    as "and deletes nothing"
  assert remove(
      store:,
      account:,
      owner: mine,
      epoch: later_epoch,
      friendship_id:,
    )
    == FriendshipSaved(friendship_id:)
    as "the current login removes"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
    as "and the row is gone"
  account_store_support.stop(store)
}

pub fn friendship_store_cascade_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, third:, mine_epoch: epoch) = cast()
  let third_epoch = login(store:, account:, character_id: third)
  let about_theirs =
    added(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: ignore,
      note: "",
    )
  let about_mine =
    added(
      store:,
      account:,
      owner: third,
      epoch: third_epoch,
      other: mine,
      friendship_type: rival,
      note: "",
    )
  let mine_about_third =
    added(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: third,
      friendship_type: ignore,
      note: "",
    )
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id: about_theirs,
      friendship_type: rival,
    )
    == FriendshipSaved(friendship_id: about_theirs)
    as "the entry is there to change before the character it names is deleted"
  delete(store:, account:, character_id: theirs)
  assert list.map(
      account_store_support.friendships_of(pool: store.pool, character_id: mine),
      fn(row) { row.friendship_id },
    )
    == [mine_about_third]
    as "deleting the character an entry names removes that entry and no other of its owner"
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id: about_theirs,
      friendship_type: ignore,
    )
    == FriendshipMissing
    as "a retype of its id is then missing"
  assert remove(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id: about_theirs,
    )
    == FriendshipMissing
    as "and so is a remove"
  delete(store:, account:, character_id: mine)
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == []
    as "deleting the owner removes its entries"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: third,
    )
    == []
    as "and the entry another character holds about it"
  assert retype(
      store:,
      account:,
      owner: third,
      epoch: third_epoch,
      friendship_id: about_mine,
      friendship_type: ignore,
    )
    == FriendshipMissing
    as "a retype of that entry's id is then missing"
  assert remove(
      store:,
      account:,
      owner: third,
      epoch: third_epoch,
      friendship_id: about_mine,
    )
    == FriendshipMissing
    as "and so is a remove"
  account_store_support.stop(store)
}

pub fn friendship_store_database_away_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let home = account_store_support.start_store_in(database:, pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store: home, class_id: 1)
  let epoch = login(store: home, account:, character_id: mine)
  let friendship_id =
    added(
      store: home,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: ignore,
      note: "Ward",
    )
  let held =
    account_store_support.friendships_of(pool: home.pool, character_id: mine)
  // The same database, reached through a port with nothing listening.
  let assert Ok(away) =
    relay.refusing(to: relay.Target(
      host: shared.settings.tcp_host,
      port: shared.settings.port,
    ))
    as "a port with nothing listening"
  let config =
    database_support.config(
      for: shared.settings,
      database:,
      pool_name: process.new_name("account_pool"),
      pool_size: 1,
    )
    |> pog.host(away.host)
    |> pog.port(away.port)
    |> pog.queue_target(50)
    |> pog.queue_interval(100)
  let cut_off = account_store_support.start_store_on(config)
  let owner = store.character_id(mine)
  let asked = fn(request) {
    account_store_support.ask(store: cut_off, request: Friendships(request))
  }
  assert asked(FindCharacterByName(folded_name: "zed qu")) == Unavailable
    as "a find with the database away is unavailable"
  assert asked(AddFriendship(
      account_id: account,
      character_id: owner,
      session_epoch: epoch,
      other_character_id: store.character_id(theirs),
      friendship_type: rival,
      note: "",
    ))
    == Unavailable
    as "an add is unavailable"
  assert asked(RetypeFriendship(
      account_id: account,
      character_id: owner,
      session_epoch: epoch,
      friendship_id:,
      friendship_type: rival,
    ))
    == Unavailable
    as "a retype is unavailable"
  assert asked(RemoveFriendship(
      account_id: account,
      character_id: owner,
      session_epoch: epoch,
      friendship_id:,
    ))
    == Unavailable
    as "a remove is unavailable"
  assert account_store_support.friendships_of(
      pool: home.pool,
      character_id: mine,
    )
    == held
    as "none of them stored or changed a row"
  account_store_support.stop(cut_off)
  account_store_support.stop(home)
}
