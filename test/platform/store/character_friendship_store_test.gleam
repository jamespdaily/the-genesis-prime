//// The ignored and rival entries of a character on the real store, against a migrated database of
//// the test's own (`test/support/database_support.gleam`). No code writes a row yet, so each test
//// plants its rows with SQL, as `character_tradeskill_store_test.gleam` does. Expected values come
//// from these places.
//// - `0x1405dab80`: the client draws a friendship id below 2^48 as "(Temporary)", so the table's
////   own ids start at 2^48 (281474976710656) and the table refuses one below it.
//// - `lua.FriendshipLib.CharacterFriendshipType` and `0x1405dab80`: the types the client names are
////   0 (Friend), 1 (Ignore), 3 (Rival) and 4 (Friend and Rival); the table refuses any other.
//// - `priv/migrations/0074_character_friendship.sql`: one row for each owner and other character,
////   deleted with either character, with the checks named below.
//// - The store's contract in the doc comment of `CharacterLoaded`
////   (`genesis_prime/platform/store/store`): the rows come back ordered by friendship id, the
////   character's own only, and the load is one transaction, so a failed read ends the worker and
////   keeps no epoch raise.

import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/service/service.{ToWorker}
import genesis_prime/platform/store/store.{
  type AccountId, CharacterDeleted, CharacterLoaded, DeleteCharacter, Deleted,
  ForSelect, HeldFriendship, LoadCharacter, Select, World,
}
import genesis_prime/platform/store/worker
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/list
import gleam/result
import gleam/string
import platform/store/account_store_support.{type Store}
import pog
import root/ask_support
import support/already_there
import support/character_support
import tools/owned_test

/// The least id the table gives and holds: 2^48, the first id the client does not draw as
/// "(Temporary)" (`0x1405dab80`).
const first_id = 281_474_976_710_656

/// A row planted in the table: the id the database gave it, or the error it gave.
fn plant(
  store store: Store,
  character_id character_id: Int,
  other_character_id other_character_id: Int,
  friendship_type friendship_type: Int,
  note note: String,
) -> Result(Int, pog.QueryError) {
  pog.query(
    "insert into character_friendship (character_id, other_character_id, friendship_type, note) values ($1, $2, $3, $4) returning friendship_id",
  )
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(other_character_id))
  |> pog.parameter(pog.int(friendship_type))
  |> pog.parameter(pog.text(note))
  |> pog.returning(decode.at([0], decode.int))
  |> pog.execute(store.pool)
  |> result.map(fn(returned) {
    let assert [friendship_id] = returned.rows
      as "an insert returns its row's id"
    friendship_id
  })
}

/// A row planted with the id given, which the identity column refuses unless the insert says it
/// overrides the system's value.
fn plant_with_id(
  store store: Store,
  friendship_id friendship_id: Int,
  character_id character_id: Int,
  other_character_id other_character_id: Int,
) -> Result(Nil, pog.QueryError) {
  pog.query(
    "insert into character_friendship (friendship_id, character_id, other_character_id, friendship_type) overriding system value values ($1, $2, $3, 1)",
  )
  |> pog.parameter(pog.int(friendship_id))
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(other_character_id))
  |> pog.execute(store.pool)
  |> result.replace(Nil)
}

/// A statement the table is to refuse the way a null does, or the error it gave.
fn execute(store store: Store, sql sql: String) -> Result(Nil, pog.QueryError) {
  pog.query(sql) |> pog.execute(store.pool) |> result.replace(Nil)
}

/// The session epoch and the held entries a load of the character gives.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(store.SessionEpoch, List(store.HeldFriendship)) {
  let assert CharacterLoaded(session_epoch:, friendships:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(character_id),
    )
  #(session_epoch, friendships)
}

/// How many rows the table holds in all.
fn rows_in_all(store store: Store) -> Int {
  let assert Ok(counted) =
    pog.query("select count(*) from character_friendship")
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the table is there to count"
  case counted.rows {
    [count] -> count
    _ -> panic as "a count is one row"
  }
}

