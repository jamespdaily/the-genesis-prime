//// The character's crate decor on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - `priv/migrations/0113_residence_decor.sql`: one row for each decor, its id from 2^40 up,
////   deleted with the residence.
//// - The store's contract in the doc comments of `DecorRequest` and `DecorAnswer`
////   (`genesis_prime/platform/store/store`): one transaction on the character's row lock, fenced
////   by the epoch, that changes everything it names or nothing.
//// - `lock_character_for_save.sql`: the login that last loaded the character holds its epoch.
//// - `opcode.0x4e6.door`: the house door names a decor id that is the residence id cut to 60
////   bits, or that with the top bit set.
//// - HousingPropertyInfo 35 is the client's one Skyplot property.

import genesis_prime/data/table/id.{HousingDecorInfoId}
import genesis_prime/platform/store/store.{
  type AccountId, CharacterDeleted, CharacterLoaded, CurrencyChange, Decor,
  DecorNotSaved, DecorSaved, DeleteCharacter, Deleted, ForDecor, ForResidence,
  ForSelect, HeldDecor, NewDecor, ResidenceSettled, SaveDecor, Select,
  SettleCharacter,
}
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support.{type Store}
import pog
import support/database_support
import tools/owned_test

const the_property = 35

const credits = 1

const service_token = 9

const first_decor_id = 1_099_511_627_776

/// A store holding one character that owns a residence, with 100,000 credits and 2 service
/// tokens.
type Owner {
  Owner(
    store: Store,
    account: AccountId,
    character_id: store.CharacterId,
    residence_id: Int,
  )
}

fn owner_in(store store: Store) -> Owner {
  let #(account, mine, _) =
    account_store_support.two_characters(store:, class_id: 4)
  let character_id = store.character_id(mine)
  let epoch = account_store_support.login_epoch(store:, account:, character_id:)
  let assert ForResidence(ResidenceSettled(residence:)) =
    account_store_support.ask(
      store:,
      request: store.Residence(SettleCharacter(
        account_id: account,
        character_id:,
        session_epoch: epoch,
        housing_property_info_id: the_property,
      )),
    )
  let owner =
    Owner(store:, account:, character_id:, residence_id: residence.residence_id)
  run(
    owner,
    "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, 100000) on conflict (character_id, currency_type_id) do update set amount = 100000",
    [pog.int(mine)],
  )
  let store.AccountId(account_number) = account
  run(
    owner,
    "insert into account_currency (account_id, account_currency_type_id, amount) values ($1, 9, 2)",
    [pog.int(account_number)],
  )
  owner
}

fn run(
  owner owner: Owner,
  sql sql: String,
  with values: List(pog.Value),
) -> Nil {
  let query =
    list.fold(values, pog.query(sql), fn(query, value) {
      pog.parameter(query, value)
    })
  let assert Ok(_) = pog.execute(query, owner.store.pool) as sql
  Nil
}

fn ints(owner owner: Owner, sql sql: String) -> List(Int) {
  let assert Ok(returned) =
    pog.query(sql)
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(owner.store.pool)
    as sql
  returned.rows
}

fn credits_held(owner owner: Owner) -> List(Int) {
  ints(
    owner,
    "select amount::int from character_currency where currency_type_id = 1 and character_id = "
      <> int.to_string(store.character_id_number(owner.character_id)),
  )
}

fn tokens_held(owner owner: Owner) -> List(Int) {
  ints(
    owner,
    "select amount::int from account_currency where account_currency_type_id = 9",
  )
}

