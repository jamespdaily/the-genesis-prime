//// The character's residence on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - `HousingLib.IsResidenceOwner` (`0x140731aa0`): the client takes a character as owning a
////   residence when its 64-bit residence id is not 0, so the table's ids are positive and a
////   character holds one row.
//// - HousingPropertyInfo 35 is the client's one Skyplot property (`skyplot_property_test`).
//// - `priv/migrations/0075_character_residence.sql`: one row for each character, deleted with
////   the character, with the check named below.
//// - `settle_character.sql` and the store's contract in the doc comments of `SettleCharacter`
////   and `ResidenceAnswer` (`genesis_prime/platform/store/store`): one fenced statement in the
////   transaction that holds the character's row lock, that writes only while the epoch is the
////   request's, and answers the row held when a second settle finds one.
//// - `load_character.sql` and the doc comment of `CharacterLoaded`: the residence loads with the
////   character, and a character that holds none loads `None`.

import genesis_prime/platform/store/store.{
  type AccountId, CharacterDeleted, CharacterLoaded, DeleteCharacter, Deleted,
  ForResidence, ForSelect, ForWorld, LoadCharacter, ResidenceAlreadySettled,
  ResidenceNotHeld, ResidenceRefused, ResidenceSettled, Select, SettleCharacter,
  World,
}
import genesis_prime/platform/store/worker
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import platform/store/account_store_support.{type Store, Store}
import pog
import root/ask_support
import support/database_support
import tools/owned_test

/// HousingPropertyInfo 35, the client's one Skyplot property.
const the_property = 35

const positive_check = "residence_property_id_is_positive"

