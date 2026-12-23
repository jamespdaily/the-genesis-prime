//// The requests that find a character by name and add, retype, set the note of and remove a
//// friend, ignore or rival entry, on the real store, against a migrated database of the test's own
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
//// - `FriendshipType` (`genesis_prime/platform/store/store`): the four kinds the table's type check
////   names, 0 Friend, 1 Ignore, 3 Rival and 4 Friend and Rival; a request holds no other number.
//// - `AcceptFriendship`'s doc: one row for each of the two characters, in one transaction fenced by
////   both accounts and both epochs; each side's friend rows are counted against the limit in the
////   statement; an ignore or a rival row of the pair on either side stops both rows; a second
////   accept answers the rows as stored; two accepts that cross make one row each and wait for each
////   other without a deadlock; an accept and an add by the other party at once both finish. The limit the tests give is the request's own, so a count that reaches it is the
////   statement's.
//// A write does not raise the epoch, a load does, so the rows are read straight from the table.

import genesis_prime/character/character_name
import genesis_prime/character/friendship/friendship
import genesis_prime/platform/store/store.{
  type AcceptParty, type AccountId, type FriendshipType, type FriendshipsAnswer,
  AcceptFriendship, AcceptParty, Accepter, AddFriendship, CharacterDeleted,
  CharacterFound, CharacterNotFound, DeleteCharacter, Deleted,
  FindCharacterByName, ForFriendships, ForSelect, Friend, FriendAndRival,
  FriendshipAcceptRefused, FriendshipAlreadyStored, FriendshipMissing,
  FriendshipNotHeld, FriendshipRefused, FriendshipSaved, Friendships,
  FriendshipsAccepted, HeldFriendship, Ignore, Inviter, ListFull, PairHeld,
  RemoveFriendship, RetypeFriendship, Rival, Select, SetFriendshipNote,
  SideNotHeld, Unavailable,
}
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/string
import platform/store/account_store_support.{type Store}
import platform/store/relay
import pog
import support/character_support
import support/database_support
import support/number_support
import tools/open_wait
import tools/owned_test

/// The least id the table gives: 2^48, the first id the client does not draw as "(Temporary)"
/// (`0x1405dab80`).
const first_id = 281_474_976_710_656

const other_character_missing = "character_friendship_other_character_exists"

const not_self = "character_friendship_not_self"

const note_fits = "character_friendship_note_fits_the_client"

const friend_number = 0

const ignore_number = 1

const rival_number = 3

const friend_and_rival_number = 4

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
  friendship_type friendship_type: FriendshipType,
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
  friendship_type friendship_type: FriendshipType,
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

fn set_note(
  store store: Store,
  account account: AccountId,
  owner owner: Int,
  epoch epoch: store.SessionEpoch,
  friendship_id friendship_id: Int,
  note note: String,
) -> FriendshipsAnswer {
  ask(
    store:,
    request: SetFriendshipNote(
      account_id: account,
      character_id: store.character_id(owner),
      session_epoch: epoch,
      friendship_id:,
      note:,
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
  friendship_type friendship_type: FriendshipType,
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
    == CharacterFound(
      character_id: store.character_id(mine),
      account_id: account,
      name: "Zed Qu",
      faction_id: 166,
    )
    as "a name in another case finds the character, with its name as stored and its faction"
  assert find(store:, name: character_name.fold("ABE CD"))
    == CharacterFound(
      character_id: store.character_id(theirs),
      account_id: account,
      name: "Abe Cd",
      faction_id: 166,
    )
    as "and the other character by its own name"
  assert find(store:, name: character_name.fold("éB cD"))
    == CharacterFound(
      character_id: store.character_id(accented),
      account_id: account,
      name: "Éb Cd",
      faction_id: 166,
    )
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
      friendship_type: Ignore,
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
        friendship_type: ignore_number,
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
      friendship_type: Rival,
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
      friendship_type: Ignore,
      note: "first",
    )
  let row =
    HeldFriendship(
      friendship_id:,
      other_character_id: theirs,
      friendship_type: ignore_number,
      note: "first",
    )
  assert add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: Ignore,
      note: "first",
    )
    == FriendshipAlreadyStored(
      friendship_id:,
      friendship_type: ignore_number,
      note: "first",
    )
    as "the same add again answers the stored entry"
  assert add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: Rival,
      note: "second",
    )
    == FriendshipAlreadyStored(
      friendship_id:,
      friendship_type: ignore_number,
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
      friendship_type: Ignore,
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
  let assert FriendshipSaved(_) =
    add(
      store:,
      account:,
      owner: mine,
      epoch: later_epoch,
      other: theirs,
      friendship_type: Ignore,
      note: "",
    )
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
      friendship_type: Ignore,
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
      friendship_type: Ignore,
      note: "",
    )
    == FriendshipRefused(constraint: not_self)
    as "a character is not its own entry"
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
          friendship_type: Ignore,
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
  let assert FriendshipSaved(_) =
    add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: Ignore,
      note: string.repeat("n", 32),
    )
    as "the worker went on after the refusals, and a note of 32 characters is stored"
  assert list.length(account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    ))
    == 1
    as "its entry is stored"
  assert add(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: Ignore,
      note: string.repeat("n", 33),
    )
    == FriendshipRefused(constraint: note_fits)
    as "the checks run before the pair is looked up: a stored pair is refused for the note too, not answered as stored"
  account_store_support.stop(store)
}

