//// The two tables of the custom chat channels on a real database of the test's own
//// (`test/support/database_support.gleam`): the rows they refuse, the defaults they fill and what
//// a delete cascades to. The rows are seeded with SQL (`test/support/chat_store_support.gleam`),
//// and the requests on the tables are tested in `chat_store_test`. Expected values come from
//// these places.
//// - `priv/migrations/0092_chat_channel.sql`: the checks, keys, foreign keys and indexes by the
////   names below. The 1 to 32 limits of a name and a password are this project's own guess, as
////   the client states none.
//// - `priv/migrations/0005_character_name_unique_in_icu.sql`: the fold `lower(name collate
////   "und-x-icu")` that makes "Ärzte" and "ärzte" one name, which the channel name's unique index
////   takes too.
//// - `priv/migrations/0086_named_schemas.sql`: every table lives in the schema of its owner.

import genesis_prime/platform/store/store.{
  CharacterDeleted, DeleteCharacter, Deleted, ForSelect, Select,
}
import gleam/dynamic/decode
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import platform/store/account_store_support
import pog
import support/chat_store_support.{Cast}
import tools/owned_test

/// The constraint the error names, for an error that is a constraint's.
fn constraint_of(refused: Result(a, pog.QueryError)) -> String {
  let assert Error(pog.ConstraintViolated(constraint:, ..)) = refused
    as "the table refused the row for a constraint"
  constraint
}

pub fn character_chat_table_constraints_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Cast(store:, characters: [mine, theirs, ..], ..) =
    chat_store_support.cast(pool_size: 1, characters: 2)
  let assert Ok(guild) =
    chat_store_support.insert_channel(store:, name: "Guild", password: None)
    as "a plain channel is stored"
  let assert Ok(_) =
    chat_store_support.insert_channel(store:, name: "Ärzte", password: None)
    as "a channel named with a letter beyond A to Z is stored"
  let assert Ok(Nil) =
    chat_store_support.insert_member(
      store:,
      channel: guild,
      character: mine,
      owner: True,
      moderator: False,
    )
    as "the first member, an owner, is stored"
  let no_channel = 9_000_000_000
  let no_character = 9_000_000_000
  let channel = fn(name, password) {
    chat_store_support.insert_channel(store:, name:, password:)
    |> constraint_of
  }
  let member = fn(channel_id, character_id, owner, moderator) {
    chat_store_support.insert_member(
      store:,
      channel: channel_id,
      character: character_id,
      owner:,
      moderator:,
    )
    |> constraint_of
  }
  // Each row is the constraint the table names and why the row trips it, and only it.
  let refused = [
    #(channel("", None), "character_chat_channel_name_fits", "an empty name"),
    #(
      channel(string.repeat("n", 33), None),
      "character_chat_channel_name_fits",
      "a name of 33 characters",
    ),
    #(
      channel("Open", Some("")),
      "character_chat_channel_password_fits",
      "an empty password, which is no password and is stored as null",
    ),
    #(
      channel("Open", Some(string.repeat("p", 33))),
      "character_chat_channel_password_fits",
      "a password of 33 characters",
    ),
    #(
      member(guild, theirs, True, False),
      "character_chat_member_one_owner",
      "a second owner of a channel",
    ),
    #(
      member(guild, mine, False, False),
      "character_chat_member_pkey",
      "a character in a channel twice",
    ),
    #(
      member(no_channel, theirs, False, False),
      "character_chat_member_channel_exists",
      "a member of a channel that does not exist",
    ),
    #(
      member(guild, no_character, False, False),
      "character_chat_member_character_exists",
      "a member that is no character",
    ),
    #(
      member(guild, theirs, True, True),
      "character_chat_member_owner_is_not_moderator",
      "a member that is owner and moderator",
    ),
    #(
      channel("ärzte", None),
      "character_chat_channel_name_unique",
      "a name equal to an existing one under the ICU fold, \"Ärzte\" against \"ärzte\"",
    ),
  ]
  list.each(refused, fn(row) {
    let #(given, constraint, why) = row
    assert given == constraint as why
  })
  assert list.length(chat_store_support.channels(store:)) == 2
    as "a refused row stores nothing: the two channels stand"
  assert chat_store_support.rows(store:)
    == [
      chat_store_support.Row(
        channel_id: guild,
        character_id: mine,
        is_owner: True,
        is_moderator: False,
        is_muted: False,
      ),
    ]
    as "and the one member"
  // A password of 32 characters and a name of 32 are the limits that are stored.
  assert chat_store_support.insert_channel(
      store:,
      name: string.repeat("n", 32),
      password: Some(string.repeat("p", 32)),
    )
    |> result.is_ok
    as "the limits of 32 are stored"
  account_store_support.stop(store)
}

