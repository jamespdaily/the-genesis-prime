//// The tradeskills a character knows on the real store, against a migrated database of the test's
//// own (`test/support/database_support.gleam`). Each test plants its rows with SQL; a load stores the
//// Cooking a character lacks (`store/hobby`). Expected values come from these places.
//// - `priv/migrations/0065_character_tradeskill.sql`: one row for each character and tradeskill,
////   deleted with the character, a check that the tradeskill id is above 0 and a check that the
////   experience is 0 to 4294967295.
//// - The experience is one 32-bit word as the client reads it (`0x1400a3850` reads it with
////   `ReadBits32` at the record's +4), and the client does not cap it, so the table keeps the
////   whole word and decides no tradeskill does not exist.
//// - The store's contract in the doc comment of `CharacterLoaded`
////   (`genesis_prime/platform/store/store`): the rows come back ordered by tradeskill, a
////   character's own only, an inactive one included (the book keeps its experience).

import genesis_prime/platform/store/store.{
  type AccountId, CharacterLoaded, ForWorld, HeldTradeskill, LoadCharacter,
  World,
}
import gleam/dynamic/decode
import gleam/list
import gleam/result
import platform/store/account_store_support.{type Store}
import pog
import tools/owned_test

/// A row planted in the table, or the error the database gave.
fn plant(
  store store: Store,
  character_id character_id: Int,
  tradeskill_id tradeskill_id: Int,
  experience experience: Int,
  active active: Bool,
) -> Result(Nil, pog.QueryError) {
  pog.query(
    "insert into character_tradeskill (character_id, tradeskill_id, experience, active) values ($1, $2, $3, $4)",
  )
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(tradeskill_id))
  |> pog.parameter(pog.int(experience))
  |> pog.parameter(pog.bool(active))
  |> pog.execute(store.pool)
  |> result.replace(Nil)
}

/// The held tradeskills a load of the character gives.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> List(store.HeldTradeskill) {
  let assert ForWorld(CharacterLoaded(tradeskills:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  tradeskills
}

/// How many rows the table holds for the character.
fn rows_of(store store: Store, character_id character_id: Int) -> Int {
  let assert Ok(counted) =
    pog.query(
      "select count(*) from character_tradeskill where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the table is there to count"
  case counted.rows {
    [count] -> count
    _ -> panic as "a count is one row"
  }
}

pub fn a_load_gives_only_the_stored_tradeskills_of_the_character_in_id_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  assert loaded(store:, account:, character_id: mine)
    == [HeldTradeskill(tradeskill_id: 2, experience: 0, active: True)]
    as "a character with no row loads Cooking, which the load gives it"
  // Planted out of id order, one of them not active, and a row of the other character.
  assert plant(
      store:,
      character_id: mine,
      tradeskill_id: 12,
      experience: 300,
      active: True,
    )
    == Ok(Nil)
  assert plant(
      store:,
      character_id: mine,
      tradeskill_id: 1,
      experience: 0,
      active: True,
    )
    == Ok(Nil)
  assert plant(
      store:,
      character_id: mine,
      tradeskill_id: 7,
      experience: 4_294_967_295,
      active: False,
    )
    == Ok(Nil)
  assert plant(
      store:,
      character_id: theirs,
      tradeskill_id: 2,
      experience: 5,
      active: True,
    )
    == Ok(Nil)
  assert loaded(store:, account:, character_id: mine)
    == [
      HeldTradeskill(tradeskill_id: 1, experience: 0, active: True),
      HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
      HeldTradeskill(tradeskill_id: 7, experience: 4_294_967_295, active: False),
      HeldTradeskill(tradeskill_id: 12, experience: 300, active: True),
    ]
    as "the rows come back in tradeskill id order, the inactive one with its experience, and the other character's row is not among them"
  assert loaded(store:, account:, character_id: theirs)
    == [HeldTradeskill(tradeskill_id: 2, experience: 5, active: True)]
    as "the other character sees only its own"
  account_store_support.stop(store)
}

pub fn a_deleted_character_takes_its_tradeskill_rows_with_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  list.each([#(mine, 1), #(mine, 12), #(theirs, 1)], fn(row) {
    assert plant(
        store:,
        character_id: row.0,
        tradeskill_id: row.1,
        experience: 10,
        active: True,
      )
      == Ok(Nil)
      as "the rows are planted"
  })
  assert rows_of(store:, character_id: mine) == 2
    as "the character holds its two rows before it is deleted"
  assert pog.query("delete from character where character_id = $1")
    |> pog.parameter(pog.int(mine))
    |> pog.execute(store.pool)
    |> result.is_ok
    as "the character is deleted"
  assert rows_of(store:, character_id: mine) == 0
    as "the foreign key's cascade deletes the character's rows"
  assert loaded(store:, account:, character_id: theirs)
    == [
      HeldTradeskill(tradeskill_id: 1, experience: 10, active: True),
      HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
    ]
    as "deleting a character leaves the others' rows"
  account_store_support.stop(store)
}