/// The request holds a `FriendshipType`, and the worker maps each kind to the number the table's
/// check `character_friendship_type_is_named_by_the_client` names (0, 1, 3 and 4), by an add and
/// by a retype: the number is read back from the row.
pub fn friendship_store_every_type_stores_the_number_the_table_names_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, mine_epoch: epoch, ..) = cast()
  let kinds = [
    #(Friend, friend_number),
    #(Ignore, ignore_number),
    #(Rival, rival_number),
    #(FriendAndRival, friend_and_rival_number),
  ]
  let stored_types = fn() {
    list.map(
      account_store_support.friendships_of(pool: store.pool, character_id: mine),
      fn(row) { row.friendship_type },
    )
  }
  list.each(kinds, fn(kind) {
    let #(friendship_type, number) = kind
    let friendship_id =
      added(
        store:,
        account:,
        owner: mine,
        epoch:,
        other: theirs,
        friendship_type:,
        note: "",
      )
    assert stored_types() == [number]
      as "an add stores the number the table names for the kind"
    assert remove(store:, account:, owner: mine, epoch:, friendship_id:)
      == FriendshipSaved(friendship_id:)
      as "and the entry is removed for the next kind"
  })
  let friendship_id =
    added(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: Friend,
      note: "",
    )
  list.each(kinds, fn(kind) {
    let #(friendship_type, number) = kind
    assert retype(
        store:,
        account:,
        owner: mine,
        epoch:,
        friendship_id:,
        friendship_type:,
      )
      == FriendshipSaved(friendship_id:)
      as "a retype to the kind is saved"
    assert stored_types() == [number]
      as "and stores the number the table names for the kind"
  })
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
      friendship_type: Ignore,
      note: "Ward",
    )
  let theirs_id =
    added(
      store:,
      account:,
      owner: theirs,
      epoch: their_epoch,
      other: mine,
      friendship_type: Ignore,
      note: "",
    )
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id:,
      friendship_type: Rival,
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
        friendship_type: rival_number,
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
      friendship_type: Friend,
    )
    == FriendshipMissing
    as "an id that no entry has is missing"
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id: theirs_id,
      friendship_type: Friend,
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
        friendship_type: ignore_number,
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
      friendship_type: Ignore,
      note: "",
    )
  let later_epoch = login(store:, account:, character_id: mine)
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      friendship_id:,
      friendship_type: Rival,
    )
    == FriendshipNotHeld
    as "a retype with the older epoch is not held"
  assert list.map(
      account_store_support.friendships_of(pool: store.pool, character_id: mine),
      fn(row) { row.friendship_type },
    )
    == [ignore_number]
    as "and changes nothing"
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch: later_epoch,
      friendship_id:,
      friendship_type: Rival,
    )
    == FriendshipSaved(friendship_id:)
    as "the current login retypes"
  assert list.map(
      account_store_support.friendships_of(pool: store.pool, character_id: mine),
      fn(row) { row.friendship_type },
    )
    == [rival_number]
    as "and the type changed"
  account_store_support.stop(store)
}