/// The rows of the residence's decor, as the id, the info id and the colour, by id.
fn decor_rows(owner owner: Owner) -> List(#(Int, Int, Int)) {
  let assert Ok(returned) =
    pog.query(
      "select decor_id, housing_decor_info_id, color_shift_id from residence_decor order by decor_id",
    )
    |> pog.returning({
      use decor_id <- decode.field(0, decode.int)
      use info <- decode.field(1, decode.int)
      use colour <- decode.field(2, decode.int)
      decode.success(#(decor_id, info, colour))
    })
    |> pog.execute(owner.store.pool)
    as "the decor rows were read"
  returned.rows
}

fn epoch_now(owner owner: Owner) -> store.SessionEpoch {
  account_store_support.login_epoch(
    store: owner.store,
    account: owner.account,
    character_id: owner.character_id,
  )
}

fn ask(
  owner owner: Owner,
  request request: store.DecorRequest,
) -> store.DecorAnswer {
  let assert ForDecor(answer) =
    account_store_support.ask(store: owner.store, request: Decor(request))
    as "a decor request is answered with a decor's answer"
  answer
}

fn new_decor(info info: Int, colour colour: Int) -> store.NewDecor {
  NewDecor(
    housing_decor_info_id: HousingDecorInfoId(info),
    color_shift_id: colour,
  )
}

/// A purchase of two decor, decor 27 in colour 2 and decor 50, holding `credits_held` credits
/// and `tokens_held` tokens before and one of the tokens fewer after.
fn purchase(
  owner owner: Owner,
  epoch epoch: store.SessionEpoch,
  credits_held credits_held: Int,
  tokens_held tokens_held: Int,
) -> store.DecorRequest {
  SaveDecor(
    account_id: owner.account,
    character_id: owner.character_id,
    session_epoch: epoch,
    residence_id: owner.residence_id,
    added: [new_decor(27, 2), new_decor(50, 0)],
    removed: [],
    currencies: [
      CurrencyChange(
        currency_type_id: credits,
        held: credits_held,
        after: 90_000,
      ),
    ],
    account_currencies: [
      CurrencyChange(
        currency_type_id: service_token,
        held: tokens_held,
        after: tokens_held - 1,
      ),
    ],
  )
}

pub fn a_purchase_is_whole_or_not_at_all_test() {
  use <- owned_test.run(60_000)
  let owner = owner_in(account_store_support.start_store(pool_size: 2))
  let epoch = epoch_now(owner)
  let nothing_changed = fn(why) {
    assert credits_held(owner) == [100_000] as why
    assert tokens_held(owner) == [2] as why
    assert decor_rows(owner) == [] as why
  }
  assert ask(owner, purchase(owner, epoch, 99_999, 2)) == DecorNotSaved
    as "the credits are not as held"
  nothing_changed("credits not as held")
  assert ask(owner, purchase(owner, epoch, 100_000, 3)) == DecorNotSaved
    as "the tokens are not as held, after the credits were"
  nothing_changed("tokens not as held")
  let assert DecorSaved(added:) = ask(owner, purchase(owner, epoch, 100_000, 2))
    as "both are as held"
  let assert [first, second] = added
  assert first
    == HeldDecor(
      decor_id: first.decor_id,
      housing_decor_info_id: HousingDecorInfoId(27),
      color_shift_id: 2,
    )
  assert second.housing_decor_info_id == HousingDecorInfoId(50)
    && second.color_shift_id == 0
    as "the answer is in the request's order"
  assert credits_held(owner) == [90_000]
  assert tokens_held(owner) == [1]
  assert decor_rows(owner)
    == [#(first.decor_id, 27, 2), #(second.decor_id, 50, 0)]
  account_store_support.stop(owner.store)
}

/// Gives the character one stack of the item in the bags, and answers it as the store loads it.
fn give_item(
  owner owner: Owner,
  item2 item2: Int,
  bag_index bag_index: Int,
  stack stack: Int,
) -> store.HeldItem {
  run(
    owner,
    "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, $3, $4, 0)",
    [
      pog.int(store.character_id_number(owner.character_id)),
      pog.int(item2),
      pog.int(bag_index),
      pog.int(stack),
    ],
  )
  let assert Ok(item) =
    account_store_support.held_by(
      store: owner.store,
      account: owner.account,
      character_id: owner.character_id,
    )
    |> list.find(fn(item) { item.bag_index == bag_index })
    as "the item loads"
  item
}

fn stacks(owner owner: Owner) -> List(Int) {
  ints(
    owner,
    "select stack_count::int from character_item where location = 1 order by bag_index",
  )
}

fn crating(
  owner owner: Owner,
  epoch epoch: store.SessionEpoch,
  item item: store.HeldItem,
  stack_count stack_count: Option(Int),
) -> store.DecorRequest {
  store.CrateDecorItem(
    account_id: owner.account,
    character_id: owner.character_id,
    session_epoch: epoch,
    residence_id: owner.residence_id,
    item:,
    stack_count:,
    decor: new_decor(27, 0),
  )
}

pub fn a_decor_item_moves_whole_or_not_at_all_test() {
  use <- owned_test.run(60_000)
  let owner = owner_in(account_store_support.start_store(pool_size: 2))
  let item = give_item(owner, 15_082, 40, 2)
  let epoch = epoch_now(owner)
  let wrong = store.HeldItem(..item, stack_count: 3)
  assert ask(owner, crating(owner, epoch, wrong, Some(2))) == DecorNotSaved
    as "the stack is not as held"
  assert stacks(owner) == [2] as "the item is as it was"
  assert decor_rows(owner) == [] as "and there is no decor"

  let assert DecorSaved(added: [first]) =
    ask(owner, crating(owner, epoch, item, Some(1)))
    as "one of the stack"
  assert stacks(owner) == [1]
  assert decor_rows(owner) == [#(first.decor_id, 27, 0)]

  let left = store.HeldItem(..item, stack_count: 1)
  let assert DecorSaved(added: [second]) =
    ask(owner, crating(owner, epoch, left, None))
    as "the last one"
  assert stacks(owner) == [] as "the item is gone"
  assert decor_rows(owner)
    == [#(first.decor_id, 27, 0), #(second.decor_id, 27, 0)]
  account_store_support.stop(owner.store)
}

pub fn a_stale_epoch_changes_no_decor_test() {
  use <- owned_test.run(60_000)
  let owner = owner_in(account_store_support.start_store(pool_size: 2))
  let item = give_item(owner, 15_082, 40, 1)
  let old = epoch_now(owner)
  let now = epoch_now(owner)
  // A free decor, so no currency statement carries the fence.
  let free = fn(epoch) {
    SaveDecor(
      account_id: owner.account,
      character_id: owner.character_id,
      session_epoch: epoch,
      residence_id: owner.residence_id,
      added: [new_decor(1897, 0)],
      removed: [],
      currencies: [],
      account_currencies: [],
    )
  }
  assert ask(owner, free(old)) == DecorNotSaved
  assert ask(owner, crating(owner, old, item, None)) == DecorNotSaved
  assert decor_rows(owner) == []
  assert stacks(owner) == [1]
  let assert DecorSaved(added: [made]) = ask(owner, free(now))
    as "the login of now is not stale"
  let destroy = fn(epoch) {
    SaveDecor(
      account_id: owner.account,
      character_id: owner.character_id,
      session_epoch: epoch,
      residence_id: owner.residence_id,
      added: [],
      removed: [made.decor_id],
      currencies: [],
      account_currencies: [],
    )
  }
  assert ask(owner, destroy(old)) == DecorNotSaved
  assert decor_rows(owner) == [#(made.decor_id, 1897, 0)]
    as "a change of the old login changes nothing"
  assert ask(owner, destroy(now)) == DecorSaved(added: [])
  assert decor_rows(owner) == []
  assert ask(owner, destroy(now)) == DecorNotSaved
    as "a decor that is gone is destroyed no second time"
  account_store_support.stop(owner.store)
}

pub fn the_crate_loads_after_the_store_restarts_test() {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let owner =
    owner_in(account_store_support.start_store_in(database:, pool_size: 2))
  let assert DecorSaved(added:) =
    ask(owner, purchase(owner, epoch_now(owner), 100_000, 2))
  account_store_support.stop(owner.store)
  let again = account_store_support.start_store_in(database:, pool_size: 2)
  let assert CharacterLoaded(decor:, ..) =
    account_store_support.load_character(
      store: again,
      account: owner.account,
      character_id: owner.character_id,
    )
  assert decor == added as "the crate, in decor id order"
  account_store_support.stop(again)
}

pub fn decor_goes_with_its_character_and_its_ids_miss_every_door_test() {
  use <- owned_test.run(60_000)
  let owner = owner_in(account_store_support.start_store(pool_size: 2))
  let assert DecorSaved(added:) =
    ask(owner, purchase(owner, epoch_now(owner), 100_000, 2))
  let door = owner.residence_id
  list.each(added, fn(decor) {
    assert decor.decor_id >= first_decor_id
      as "ids start at 2^40, above every residence id"
    assert decor.decor_id != door
      && decor.decor_id != int.bitwise_or(door, 0x8000000000000000)
      as "no decor has a door's id"
  })
  assert list.length(decor_rows(owner)) == 2
  let assert ForSelect(Deleted(answer)) =
    account_store_support.ask(
      store: owner.store,
      request: Select(DeleteCharacter(owner.account, owner.character_id)),
    )
  assert answer == CharacterDeleted
  assert decor_rows(owner) == [] as "the decor went with the residence"
  account_store_support.stop(owner.store)
}