pub fn character_friendship_table_constraints_test() -> Nil {
  use <- owned_test.run(60_000)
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
  // A plain insert takes the next id of the table's own, from 2^48, and two characters
  // ignoring each other hold two rows and two ids.
  let assert Ok(mine_ignores) =
    plant(
      store:,
      character_id: mine,
      other_character_id: theirs,
      friendship_type: 1,
      note: "",
    )
    as "a plain insert is stored"
  let assert Ok(theirs_ignores) =
    plant(
      store:,
      character_id: theirs,
      other_character_id: mine,
      friendship_type: 1,
      note: "",
    )
    as "the other character's entry of the same two characters is another row"
  assert mine_ignores >= first_id
    as "the first id is at least 2^48, so the client does not draw it as temporary"
  assert theirs_ignores > mine_ignores as "a later row gets a higher id"
  assert rows_in_all(store:) == 2 as "the two entries are two rows"
  // The row planted as (character, other character, type), the constraint that refuses it and
  // why. Each is made so that only the named constraint refuses it.
  let no_character = 9_000_000_000
  let refused = [
    #(
      mine,
      mine,
      1,
      "character_friendship_not_self",
      "a character is not its own entry",
    ),
    #(
      mine,
      theirs,
      3,
      "character_friendship_one_per_pair",
      "a second row for the same owner and other character, of another type",
    ),
    #(
      mine,
      third,
      2,
      "character_friendship_type_is_named_by_the_client",
      "type 2, which the client does not name",
    ),
    #(
      mine,
      third,
      -1,
      "character_friendship_type_is_named_by_the_client",
      "type below 0",
    ),
    #(
      mine,
      third,
      5,
      "character_friendship_type_is_named_by_the_client",
      "type 5, above the named ones",
    ),
    #(
      no_character,
      third,
      1,
      "character_friendship_character_exists",
      "an owner that does not exist",
    ),
    #(
      mine,
      no_character,
      1,
      "character_friendship_other_character_exists",
      "an other character that does not exist",
    ),
  ]
  list.each(refused, fn(row) {
    let #(character_id, other_character_id, friendship_type, constraint, why) =
      row
    let assert Error(pog.ConstraintViolated(constraint: given, ..)) =
      plant(
        store:,
        character_id:,
        other_character_id:,
        friendship_type:,
        note: "",
      )
      as why
    assert given == constraint as why
  })
  // An id below 2^48 is refused, as a row the database numbers itself never has one.
  list.each([1, first_id - 1], fn(friendship_id) {
    let assert Error(pog.ConstraintViolated(constraint: given, ..)) =
      plant_with_id(
        store:,
        friendship_id:,
        character_id: mine,
        other_character_id: third,
      )
      as "an id below 2^48 is refused"
    assert given == "character_friendship_id_is_not_temporary"
      as "an id below 2^48 breaks the check that names it"
  })
  // A null owner, other character or type is refused whether the row names it or leaves it out.
  list.each(
    [
      "insert into character_friendship (character_id, other_character_id, friendship_type) values (null, 1, 1)",
      "insert into character_friendship (character_id, other_character_id, friendship_type) values (1, null, 1)",
      "insert into character_friendship (character_id, other_character_id, friendship_type) values (1, 2, null)",
      "insert into character_friendship (character_id, other_character_id, friendship_type, note) values (1, 2, 1, null)",
      "insert into character_friendship (character_id, other_character_id) values (1, 2)",
    ],
    fn(sql) {
      let assert Error(pog.PostgresqlError(code: "23502", ..)) =
        execute(store:, sql:)
        as { "a null is refused: " <> sql }
      Nil
    },
  )
  assert rows_in_all(store:) == 2 as "a refused row stores nothing"
  // The types the client names are stored, each on a pair of its own.
  assert result.is_ok(plant(
    store:,
    character_id: third,
    other_character_id: mine,
    friendship_type: 0,
    note: "",
  ))
    as "type 0, Friend, is stored"
  assert result.is_ok(plant(
    store:,
    character_id: third,
    other_character_id: theirs,
    friendship_type: 3,
    note: "",
  ))
    as "type 3, Rival, is stored"
  assert result.is_ok(plant(
    store:,
    character_id: mine,
    other_character_id: third,
    friendship_type: 4,
    note: "",
  ))
    as "type 4, Friend and Rival, is stored"
  assert rows_in_all(store:) == 5 as "the three named types add three rows"
  // The note is the client's text rule FriendshipNote: 0 to 32 characters, no line break. A
  // note the client's own sender would refuse is not stored, so the 0x3be list never carries one.
  list.each(
    [
      #(string.repeat("n", 33), "a note of 33 characters"),
      #("two\nlines", "a note with a line feed"),
      #("one\rline", "a note with a carriage return"),
    ],
    fn(row) {
      let #(note, why) = row
      let assert Error(pog.ConstraintViolated(constraint: given, ..)) =
        plant(
          store:,
          character_id: theirs,
          other_character_id: third,
          friendship_type: 1,
          note:,
        )
        as why
      assert given == "character_friendship_note_fits_the_client" as why
    },
  )
  assert rows_in_all(store:) == 5 as "a refused note stores nothing"
  assert result.is_ok(plant(
    store:,
    character_id: theirs,
    other_character_id: third,
    friendship_type: 1,
    note: string.repeat("n", 32),
  ))
    as "a note of 32 characters is stored"
  assert rows_in_all(store:) == 6 as "the 32 character note adds one row"
  account_store_support.stop(store)
}