pub fn friendship_store_set_note_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, mine_epoch: first_epoch, ..) =
    cast()
  let their_epoch = login(store:, account:, character_id: theirs)
  let friendship_id =
    added(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      other: theirs,
      friendship_type: Friend,
      note: "Ward",
    )
  let theirs_id =
    added(
      store:,
      account:,
      owner: theirs,
      epoch: their_epoch,
      other: mine,
      friendship_type: Friend,
      note: "Kept",
    )
  let notes = fn(owner) {
    list.map(
      account_store_support.friendships_of(
        pool: store.pool,
        character_id: owner,
      ),
      fn(row) { #(row.friendship_id, row.friendship_type, row.note) },
    )
  }
  assert set_note(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      friendship_id:,
      note: "Old friend",
    )
    == FriendshipSaved(friendship_id:)
    as "a note set answers the entry's id"
  assert notes(mine) == [#(friendship_id, friend_number, "Old friend")]
    as "the note changed in place: the id and the type stay"
  assert set_note(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      friendship_id:,
      note: "",
    )
    == FriendshipSaved(friendship_id:)
    as "an empty note clears it"
  assert notes(mine) == [#(friendship_id, friend_number, "")]
    as "and the entry holds no note"
  assert set_note(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      friendship_id: friendship_id + 1000,
      note: "x",
    )
    == FriendshipMissing
    as "an id that no entry has is missing"
  assert set_note(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      friendship_id: theirs_id,
      note: "x",
    )
    == FriendshipMissing
    as "another character's entry is missing for this one"
  assert notes(theirs) == [#(theirs_id, friend_number, "Kept")]
    as "and is not changed"
  assert set_note(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      friendship_id:,
      note: string.repeat("n", 33),
    )
    == FriendshipRefused(constraint: note_fits)
    as "a note past the table's check is refused by its name"
  let later_epoch = login(store:, account:, character_id: mine)
  assert set_note(
      store:,
      account:,
      owner: mine,
      epoch: first_epoch,
      friendship_id:,
      note: "Stale",
    )
    == FriendshipNotHeld
    as "a note set with the older epoch is not held"
  assert notes(mine) == [#(friendship_id, friend_number, "")]
    as "and changes nothing"
  assert set_note(
      store:,
      account:,
      owner: mine,
      epoch: later_epoch,
      friendship_id:,
      note: "Current",
    )
    == FriendshipSaved(friendship_id:)
    as "the current login sets the note"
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
      friendship_type: Ignore,
      note: "",
    )
  let theirs_id =
    added(
      store:,
      account:,
      owner: theirs,
      epoch: their_epoch,
      other: mine,
      friendship_type: Rival,
      note: "Ward",
    )
  let theirs_row =
    HeldFriendship(
      friendship_id: theirs_id,
      other_character_id: mine,
      friendship_type: rival_number,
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
      friendship_type: Ignore,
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
      friendship_type: Ignore,
      note: "",
    )
  let about_mine =
    added(
      store:,
      account:,
      owner: third,
      epoch: third_epoch,
      other: mine,
      friendship_type: Rival,
      note: "",
    )
  let mine_about_third =
    added(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: third,
      friendship_type: Ignore,
      note: "",
    )
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id: about_theirs,
      friendship_type: Rival,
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
      friendship_type: Ignore,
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
      friendship_type: Ignore,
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

/// The statements find the character by its account too (`character.account_id`), so a request
/// that names another account answers `FriendshipNotHeld` for a character and an epoch that are
/// right, and changes no row.
pub fn a_character_of_another_account_is_not_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, account:, mine:, theirs:, third:, mine_epoch: epoch) = cast()
  let other_account =
    account_store_support.insert_account(store:, login_name: "login-2")
  let friendship_id =
    added(
      store:,
      account:,
      owner: mine,
      epoch:,
      other: theirs,
      friendship_type: Ignore,
      note: "Ward",
    )
  let row =
    HeldFriendship(
      friendship_id:,
      other_character_id: theirs,
      friendship_type: ignore_number,
      note: "Ward",
    )
  assert add(
      store:,
      account: other_account,
      owner: mine,
      epoch:,
      other: third,
      friendship_type: Rival,
      note: "",
    )
    == FriendshipNotHeld
    as "an add through another account's name is not held"
  assert retype(
      store:,
      account: other_account,
      owner: mine,
      epoch:,
      friendship_id:,
      friendship_type: Rival,
    )
    == FriendshipNotHeld
    as "a retype through another account's name is not held"
  assert remove(
      store:,
      account: other_account,
      owner: mine,
      epoch:,
      friendship_id:,
    )
    == FriendshipNotHeld
    as "a remove through another account's name is not held"
  assert account_store_support.friendships_of(
      pool: store.pool,
      character_id: mine,
    )
    == [row]
    as "none of them stored, changed or deleted a row"
  assert retype(
      store:,
      account:,
      owner: mine,
      epoch:,
      friendship_id:,
      friendship_type: Rival,
    )
    == FriendshipSaved(friendship_id:)
    as "the account that holds the character, with the same epoch, retypes: only the account differed"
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
      friendship_type: Ignore,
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
      friendship_type: Rival,
      note: "",
    ))
    == Unavailable
    as "an add is unavailable"
  assert asked(RetypeFriendship(
      account_id: account,
      character_id: owner,
      session_epoch: epoch,
      friendship_id:,
      friendship_type: Rival,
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

// ---- the accept ----

/// Two characters of two accounts, each logged in once, on a store of its own: the one that
/// accepts and the one that invited.
type Match {
  Match(store: Store, accepter: AcceptParty, inviter: AcceptParty)
}

/// A character of the account, logged in once, as the party of an accept.
fn party(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> AcceptParty {
  AcceptParty(
    account_id: account,
    character_id: store.character_id(character_id),
    session_epoch: login(store:, account:, character_id:),
  )
}

/// A store of `pool_size` connections with the accepter Zed Qu of one account and the inviter Eve
/// Ef of another.
fn matched(pool_size pool_size: Int) -> Match {
  let store = account_store_support.start_store(pool_size:)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let eve =
    character_support.insert(
      pool: store.pool,
      account: other,
      name: "Eve Ef",
      class_id: 1,
      path: 2,
    )
  Match(
    store:,
    accepter: party(store:, account:, character_id: mine),
    inviter: party(store:, account: other, character_id: eve),
  )
}

fn accept(
  store store: Store,
  accepter accepter: AcceptParty,
  inviter inviter: AcceptParty,
) -> FriendshipsAnswer {
  ask(
    store:,
    request: AcceptFriendship(accepter:, inviter:, limit: friendship.list_limit),
  )
}

/// The rows the character holds.
fn rows_of(
  store store: Store,
  party party: AcceptParty,
) -> List(store.HeldFriendship) {
  account_store_support.friendships_of(
    pool: store.pool,
    character_id: store.character_id_number(party.character_id),
  )
}

/// The row of a friend entry about `other` with the id `friendship_id`.
fn friend_row(
  friendship_id friendship_id: Int,
  other other: AcceptParty,
) -> store.HeldFriendship {
  HeldFriendship(
    friendship_id:,
    other_character_id: store.character_id_number(other.character_id),
    friendship_type: friend_number,
    note: "",
  )
}

pub fn friendship_store_accept_test() -> Nil {
  use <- owned_test.run(60_000)
  let Match(store:, accepter:, inviter:) = matched(pool_size: 2)
  let assert FriendshipsAccepted(accepter: mine, inviter: theirs) =
    accept(store:, accepter:, inviter:)
    as "both rows are stored"
  assert mine.other_character_id
    == store.character_id_number(inviter.character_id)
    && theirs.other_character_id
    == store.character_id_number(accepter.character_id)
    as "each side's row names the other character"
  assert mine.friendship_type == friend_number
    && theirs.friendship_type == friend_number
    && mine.note == ""
    && theirs.note == ""
    as "both are friends, with no note"
  assert mine.friendship_id >= first_id
    && theirs.friendship_id >= first_id
    && mine.friendship_id != theirs.friendship_id
    as "each has an id of its own, from 2^48"
  assert rows_of(store:, party: accepter) == [mine]
    as "the accepter's table holds the row as answered"
  assert rows_of(store:, party: inviter) == [theirs]
    as "the inviter's table holds the row as answered"
  account_store_support.stop(store)
}

pub fn friendship_store_accept_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let Match(store:, accepter:, inviter:) = matched(pool_size: 2)
  let first = accept(store:, accepter:, inviter:)
  let held_by_accepter = rows_of(store:, party: accepter)
  let held_by_inviter = rows_of(store:, party: inviter)
  assert accept(store:, accepter:, inviter:) == first
    as "a second accept answers the rows as they were stored"
  assert rows_of(store:, party: accepter) == held_by_accepter
    && rows_of(store:, party: inviter) == held_by_inviter
    as "and stores nothing"
  // A row on one side only (an accept of an earlier play that stopped half way, or an add of a
  // friend by the accepter) is kept as it is, and the other side's row is made.
  let Match(store: other_store, accepter: one, inviter: other) =
    matched(pool_size: 2)
  let id =
    added(
      store: other_store,
      account: one.account_id,
      owner: store.character_id_number(one.character_id),
      epoch: one.session_epoch,
      other: store.character_id_number(other.character_id),
      friendship_type: Friend,
      note: "kept",
    )
  let assert FriendshipsAccepted(accepter: mine, inviter: theirs) =
    accept(store: other_store, accepter: one, inviter: other)
    as "an accept with one side stored is stored"
  assert mine
    == HeldFriendship(..friend_row(friendship_id: id, other:), note: "kept")
    as "the side that held its row keeps it, note and all"
  assert rows_of(store: other_store, party: other) == [theirs]
    as "the other side's row is made"
  account_store_support.stop(other_store)
  account_store_support.stop(store)
}

pub fn friendship_store_accept_stale_epoch_of_either_side_test() -> Nil {
  use <- owned_test.run(60_000)
  let Match(store:, accepter:, inviter:) = matched(pool_size: 2)
  // A later login of a character raises its epoch past the one the request names.
  let AcceptParty(account_id:, character_id:, ..) = accepter
  let later_accepter =
    party(
      store:,
      account: account_id,
      character_id: store.character_id_number(character_id),
    )
  assert later_accepter.session_epoch != accepter.session_epoch
    as "a second login raised the epoch"
  assert accept(store:, accepter:, inviter:)
    == FriendshipAcceptRefused(role: Accepter, refusal: SideNotHeld)
    as "the accepter's old epoch: nothing is stored for the accepter"
  assert rows_of(store:, party: accepter) == []
    && rows_of(store:, party: inviter) == []
    as "and none for the inviter either"
  let AcceptParty(account_id:, character_id:, ..) = inviter
  let later_inviter =
    party(
      store:,
      account: account_id,
      character_id: store.character_id_number(character_id),
    )
  assert accept(store:, accepter: later_accepter, inviter:)
    == FriendshipAcceptRefused(role: Inviter, refusal: SideNotHeld)
    as "the inviter's old epoch: nothing is stored for either"
  assert rows_of(store:, party: later_accepter) == []
    && rows_of(store:, party: later_inviter) == []
    as "no row on either side"
  assert accept(store:, accepter: later_accepter, inviter: later_inviter)
    != FriendshipAcceptRefused(role: Inviter, refusal: SideNotHeld)
    as "the current epochs of both are held"
  // The account is fenced too: a character of another account is none the account holds.
  let Match(store: wrong, accepter: mine, inviter: theirs) =
    matched(pool_size: 2)
  assert accept(
      store: wrong,
      accepter: AcceptParty(..mine, account_id: theirs.account_id),
      inviter: theirs,
    )
    == FriendshipAcceptRefused(role: Accepter, refusal: SideNotHeld)
    as "the account that does not hold the accepter stores nothing"
  assert rows_of(store: wrong, party: mine) == []
    && rows_of(store: wrong, party: theirs) == []
    as "no row on either side"
  account_store_support.stop(wrong)
  account_store_support.stop(store)
}

pub fn friendship_store_accept_of_a_character_deleted_after_its_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let Match(store:, accepter:, inviter:) = matched(pool_size: 2)
  // The character is held by its login's epoch, then deleted before the accept: the statement
  // finds no such character on that side, as it finds a stale epoch.
  delete(
    store:,
    account: accepter.account_id,
    character_id: store.character_id_number(accepter.character_id),
  )
  assert accept(store:, accepter:, inviter:)
    == FriendshipAcceptRefused(role: Accepter, refusal: SideNotHeld)
    as "the deleted accepter: nothing is stored"
  assert rows_of(store:, party: inviter) == [] as "and none for the inviter"
  let Match(store: other, accepter: mine, inviter: theirs) =
    matched(pool_size: 2)
  delete(
    store: other,
    account: theirs.account_id,
    character_id: store.character_id_number(theirs.character_id),
  )
  assert accept(store: other, accepter: mine, inviter: theirs)
    == FriendshipAcceptRefused(role: Inviter, refusal: SideNotHeld)
    as "the deleted inviter: nothing is stored"
  assert rows_of(store: other, party: mine) == [] as "and none for the accepter"
  account_store_support.stop(other)
  account_store_support.stop(store)
}

pub fn friendship_store_accept_crossing_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let Match(store:, accepter:, inviter:) = matched(pool_size: 4)
  // Each round is a new pair of characters, so each round's two accepts make the rows: one by
  // each side naming the other as its inviter, started together. The locks are taken lower
  // character id first, so no round waits on itself.
  let rounds = 12
  let answers = process.new_subject()
  let pairs =
    list.map(number_support.counting(from: 1, count: rounds), fn(round) {
      let name = "Cross " <> lettered(round)
      let first =
        character_support.insert(
          pool: store.pool,
          account: accepter.account_id,
          name:,
          class_id: 1,
          path: 2,
        )
      let second =
        character_support.insert(
          pool: store.pool,
          account: inviter.account_id,
          name: "Other " <> lettered(round),
          class_id: 1,
          path: 2,
        )
      #(
        party(store:, account: accepter.account_id, character_id: first),
        party(store:, account: inviter.account_id, character_id: second),
      )
    })
  list.each(pairs, fn(pair) {
    let #(one, other) = pair
    let _one_accepts =
      process.spawn(fn() {
        process.send(answers, #(
          pair,
          accept(store:, accepter: one, inviter: other),
        ))
      })
    let _other_accepts =
      process.spawn(fn() {
        process.send(answers, #(
          pair,
          accept(store:, accepter: other, inviter: one),
        ))
      })
  })
  let received =
    list.map(number_support.counting(from: 1, count: rounds * 2), fn(_) {
      open_wait.received(from: answers, what: "every accept to be answered")
    })
  list.each(pairs, fn(pair) {
    let #(one, other) = pair
    let mine = rows_of(store:, party: one)
    let theirs = rows_of(store:, party: other)
    let assert [mine_row] = mine as "one row for the first character"
    let assert [theirs_row] = theirs as "one row for the second"
    assert mine_row.other_character_id
      == store.character_id_number(other.character_id)
      && theirs_row.other_character_id
      == store.character_id_number(one.character_id)
      as "each row names the other"
    // Both accepts answer the rows the table holds, each from its own side.
    let answered =
      list.filter_map(received, fn(row) {
        let #(of, answer) = row
        case of == pair {
          True -> Ok(answer)
          False -> Error(Nil)
        }
      })
    assert list.length(answered) == 2
      as "both accepts of the round are answered"
    assert list.all(answered, fn(answer) {
      answer == FriendshipsAccepted(accepter: mine_row, inviter: theirs_row)
      || answer == FriendshipsAccepted(accepter: theirs_row, inviter: mine_row)
    })
      as "each answers the stored rows, the accepter's first"
  })
  account_store_support.stop(store)
}