pub fn a_channel_name_is_unique_whatever_its_case_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, ..) = chat_store_support.cast(pool_size: 1, characters: 1)
  let assert Ok(first) =
    chat_store_support.insert_channel(store:, name: "Guild", password: None)
    as "the first spelling is stored"
  assert chat_store_support.insert_channel(
      store:,
      name: "gUILD",
      password: None,
    )
    |> constraint_of
    == "character_chat_channel_name_unique"
    as "the second spelling is refused by the index"
  assert chat_store_support.channels(store:)
    == [
      chat_store_support.Channel(
        channel_id: first,
        name: "Guild",
        password: None,
      ),
    ]
    as "the first spelling is the one stored"
  account_store_support.stop(store)
}

pub fn a_new_member_is_plain_and_joined_now_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Cast(store:, characters: [mine, ..], ..) =
    chat_store_support.cast(pool_size: 1, characters: 1)
  let assert Ok(guild) =
    chat_store_support.insert_channel(store:, name: "Guild", password: None)
    as "the channel is stored"
  let assert Ok(returned) =
    pog.query(
      "insert into \"character\".character_chat_member (channel_id, character_id, slot) values ($1, $2, 1) returning is_owner, is_moderator, is_muted, joined_at = now()",
    )
    |> pog.parameter(pog.int(guild))
    |> pog.parameter(pog.int(mine))
    |> pog.returning({
      use is_owner <- decode.field(0, decode.bool)
      use is_moderator <- decode.field(1, decode.bool)
      use is_muted <- decode.field(2, decode.bool)
      use joined_now <- decode.field(3, decode.bool)
      decode.success(#(is_owner, is_moderator, is_muted, joined_now))
    })
    |> pog.execute(store.pool)
    as "a member with only the key and its number is stored"
  assert returned.rows == [#(False, False, False, True)]
    as "the three flags are false and the join moment is the transaction's"
  account_store_support.stop(store)
}

pub fn deleting_a_channel_deletes_its_members_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Cast(store:, characters: [mine, theirs, ..], ..) =
    chat_store_support.cast(pool_size: 1, characters: 2)
  let assert Ok(guild) =
    chat_store_support.insert_channel(store:, name: "Guild", password: None)
    as "the channel is stored"
  let assert Ok(other) =
    chat_store_support.insert_channel(store:, name: "Other", password: None)
    as "a second channel is stored"
  let assert Ok(Nil) =
    chat_store_support.insert_member(
      store:,
      channel: guild,
      character: mine,
      owner: True,
      moderator: False,
    )
    as "a member of the first"
  let assert Ok(Nil) =
    chat_store_support.insert_member(
      store:,
      channel: guild,
      character: theirs,
      owner: False,
      moderator: False,
    )
    as "another member of the first"
  let assert Ok(Nil) =
    chat_store_support.insert_member(
      store:,
      channel: other,
      character: mine,
      owner: True,
      moderator: False,
    )
    as "a member of the second"
  chat_store_support.run(
    store:,
    sql: "delete from \"character\".character_chat_channel where name = 'Guild'",
  )
  assert list.map(chat_store_support.rows(store:), fn(row) {
      #(row.channel_id, row.character_id)
    })
    == [#(other, mine)]
    as "the channel's members went with it and the other channel's stand"
  account_store_support.stop(store)
}

pub fn deleting_a_character_deletes_its_membership_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Cast(store:, account:, characters: [mine, theirs, ..], ..) =
    chat_store_support.cast(pool_size: 1, characters: 2)
  let assert Ok(guild) =
    chat_store_support.insert_channel(store:, name: "Guild", password: None)
    as "the channel is stored"
  let assert Ok(Nil) =
    chat_store_support.insert_member(
      store:,
      channel: guild,
      character: mine,
      owner: True,
      moderator: False,
    )
    as "a member"
  let assert Ok(Nil) =
    chat_store_support.insert_member(
      store:,
      channel: guild,
      character: theirs,
      owner: False,
      moderator: False,
    )
    as "another member"
  assert account_store_support.ask(
      store:,
      request: Select(DeleteCharacter(account, store.character_id(theirs))),
    )
    == ForSelect(Deleted(CharacterDeleted))
    as "the store deletes the character"
  assert list.map(chat_store_support.rows(store:), fn(row) { row.character_id })
    == [mine]
    as "the deleted character's place went with it and the other's stands"
  account_store_support.stop(store)
}

pub fn the_two_chat_tables_are_in_the_character_schema_test() -> Nil {
  use <- owned_test.run(60_000)
  let Cast(store:, ..) = chat_store_support.cast(pool_size: 1, characters: 1)
  let assert Ok(returned) =
    pog.query(
      "select table_name || '.' || table_schema from information_schema.tables where table_name like 'character_chat_%' union all select proname || '.' || nspname from pg_proc join pg_namespace on pg_namespace.oid = pronamespace where proname like 'character_chat_%' order by 1",
    )
    |> pog.returning(decode.at([0], decode.string))
    |> pog.execute(store.pool)
    as "the objects were read"
  assert returned.rows
    == [
      "character_chat_channel.character",
      "character_chat_member.character",
      "character_chat_member_left.character",
    ]
    as "both tables and the function that keeps a channel whole are in the character schema"
  account_store_support.stop(store)
}