pub fn character_friendship_store_delete_character_test() -> Nil {
  use <- owned_test.run(60_000)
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
  // One row where `mine` is the owner, one where it is the other character, and one of the two
  // others that does not touch it.
  let assert Ok(_) =
    plant(
      store:,
      character_id: mine,
      other_character_id: theirs,
      friendship_type: 1,
      note: "",
    )
    as "the row of the owner"
  let assert Ok(_) =
    plant(
      store:,
      character_id: third,
      other_character_id: mine,
      friendship_type: 3,
      note: "",
    )
    as "the row of the other character"
  let assert Ok(kept) =
    plant(
      store:,
      character_id: third,
      other_character_id: theirs,
      friendship_type: 1,
      note: "kept",
    )
    as "the row of the two others"
  assert rows_in_all(store:) == 3 as "the three rows are stored"
  let assert ForSelect(Deleted(answer)) =
    account_store_support.ask(
      store:,
      request: Select(DeleteCharacter(account, store.character_id(mine))),
    )
    as "a delete is answered with a delete's answer"
  assert answer == CharacterDeleted as "the store deletes the character"
  assert rows_in_all(store:) == 1
    as "the row where the character was the owner and the row where it was the other character are both gone"
  assert loaded(store:, account:, character_id: third).1
    == [
      HeldFriendship(
        friendship_id: kept,
        other_character_id: theirs,
        friendship_type: 1,
        note: "kept",
      ),
    ]
    as "the row of the two others stays"
  account_store_support.stop(store)
}

pub fn character_friendship_store_load_test() -> Nil {
  use <- owned_test.run(60_000)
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
  assert loaded(store:, account:, character_id: mine).1 == []
    as "a character with no row loads an empty list"
  // `third` is the other character of the first row and `theirs` of the second, so the order
  // of the other characters' ids is the reverse of the order of the rows' ids. A row of each of
  // the others is planted too.
  let assert Ok(first) =
    plant(
      store:,
      character_id: mine,
      other_character_id: third,
      friendship_type: 4,
      note: "Ward",
    )
    as "the first row"
  let assert Ok(second) =
    plant(
      store:,
      character_id: mine,
      other_character_id: theirs,
      friendship_type: 1,
      note: "",
    )
    as "the second row"
  let assert Ok(other_owner) =
    plant(
      store:,
      character_id: theirs,
      other_character_id: mine,
      friendship_type: 3,
      note: "Rival",
    )
    as "a row of another owner"
  assert first < second as "the first row has the lower id"
  assert loaded(store:, account:, character_id: mine).1
    == [
      HeldFriendship(
        friendship_id: first,
        other_character_id: third,
        friendship_type: 4,
        note: "Ward",
      ),
      HeldFriendship(
        friendship_id: second,
        other_character_id: theirs,
        friendship_type: 1,
        note: "",
      ),
    ]
    as "the rows come back in friendship id order, with their notes, and the other owner's row is not among them"
  assert loaded(store:, account:, character_id: theirs).1
    == [
      HeldFriendship(
        friendship_id: other_owner,
        other_character_id: mine,
        friendship_type: 3,
        note: "Rival",
      ),
    ]
    as "the other owner sees only its own"
  assert loaded(store:, account:, character_id: third).1 == []
    as "a character that is only the other end of rows holds none of them"
  account_store_support.stop(store)
}