pub fn the_tradeskill_table_refuses_what_its_checks_name_and_keeps_what_they_allow_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  let no_character = 9_000_000_000
  // The row planted as (character, tradeskill, experience), the constraint that refuses it and
  // why.
  let refused = [
    #(
      mine,
      0,
      0,
      "character_tradeskill_id_is_positive",
      "a tradeskill id is above 0",
    ),
    #(
      mine,
      -1,
      0,
      "character_tradeskill_id_is_positive",
      "a tradeskill id below 0",
    ),
    #(
      mine,
      1,
      -1,
      "character_tradeskill_experience_in_range",
      "the experience is a 32-bit unsigned word: below 0",
    ),
    #(
      mine,
      1,
      4_294_967_296,
      "character_tradeskill_experience_in_range",
      "the experience is a 32-bit unsigned word: above 4294967295",
    ),
    #(
      no_character,
      1,
      0,
      "character_tradeskill_character_exists",
      "a character that does not exist holds no tradeskill",
    ),
  ]
  list.each(refused, fn(row) {
    let #(character_id, tradeskill_id, experience, constraint, why) = row
    let assert Error(pog.ConstraintViolated(constraint: given, ..)) =
      plant(store:, character_id:, tradeskill_id:, experience:, active: True)
      as why
    assert given == constraint as why
  })
  assert rows_of(store:, character_id: mine) == 0
    as "a refused row stores nothing"
  // The edges the checks allow: the least and the most the word holds.
  list.each([#(1, 0), #(2, 4_294_967_295)], fn(row) {
    assert plant(
        store:,
        character_id: mine,
        tradeskill_id: row.0,
        experience: row.1,
        active: False,
      )
      == Ok(Nil)
      as "an experience of 0 and of 4294967295 are stored"
  })
  assert loaded(store:, account:, character_id: mine)
    == [
      HeldTradeskill(tradeskill_id: 1, experience: 0, active: False),
      HeldTradeskill(tradeskill_id: 2, experience: 4_294_967_295, active: False),
    ]
    as "the edges are stored whole"
  let assert Error(pog.ConstraintViolated(constraint: given, ..)) =
    plant(
      store:,
      character_id: mine,
      tradeskill_id: 1,
      experience: 5,
      active: True,
    )
    as "a second row for the same character and tradeskill is refused"
  assert given == "character_tradeskill_pkey"
    as "the primary key keeps one row for each character and tradeskill"
  account_store_support.stop(store)
}

/// A character made before the hobby holds no row of it: its load stores Cooking once.
pub fn an_old_character_loads_with_cooking_stored_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 1)
  list.each([16, 17], fn(tradeskill_id) {
    assert plant(
        store:,
        character_id: mine,
        tradeskill_id:,
        experience: 10,
        active: True,
      )
      == Ok(Nil)
  })
  let expected = [
    HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
    HeldTradeskill(tradeskill_id: 16, experience: 10, active: True),
    HeldTradeskill(tradeskill_id: 17, experience: 10, active: True),
  ]
  assert loaded(store:, account:, character_id: mine) == expected
    as "the load gives Cooking with the two the character held"
  assert rows_of(store:, character_id: mine) == 3 as "and stores it"
  assert loaded(store:, account:, character_id: mine) == expected
  assert rows_of(store:, character_id: mine) == 3 as "once"
  account_store_support.stop(store)
}

fn set_level(
  store store: Store,
  character_id character_id: Int,
  level level: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query("update character set level = $2 where character_id = $1")
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(level))
    |> pog.execute(store.pool)
    as "the level is set"
  Nil
}

/// The client says Runecrafting is learned by itself at level 15 (LevelUpUnlock 131, text
/// 451472) and grants it nowhere, so the load stores it.
pub fn a_load_at_level_15_stores_runecrafting_and_below_it_does_not_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, high, low) =
    account_store_support.two_characters(store:, class_id: 1)
  set_level(store:, character_id: high, level: 15)
  set_level(store:, character_id: low, level: 14)
  let cooking = HeldTradeskill(tradeskill_id: 2, experience: 0, active: True)
  let runecrafting =
    HeldTradeskill(tradeskill_id: 22, experience: 0, active: True)
  assert loaded(store:, account:, character_id: high) == [cooking, runecrafting]
    as "a load at level 15 lists Runecrafting"
  assert rows_of(store:, character_id: high) == 2 as "and stores it"
  assert loaded(store:, account:, character_id: high) == [cooking, runecrafting]
  assert rows_of(store:, character_id: high) == 2 as "once"
  assert loaded(store:, account:, character_id: low) == [cooking]
    as "a load at level 14 does not give it"
  assert rows_of(store:, character_id: low) == 1
  // A character who holds it keeps what it holds.
  assert plant(
      store:,
      character_id: low,
      tradeskill_id: 22,
      experience: 5,
      active: True,
    )
    == Ok(Nil)
  set_level(store:, character_id: low, level: 15)
  assert loaded(store:, account:, character_id: low)
    == [cooking, HeldTradeskill(tradeskill_id: 22, experience: 5, active: True)]
    as "a holder is unchanged"
  assert rows_of(store:, character_id: low) == 2
  account_store_support.stop(store)
}