pub fn friendship_store_accept_and_an_add_by_the_other_party_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let Match(store:, accepter:, inviter:) = matched(pool_size: 8)
  // An accept takes the lower character id's row lock first. An add by the higher id's character
  // holds its own row lock and checks the foreign key to the lower's row, which a `for update`
  // lock refuses it; the accept waits for the higher's lock: a cycle the database ends by
  // refusing one of the two. Each round is a new pair, the accepter the higher id in the even
  // rounds and the inviter in the odd, and the accept and the add start together.
  let rounds = 16
  let answers = process.new_subject()
  let pairs =
    list.map(number_support.counting(from: 1, count: rounds), fn(round) {
      let low =
        character_support.insert(
          pool: store.pool,
          account: accepter.account_id,
          name: "Low " <> lettered(round),
          class_id: 1,
          path: 2,
        )
      let high =
        character_support.insert(
          pool: store.pool,
          account: inviter.account_id,
          name: "High " <> lettered(round),
          class_id: 1,
          path: 2,
        )
      let low_party =
        party(store:, account: accepter.account_id, character_id: low)
      let high_party =
        party(store:, account: inviter.account_id, character_id: high)
      #(low_party, high_party, int.is_even(round))
    })
  list.each(pairs, fn(round) {
    let #(low, high, accepter_is_high) = round
    let #(accepting, inviting) = case accepter_is_high {
      True -> #(high, low)
      False -> #(low, high)
    }
    let _accepts =
      process.spawn(fn() {
        process.send(answers, #(
          round,
          accept(store:, accepter: accepting, inviter: inviting),
        ))
      })
    let _adds =
      process.spawn(fn() {
        process.send(answers, #(
          round,
          add(
            store:,
            account: high.account_id,
            owner: store.character_id_number(high.character_id),
            epoch: high.session_epoch,
            other: store.character_id_number(low.character_id),
            friendship_type: Ignore,
            note: "",
          ),
        ))
      })
  })
  let received =
    list.map(number_support.counting(from: 1, count: rounds * 2), fn(_) {
      open_wait.received(
        from: answers,
        what: "every accept and add of every round to be answered",
      )
    })
  list.each(pairs, fn(round) {
    let #(_, high, _) = round
    assert list.length(list.filter(received, fn(answer) { answer.0 == round }))
      == 2
      as "the accept and the add of the round are both answered"
    assert list.length(rows_of(store:, party: high)) == 1
      as "the higher character holds one row about the lower, whichever came first"
  })
  account_store_support.stop(store)
}