/// What a load of the character gives: the epoch it raised and the residence the store holds.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(store.SessionEpoch, Option(store.HeldResidence)) {
  let assert ForWorld(CharacterLoaded(session_epoch:, residence:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  #(session_epoch, residence)
}

/// The request that settles the character on the property, in the login of this epoch.
fn settling(
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  property property: Int,
) -> store.Request {
  store.Residence(SettleCharacter(
    account_id: account,
    character_id: store.character_id(character_id),
    session_epoch: epoch,
    housing_property_info_id: property,
  ))
}

fn settle(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  property property: Int,
) -> store.ResidenceAnswer {
  let assert ForResidence(answer) =
    account_store_support.ask(
      store:,
      request: settling(account:, character_id:, epoch:, property:),
    )
    as "a settle is answered with the answer of the residence"
  answer
}

/// The rows of the character's residence, as the residence id and the property, read straight
/// from the database.
fn rows_of(
  store store: Store,
  character_id character_id: Int,
) -> List(#(Int, Int)) {
  let assert Ok(returned) =
    pog.query(
      "select residence_id, housing_property_info_id from residence where character_id = $1 order by residence_id",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use residence_id <- decode.field(0, decode.int)
      use property <- decode.field(1, decode.int)
      decode.success(#(residence_id, property))
    })
    |> pog.execute(store.pool)
    as "the residence rows were read"
  returned.rows
}

/// How many residence rows the table holds, of any character.
fn rows_in_all(store store: Store) -> Int {
  let assert Ok(returned) =
    pog.query("select count(*)::int from residence")
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the residence rows were counted"
  let assert [count] = returned.rows as "a count is one row"
  count
}

/// The residence a settle stored, which the test then holds to the table.
fn settled(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
) -> store.HeldResidence {
  let assert ResidenceSettled(residence:) =
    settle(store:, account:, character_id:, epoch:, property: the_property)
    as "a settle of a character that holds none, under the login's epoch, is stored"
  residence
}

pub fn settling_a_character_stores_one_row_with_property_35_and_a_positive_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  let residence = settled(store:, account:, character_id: mine, epoch:)
  assert residence.residence_id > 0
    as "HousingLib.IsResidenceOwner: the id is never 0, the client's no residence"
  assert residence.housing_property_info_id == the_property
    as "the residence stands on the property the request named"
  assert rows_of(store:, character_id: mine)
    == [#(residence.residence_id, the_property)]
    as "the table holds the one row the answer gave"
  assert rows_of(store:, character_id: theirs) == []
    as "another character of the account holds none"
  account_store_support.stop(store)
}

pub fn two_characters_settle_to_two_different_ids_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(mine_epoch, _) = loaded(store:, account:, character_id: mine)
  let #(their_epoch, _) = loaded(store:, account:, character_id: theirs)
  let first = settled(store:, account:, character_id: mine, epoch: mine_epoch)
  let second =
    settled(store:, account:, character_id: theirs, epoch: their_epoch)
  assert first.residence_id != second.residence_id
    as "each character's residence has its own id"
  assert first.residence_id > 0 && second.residence_id > 0 as "and neither is 0"
  assert rows_of(store:, character_id: mine)
    == [#(first.residence_id, the_property)]
    as "the first character's row is its own"
  assert rows_of(store:, character_id: theirs)
    == [#(second.residence_id, the_property)]
    as "the second character's row is its own"
  assert rows_in_all(store:) == 2 as "and the table holds those two"
  account_store_support.stop(store)
}

pub fn settling_twice_keeps_one_row_and_answers_the_same_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  let first = settled(store:, account:, character_id: mine, epoch:)
  list.each([1, 2], fn(_) {
    assert settle(
        store:,
        account:,
        character_id: mine,
        epoch:,
        property: the_property,
      )
      == ResidenceAlreadySettled(residence: first)
      as "a second settle answers the row the character holds, with the same id"
  })
  assert rows_of(store:, character_id: mine)
    == [#(first.residence_id, the_property)]
    as "the table still holds the one row"
  assert rows_in_all(store:) == 1 as "no second row was made"
  account_store_support.stop(store)
}

pub fn a_stale_session_epoch_stores_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(older, _) = loaded(store:, account:, character_id: mine)
  let #(newer, _) = loaded(store:, account:, character_id: mine)
  let #(their_epoch, _) = loaded(store:, account:, character_id: theirs)
  let other =
    settled(store:, account:, character_id: theirs, epoch: their_epoch)
  assert settle(
      store:,
      account:,
      character_id: mine,
      epoch: older,
      property: the_property,
    )
    == ResidenceNotHeld
    as "a login that came after holds the character: the older login's settle matches nothing"
  assert rows_of(store:, character_id: mine) == []
    as "the older login stored nothing"
  assert rows_of(store:, character_id: theirs)
    == [#(other.residence_id, the_property)]
    as "the other character's row is untouched"
  let newest = settled(store:, account:, character_id: mine, epoch: newer)
  assert rows_of(store:, character_id: mine)
    == [#(newest.residence_id, the_property)]
    as "the newer login settles: the fence is the epoch"
  account_store_support.stop(store)
}

pub fn an_account_that_does_not_own_the_character_stores_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let stranger =
    account_store_support.insert_account(store:, login_name: "login-2")
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  assert settle(
      store:,
      account: stranger,
      character_id: mine,
      epoch:,
      property: the_property,
    )
    == ResidenceNotHeld
    as "an account that does not own the character cannot settle it"
  assert rows_of(store:, character_id: mine) == [] as "nothing was stored"
  let owned = settled(store:, account:, character_id: mine, epoch:)
  assert rows_of(store:, character_id: mine)
    == [#(owned.residence_id, the_property)]
    as "the owner settles under the same epoch: the account was the fence"
  account_store_support.stop(store)
}

pub fn a_character_that_does_not_exist_gets_not_held_and_no_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  assert settle(
      store:,
      account:,
      character_id: 9_999_999,
      epoch:,
      property: the_property,
    )
    == ResidenceNotHeld
    as "no such character: nothing to hold the residence"
  assert rows_in_all(store:) == 0 as "no row was made"
  let existing = settled(store:, account:, character_id: mine, epoch:)
  assert rows_of(store:, character_id: mine)
    == [#(existing.residence_id, the_property)]
    as "a character that exists settles"
  account_store_support.stop(store)
}

pub fn a_property_id_below_one_is_refused_with_the_check_constraint_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  list.each([0, -1], fn(property) {
    assert settle(store:, account:, character_id: mine, epoch:, property:)
      == ResidenceRefused(constraint: positive_check)
      as "a property id below 1 is refused by the check, named"
  })
  assert rows_in_all(store:) == 0 as "a refused id stores nothing"
  assert list.contains(worker.mapped_constraints(), positive_check)
    as "the worker maps the check by its name, so a refused id is answered, not a crash"
  let after = settled(store:, account:, character_id: mine, epoch:)
  assert rows_of(store:, character_id: mine)
    == [#(after.residence_id, the_property)]
    as "the character can still settle after a refusal"
  account_store_support.stop(store)
}

pub fn deleting_the_character_deletes_its_residence_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(mine_epoch, _) = loaded(store:, account:, character_id: mine)
  let #(their_epoch, _) = loaded(store:, account:, character_id: theirs)
  let gone = settled(store:, account:, character_id: mine, epoch: mine_epoch)
  let kept = settled(store:, account:, character_id: theirs, epoch: their_epoch)
  assert rows_of(store:, character_id: mine)
    == [#(gone.residence_id, the_property)]
    as "the character's own row is stored"
  assert rows_in_all(store:) == 2 as "the two rows are stored"
  let assert ForSelect(Deleted(answer)) =
    account_store_support.ask(
      store:,
      request: Select(DeleteCharacter(account, store.character_id(mine))),
    )
    as "a delete is answered with a delete's answer"
  assert answer == CharacterDeleted as "the store deletes the character"
  assert rows_of(store:, character_id: mine) == []
    as "the residence went with the character"
  assert rows_of(store:, character_id: theirs)
    == [#(kept.residence_id, the_property)]
    as "the other character's residence stays"
  account_store_support.stop(store)
}

pub fn a_settle_with_the_pool_away_answers_unavailable_and_stores_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  // A second store, on a pool name no process holds.
  let absent = pog.named_connection(process.new_name("absent_pool"))
  let name = process.new_name("store")
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(worker.supervised(name:, pool: absent))
    |> supervisor.start
    as "the store started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  let away = Store(tree: started.pid, pool: absent, name:)
  assert account_store_support.ask(
      store: away,
      request: settling(
        account:,
        character_id: mine,
        epoch:,
        property: the_property,
      ),
    )
    == store.Unavailable
    as "the pool is not running, so the query cannot reach the database"
  assert rows_in_all(store:) == 0 as "nothing was stored"
  let running = settled(store:, account:, character_id: mine, epoch:)
  assert rows_of(store:, character_id: mine)
    == [#(running.residence_id, the_property)]
    as "the same settle through the running store is stored"
  account_store_support.stop(away)
  account_store_support.stop(store)
}

pub fn a_character_loaded_after_settling_carries_its_residence_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  let residence = settled(store:, account:, character_id: mine, epoch:)
  assert loaded(store:, account:, character_id: mine).1 == Some(residence)
    as "the login loads the residence the settle stored, with its id and property"
  assert loaded(store:, account:, character_id: theirs).1 == None
    as "and no one else's"
  account_store_support.stop(store)
}

pub fn a_character_with_no_residence_loads_with_none_and_the_load_makes_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(their_epoch, _) = loaded(store:, account:, character_id: theirs)
  let kept = settled(store:, account:, character_id: theirs, epoch: their_epoch)
  assert rows_in_all(store:) == 1 as "one character holds a residence"
  assert loaded(store:, account:, character_id: mine).1 == None
    as "a character that never settled loads none"
  assert loaded(store:, account:, character_id: mine).1 == None as "and again"
  assert rows_in_all(store:) == 1 as "a load makes no row"
  assert loaded(store:, account:, character_id: theirs).1 == Some(kept)
    as "while the one that settled loads its own"
  account_store_support.stop(store)
}

pub fn the_residence_is_still_there_after_the_store_is_stopped_and_started_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  let residence = settled(store:, account:, character_id: mine, epoch:)
  account_store_support.stop(store)
  let restarted = account_store_support.start_store_in(database:, pool_size: 2)
  let #(newer, found) = loaded(store: restarted, account:, character_id: mine)
  assert found == Some(residence)
    as "a new store on the same database loads the residence with the character"
  assert settle(
      store: restarted,
      account:,
      character_id: mine,
      epoch: newer,
      property: the_property,
    )
    == ResidenceAlreadySettled(residence:)
    as "a settle after the restart answers the same id"
  assert rows_in_all(store: restarted) == 1 as "and still holds the one row"
  account_store_support.stop(restarted)
}