pub fn a_failed_friendship_read_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let assert Ok(row) =
    plant(
      store:,
      character_id: mine,
      other_character_id: theirs,
      friendship_type: 1,
      note: "",
    )
    as "the row is stored"
  let #(epoch_before, held) = loaded(store:, account:, character_id: mine)
  assert list.map(held, fn(entry) { entry.friendship_id }) == [row]
    as "the load reads the row while the table is there"
  // With the table gone the read fails in the database, which is a bug in the schema or the
  // query and not an outside failure: the worker crashes and answers nothing, as it does for a
  // failed read of any other list of the load.
  let assert Ok(_) =
    execute(
      store:,
      sql: "alter table character_friendship rename to character_friendship_away",
    )
    as "the table is renamed"
  let replies = process.new_subject()
  let assert Ok(ToWorker(pid:)) =
    worker.ask(
      store.name,
      World(LoadCharacter(account, store.character_id(mine), 0)),
      account_store_support.ask_deadline(),
      fn(answer) { process.send(replies, answer) },
    )
    as "the load starts a worker"
  let reason =
    ask_support.ended(
      watched: process.monitor(pid),
      what: "the load's worker to end",
    )
  assert reason != process.Normal
    as "the worker ended on the failed read, not by answering"
  already_there.nothing(
    on: replies,
    because: "the worker that would send the answer has ended, and its down signal came after anything it sent",
  )
  let assert Ok(_) =
    execute(
      store:,
      sql: "alter table character_friendship_away rename to character_friendship",
    )
    as "the table is renamed back"
  let #(epoch_after, held) = loaded(store:, account:, character_id: mine)
  assert list.map(held, fn(entry) { entry.friendship_id }) == [row]
    as "the next load reads the row again"
  assert store.session_epoch_number(epoch_after)
    == store.session_epoch_number(epoch_before) + 1
    as "the failed load's transaction ended, so the epoch it raised was not kept"
  account_store_support.stop(store)
}

pub fn the_friendship_load_brings_each_friends_card_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let third =
    character_support.insert_at_level(
      pool: store.pool,
      account:,
      name: "Cy Dee",
      class_id: 4,
      path: 1,
      level: 17,
    )
  account_store_support.set_saved_back(
    pool: store.pool,
    character_id: third,
    seconds: 172_800,
  )
  let assert Ok(_) =
    plant(
      store:,
      character_id: mine,
      other_character_id: third,
      friendship_type: 0,
      note: "",
    )
    as "a friend"
  let assert Ok(_) =
    plant(
      store:,
      character_id: mine,
      other_character_id: theirs,
      friendship_type: 4,
      note: "",
    )
    as "a friend and rival"
  let card = fn(character_id, name, class_id, path, level) {
    store.CharacterInfo(
      character_id: store.character_id(character_id),
      name:,
      faction_id: 166,
      class_id: ClassId(class_id),
      path:,
      level:,
      last_saved_ms: account_store_support.character_int(
        store:,
        column: "(extract(epoch from last_saved_at) * 1000)::bigint",
        character_id:,
      ),
    )
  }
  let assert CharacterLoaded(friend_cards:, ..) =
    account_store_support.load_character(
      store:,
      account:,
      character_id: store.character_id(mine),
    )
  assert friend_cards
    == [card(third, "Cy Dee", 4, 1, 17), card(theirs, "Abe Cd", 1, 2, 9)]
  account_store_support.stop(store)
}