/// The number in letters (a for 0 to j for 9), for a character name, which holds no digit
/// (`character_name` rule 0).
fn lettered(number: Int) -> String {
  number
  |> int.to_string
  |> string.to_graphemes
  |> list.map(fn(digit) {
    let assert Ok(position) = int.parse(digit) as "a digit"
    let assert Ok(letter) =
      string.to_graphemes("abcdefghij") |> list.drop(position) |> list.first
      as "a letter for a digit"
    letter
  })
  |> string.concat
}

/// `count` friend rows for the character `owner`, each about a new character of its account.
fn befriended(
  store store: Store,
  party owner: AcceptParty,
  count count: Int,
) -> Nil {
  list.each(number_support.counting(from: 1, count:), fn(number) {
    let other =
      character_support.insert(
        pool: store.pool,
        account: owner.account_id,
        name: "Friend " <> lettered(number),
        class_id: 1,
        path: 2,
      )
    let _row =
      added(
        store:,
        account: owner.account_id,
        owner: store.character_id_number(owner.character_id),
        epoch: owner.session_epoch,
        other:,
        friendship_type: Friend,
        note: "",
      )
    Nil
  })
}

/// A matched pair where the `full` side already holds `count` friend rows about other characters.
fn matched_with_friends(
  full full: store.AcceptRole,
  count count: Int,
) -> Match {
  let Match(store:, accepter:, inviter:) = matched(pool_size: 2)
  let side = case full {
    Accepter -> accepter
    Inviter -> inviter
  }
  befriended(store:, party: side, count:)
  Match(store:, accepter:, inviter:)
}

