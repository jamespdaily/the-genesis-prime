//// The character's decor, crate and placed, on the real store, against a migrated database of the test's own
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
  type AccountId, type HeldDecor, type Placement, CharacterDeleted,
  CharacterLoaded, CurrencyChange, Decor, DecorNotSaved, DecorPosition,
  DecorRotation, DecorSaved, DeleteCharacter, Deleted, ForDecor, ForResidence,
  ForSelect, FreeDecor, HeldDecor, LandscapeDecor, MannequinDecor, NewDecor,
  Placement, ResidenceSettled, SaveDecor, Select, SettleCharacter,
}
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support.{type Store}
import platform/store/craft_store_support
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
    /// The account's other character, which holds no residence.
    other: Int,
  )
}

fn owner_in(store store: Store) -> Owner {
  let #(account, mine, other) =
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
    Owner(
      store:,
      account:,
      character_id:,
      residence_id: residence.residence_id,
      other:,
    )
  craft_store_support.seed(
    pool: store.pool,
    sql: "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, 100000) on conflict (character_id, currency_type_id) do update set amount = 100000",
    params: [mine],
  )
  let store.AccountId(account_number) = account
  craft_store_support.seed(
    pool: store.pool,
    sql: "insert into account_currency (account_id, account_currency_type_id, amount) values ($1, 9, 2)",
    params: [account_number],
  )
  owner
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
    placed: None,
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
    changed: [],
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
      placed: None,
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
  craft_store_support.seed(
    pool: owner.store.pool,
    sql: "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, $3, $4, 0)",
    params: [
      store.character_id_number(owner.character_id),
      item2,
      bag_index,
      stack,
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
      changed: [],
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
      changed: [],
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

/// Where a decor stands: at this x, on the ground, with no turn and scale 1.
fn standing(x x: Float) -> Placement {
  Placement(
    placed_type: FreeDecor,
    mannequin_word: 0,
    plot_index: 0,
    scale: 1.0,
    position: DecorPosition(x:, y: 0.0, z: 0.0),
    rotation: DecorRotation(x: 0.0, y: 0.0, z: 0.0, w: 1.0),
    parent_decor_id: None,
  )
}

fn placed_new(
  info info: Int,
  placement placement: Placement,
) -> store.NewDecor {
  NewDecor(..new_decor(info, 0), placed: Some(placement))
}

/// A save of the owner's decor under `epoch` that moves no money.
fn save(
  owner owner: Owner,
  epoch epoch: store.SessionEpoch,
  added added: List(store.NewDecor),
  changed changed: List(HeldDecor),
  removed removed: List(Int),
) -> store.DecorRequest {
  paying(owner:, epoch:, added:, changed:, removed:, currencies: [], tokens: [])
}

/// A save of the owner's decor under `epoch` that sets these currencies.
fn paying(
  owner owner: Owner,
  epoch epoch: store.SessionEpoch,
  added added: List(store.NewDecor),
  changed changed: List(HeldDecor),
  removed removed: List(Int),
  currencies currencies: List(store.CurrencyChange),
  tokens tokens: List(store.CurrencyChange),
) -> store.DecorRequest {
  SaveDecor(
    account_id: owner.account,
    character_id: owner.character_id,
    session_epoch: epoch,
    residence_id: owner.residence_id,
    added:,
    changed:,
    removed:,
    currencies:,
    account_currencies: tokens,
  )
}

/// The decor the next login loads. A load is a login, which takes the epoch.
fn loaded(owner owner: Owner) -> List(HeldDecor) {
  let assert CharacterLoaded(decor:, ..) =
    account_store_support.load_character(
      store: owner.store,
      account: owner.account,
      character_id: owner.character_id,
    )
    as "the character loads"
  decor
}

/// `decor` standing at this x.
fn moved(decor decor: HeldDecor, x x: Float) -> HeldDecor {
  HeldDecor(..decor, placed: Some(standing(x:)))
}

/// Adds a decor 27 for each x and answers the rows as they were made.
fn standing_at(owner owner: Owner, xs xs: List(Float)) -> List(HeldDecor) {
  let new = list.map(xs, fn(x) { placed_new(27, standing(x:)) })
  let assert DecorSaved(added:) =
    ask(owner, save(owner, epoch_now(owner), new, [], []))
    as "the decor is placed"
  added
}

pub fn a_change_of_many_decor_is_whole_or_not_at_all_test() {
  use <- owned_test.run(60_000)
  let owner = owner_in(account_store_support.start_store(pool_size: 2))
  let held = standing_at(owner, [1.0, 2.0, 3.0])
  let moves = fn(by) {
    list.index_map(held, fn(decor, index) {
      moved(decor, by +. int.to_float(index))
    })
  }
  assert ask(owner, save(owner, epoch_now(owner), [], moves(10.0), []))
    == DecorSaved(added: [])
  assert loaded(owner) == moves(10.0) as "all three stand where they were sent"

  let assert [first, ..] = held as "a decor to take away"
  assert ask(owner, save(owner, epoch_now(owner), [], [], [first.decor_id]))
    == DecorSaved(added: [])
    as "a placed decor is destroyed"
  let left = list.drop(moves(10.0), 1)
  assert ask(owner, save(owner, epoch_now(owner), [], moves(20.0), []))
    == DecorNotSaved
    as "one of the three is no longer held"
  assert loaded(owner) == left as "so none of the three moved"
  account_store_support.stop(owner.store)
}

pub fn a_colour_on_an_owned_decor_is_paid_with_its_change_test() {
  use <- owned_test.run(60_000)
  let owner = owner_in(account_store_support.start_store(pool_size: 2))
  let assert [decor] = standing_at(owner, [1.0]) as "one decor"
  let red = HeldDecor(..moved(decor, 2.0), color_shift_id: 2)
  let colouring = fn(credits_held, tokens) {
    let epoch = epoch_now(owner)
    paying(
      owner:,
      epoch:,
      added: [],
      changed: [red],
      removed: [],
      currencies: spent(credits_held),
      tokens:,
    )
  }
  let token = fn(held) {
    [
      CurrencyChange(currency_type_id: service_token, held:, after: held - 1),
    ]
  }
  assert ask(owner, colouring(99_999, [])) == DecorNotSaved
    as "the credits are not as held"
  assert ask(owner, colouring(100_000, token(3))) == DecorNotSaved
    as "the tokens are not as held"
  assert loaded(owner) == [decor] as "no colour and no move"
  assert credits_held(owner) == [100_000]
  assert ask(owner, colouring(100_000, token(2))) == DecorSaved(added: [])
  assert loaded(owner) == [red] as "coloured and moved"
  assert credits_held(owner) == [0] as "and paid"
  assert tokens_held(owner) == [1]
  account_store_support.stop(owner.store)
}

/// The change that takes the character's credits from `held` to 0.
fn spent(held held: Int) -> List(store.CurrencyChange) {
  [CurrencyChange(currency_type_id: credits, held:, after: 0)]
}

/// A save that changes `changed` and takes the character's 100,000 credits.
fn save_paid(
  owner owner: Owner,
  epoch epoch: store.SessionEpoch,
  changed changed: List(HeldDecor),
) -> store.DecorRequest {
  paying(
    owner:,
    epoch:,
    added: [],
    changed:,
    removed: [],
    currencies: spent(100_000),
    tokens: [],
  )
}

pub fn a_placed_plot_loads_after_the_store_restarts_test() {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let owner =
    owner_in(account_store_support.start_store_in(database:, pool_size: 2))
  // The bounds, a turn of length 1 as 32-bit floats hold it, and signed zeros.
  let low =
    Placement(
      placed_type: LandscapeDecor,
      mannequin_word: 0,
      plot_index: 6,
      scale: 8.0,
      position: DecorPosition(x: -1024.0, y: -300.0, z: 1024.0),
      rotation: DecorRotation(
        x: 0.6000000238418579,
        y: -0.0,
        z: 0.800000011920929,
        w: 0.0,
      ),
      parent_decor_id: None,
    )
  let high =
    Placement(
      placed_type: MannequinDecor,
      mannequin_word: 0xFFFFFFFF,
      plot_index: 0x7fffffff,
      scale: 0.20000000298023224,
      position: DecorPosition(x: -0.0, y: 100.0, z: -0.0),
      rotation: DecorRotation(x: 0.0, y: 0.0, z: 0.0, w: -1.0),
      parent_decor_id: None,
    )
  let assert DecorSaved(added: [table, figure]) =
    ask(
      owner,
      save(
        owner,
        epoch_now(owner),
        [placed_new(109, low), placed_new(726, high)],
        [],
        [],
      ),
    )
  let linked =
    HeldDecor(
      ..figure,
      placed: Some(Placement(..high, parent_decor_id: Some(table.decor_id))),
    )
  assert ask(owner, save(owner, epoch_now(owner), [], [linked], []))
    == DecorSaved(added: [])
  // Bought straight onto the plot: its payment and its place in one save.
  let chair =
    placed_new(
      27,
      Placement(..standing(x: 5.0), parent_decor_id: Some(table.decor_id)),
    )
  let assert DecorSaved(added: [bought]) =
    ask(
      owner,
      paying(
        owner:,
        epoch: epoch_now(owner),
        added: [chair],
        changed: [],
        removed: [],
        currencies: spent(100_000),
        tokens: [],
      ),
    )
  account_store_support.stop(owner.store)
  let again =
    Owner(
      ..owner,
      store: account_store_support.start_store_in(database:, pool_size: 2),
    )
  assert table.placed == Some(low)
  assert loaded(again) == [table, linked, bought]
    as "every float to the bit, and the links"
  assert credits_held(again) == [0]
  assert ask(again, save(again, epoch_now(again), [], [], [bought.decor_id]))
    == DecorSaved(added: [])
  assert loaded(again) == [table, linked]
  account_store_support.stop(again.store)
}

pub fn the_database_refuses_a_place_no_decor_can_have_test() {
  use <- owned_test.run(60_000)
  let owner = owner_in(account_store_support.start_store(pool_size: 2))
  let assert [decor] = standing_at(owner, [1.0]) as "one decor"
  assert loaded(owner) == [decor]
  assert decor.placed == Some(standing(x: 1.0)) as "stored placed"
  craft_store_support.seed(
    pool: owner.store.pool,
    sql: "insert into residence (character_id, housing_property_info_id) values ($1, 35)",
    params: [owner.other],
  )
  let assert Ok(returned) =
    pog.query(
      "insert into residence_decor (residence_id, housing_decor_info_id) select residence_id, 27 from residence where character_id = $1 returning decor_id",
    )
    |> pog.parameter(pog.int(owner.other))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(owner.store.pool)
  let assert [theirs] = returned.rows as "another residence's decor"
  let numbers = "residence_decor_numbers_are_finite"
  let crate = "residence_decor_in_the_crate_has_no_place"
  [
    #("scale = 'NaN'", numbers),
    #("position_x = 'NaN'", numbers),
    #("position_y = 'Infinity'", numbers),
    #("rotation_w = '-Infinity'", numbers),
    #("decor_type = 0", crate),
    #(
      "parent_decor_id = " <> int.to_string(theirs),
      "residence_decor_parent_in_same_residence",
    ),
    #("parent_decor_id = decor_id", "residence_decor_is_not_its_own_parent"),
  ]
  |> list.each(fn(row) {
    let #(assignment, constraint) = row
    let answer =
      pog.query(
        "update residence_decor set "
        <> assignment
        <> " where decor_id = "
        <> int.to_string(decor.decor_id),
      )
      |> pog.execute(owner.store.pool)
    let assert Error(pog.ConstraintViolated(constraint: refused, ..)) = answer
      as assignment
    assert refused == constraint as assignment
  })
  account_store_support.stop(owner.store)
}

pub fn an_old_logins_decor_change_is_refused_after_a_relog_test() {
  use <- owned_test.run(60_000)
  let owner = owner_in(account_store_support.start_store(pool_size: 2))
  let assert [decor] = standing_at(owner, [1.0]) as "one decor"

  // The new login first: the old one's save changes neither the place nor the money.
  let old = epoch_now(owner)
  let _new = epoch_now(owner)
  assert ask(owner, save_paid(owner:, epoch: old, changed: [moved(decor, 2.0)]))
    == DecorNotSaved
  assert loaded(owner) == [decor]
  assert credits_held(owner) == [100_000]

  // The old save lands before the new login: the login finds both.
  let old = epoch_now(owner)
  assert ask(owner, save_paid(owner:, epoch: old, changed: [moved(decor, 2.0)]))
    == DecorSaved(added: [])
  assert loaded(owner) == [moved(decor, 2.0)]
  assert credits_held(owner) == [0]
  account_store_support.stop(owner.store)
}