/// The accept stores both rows with `friendship.list_limit - 1` friend rows held, and no row with
/// `friendship.list_limit`, for the side `role`; a row of another type does not count.
fn assert_the_limit_holds_for(role role: store.AcceptRole) -> Nil {
  let Match(store:, accepter:, inviter:) =
    matched_with_friends(full: role, count: friendship.list_limit - 1)
  let assert FriendshipsAccepted(..) = accept(store:, accepter:, inviter:)
    as "a side with one row less than the limit takes the row"
  account_store_support.stop(store)
  let Match(store:, accepter:, inviter:) =
    matched_with_friends(full: role, count: friendship.list_limit)
  let full = case role {
    Accepter -> accepter
    Inviter -> inviter
  }
  let free = case role {
    Accepter -> inviter
    Inviter -> accepter
  }
  assert accept(store:, accepter:, inviter:)
    == FriendshipAcceptRefused(role:, refusal: ListFull)
    as "a side with the limit's rows takes none, and the answer names the side"
  assert list.length(rows_of(store:, party: full)) == friendship.list_limit
    as "the full side holds the rows it held"
  assert rows_of(store:, party: free) == []
    as "the other side holds no row of the pair either"
  account_store_support.stop(store)
}

pub fn friendship_store_accept_inviter_side_at_the_limit_test() -> Nil {
  use <- owned_test.run(60_000)
  assert_the_limit_holds_for(role: Inviter)
}

pub fn friendship_store_accept_accepter_side_at_the_limit_test() -> Nil {
  use <- owned_test.run(60_000)
  assert_the_limit_holds_for(role: Accepter)
}

pub fn friendship_store_accept_pair_held_as_another_type_test() -> Nil {
  use <- owned_test.run(60_000)
  // The row of another type is held by the accepter, then by the inviter, as an ignore and as a
  // rival.
  let cases = [
    #(Accepter, Ignore, ignore_number),
    #(Accepter, Rival, rival_number),
    #(Inviter, Ignore, ignore_number),
    #(Inviter, Rival, rival_number),
  ]
  list.each(cases, fn(held) {
    let #(side, friendship_type, number) = held
    let Match(store:, accepter:, inviter:) = matched(pool_size: 2)
    let #(owner, other) = case side {
      Accepter -> #(accepter, inviter)
      Inviter -> #(inviter, accepter)
    }
    let id =
      added(
        store:,
        account: owner.account_id,
        owner: store.character_id_number(owner.character_id),
        epoch: owner.session_epoch,
        other: store.character_id_number(other.character_id),
        friendship_type:,
        note: "",
      )
    assert accept(store:, accepter:, inviter:)
      == FriendshipAcceptRefused(role: side, refusal: PairHeld)
      as "a row of another type for the pair stops the accept and names its side"
    assert rows_of(store:, party: owner)
      == [
        HeldFriendship(
          friendship_id: id,
          other_character_id: store.character_id_number(other.character_id),
          friendship_type: number,
          note: "",
        ),
      ]
      as "the row stays as it was"
    assert rows_of(store:, party: other) == []
      as "and the other side holds no row"
    account_store_support.stop(store)
  })
  // A friend-and-rival row is a friend row: it is kept, and the other side's row is made.
  let Match(store:, accepter:, inviter:) = matched(pool_size: 2)
  let id =
    added(
      store:,
      account: accepter.account_id,
      owner: store.character_id_number(accepter.character_id),
      epoch: accepter.session_epoch,
      other: store.character_id_number(inviter.character_id),
      friendship_type: FriendAndRival,
      note: "",
    )
  let assert FriendshipsAccepted(accepter: mine, inviter: theirs) =
    accept(store:, accepter:, inviter:)
    as "a friend-and-rival row does not stop the accept"
  assert mine.friendship_id == id
    && mine.friendship_type == friend_and_rival_number
    as "it keeps its type"
  assert rows_of(store:, party: inviter) == [theirs]
    as "the other side's row is made"
  account_store_support.stop(store)
}

pub fn friendship_store_accept_database_away_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let home = account_store_support.start_store_in(database:, pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store: home, class_id: 1)
  let accepter = party(store: home, account:, character_id: mine)
  let inviter = party(store: home, account:, character_id: theirs)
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
  assert account_store_support.ask(
      store: cut_off,
      request: Friendships(AcceptFriendship(
        accepter:,
        inviter:,
        limit: friendship.list_limit,
      )),
    )
    == Unavailable
    as "an accept with the database away is unavailable"
  assert rows_of(store: home, party: accepter) == []
    && rows_of(store: home, party: inviter) == []
    as "and stores no row"
  account_store_support.stop(cut_off)
  account_store_support.stop(home)
}
