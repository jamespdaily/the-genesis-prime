//// The points of durability an item has lost, in the database (`durability_lost` of
//// `character_item`, `account.realm_bank_item` and `mail_item`): the wear a place save writes, the
//// repair that takes the money, and the wear that stays on an item through every move. The
//// expected values are the ones the test itself saves.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldItem, DurabilityChange, ForItems, ForMove, HeldItem, ItemWords,
  ItemsNotSaved, ItemsSaved, NothingSaved, PlaceSaved,
}
import gleam/dynamic/decode
import gleam/list
import gleam/option.{None}
import platform/store/account_store_support
import platform/store/stack_store_support
import pog
import support/character_support
import support/mail_store_support.{type Cast} as db
import tools/owned_test

/// An armor: the store reads no item table.
const item2 = 13_154

const bags = 1

const bank = 2

const realm = 10

const equipped = 0

fn character(cast cast: Cast) -> store.CharacterId {
  store.character_id(cast.mine)
}

fn run(cast cast: Cast, sql sql: String, values values: List(Int)) -> Nil {
  let assert Ok(_) =
    list.fold(values, pog.query(sql), fn(query, value) {
      pog.parameter(query, pog.int(value))
    })
    |> pog.execute(cast.store.pool)
    as { "the statement runs: " <> sql }
  Nil
}

/// The points lost the row `guid` of the table holds.
fn lost_in(cast cast: Cast, table table: String, guid guid: Int) -> Int {
  let assert Ok(returned) =
    pog.query(
      "select durability_lost::int from " <> table <> " where item_guid = $1",
    )
    |> pog.parameter(pog.int(guid))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(cast.store.pool)
    as "the row is read"
  let assert [lost] = returned.rows as { "one row in " <> table }
  lost
}

fn lost(cast cast: Cast, item item: HeldItem) -> Int {
  lost_in(cast:, table: "character_item", guid: item.item_guid)
}

/// The store's two characters, the first holding nothing: its starting gear would take the
/// slots the tests put their items in.
fn emptied() -> Cast {
  let cast = db.cast()
  run(cast:, sql: "delete from character_item where character_id = $1", values: [
    cast.mine,
  ])
  cast
}

/// An armor of the character at a place that has lost `lost` points.
fn holding(
  cast cast: Cast,
  location location: Int,
  bag_index bag_index: Int,
  lost lost: Int,
) -> HeldItem {
  let item =
    db.give_item(
      store: cast.store,
      character_id: cast.mine,
      item2_id: item2,
      bag_index: 20 + bag_index,
      stack_count: 1,
    )
  run(
    cast:,
    sql: "update character_item set location = $2, bag_index = $3, durability_lost = $4 where item_guid = $1",
    values: [item.item_guid, location, bag_index, lost],
  )
  HeldItem(
    ..item,
    location:,
    bag_index:,
    words: ItemWords(..item.words, durability_lost: lost),
  )
}

fn asked(cast cast: Cast, request request: store.ItemsRequest) {
  let assert ForItems(answer) =
    account_store_support.ask(store: cast.store, request: store.Items(request:))
  answer
}

/// The item at `lost` points lost.
fn change(item item: HeldItem, lost lost: Int) -> store.DurabilityChange {
  DurabilityChange(item_guid: item.item_guid, lost:)
}

/// The database's version of the item's row, which a write of the row changes even when it
/// writes the values held.
fn version(cast cast: Cast, item item: HeldItem) -> Int {
  let assert Ok(returned) =
    pog.query(
      "select xmin::text::bigint from character_item where item_guid = $1",
    )
    |> pog.parameter(pog.int(item.item_guid))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(cast.store.pool)
    as "the row is read"
  let assert [version] = returned.rows as "one row"
  version
}

/// A place save of the character with this wear, and the store's answer.
fn place_saved(
  cast cast: Cast,
  session_epoch session_epoch: store.SessionEpoch,
  sequence sequence: Int,
  wear wear: List(store.DurabilityChange),
) -> store.MoveAnswer {
  let assert store.Move(store.SavePlace(..) as asked) =
    account_store_support.save_at_a_spot(
      account: cast.account,
      character_id: cast.mine,
      epoch: session_epoch,
      sequence:,
      saved_at_unix_ms: 0,
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
    )
    as "a save is a move"
  let assert ForMove(answer) =
    account_store_support.ask(
      store: cast.store,
      request: store.Move(store.SavePlace(..asked, wear:)),
    )
    as "a move is answered as a move"
  answer
}

pub fn a_place_save_writes_the_wear_of_worn_and_carried_items_of_the_current_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = emptied()
  let worn = holding(cast:, location: equipped, bag_index: 0, lost: 1)
  let whole = holding(cast:, location: equipped, bag_index: 16, lost: 2)
  let bagged = holding(cast:, location: bags, bag_index: 0, lost: 0)
  let banked = holding(cast:, location: bank, bag_index: 0, lost: 0)
  let save = fn(session_epoch, sequence, wear) {
    place_saved(cast:, session_epoch:, sequence:, wear:)
  }
  let stale = stack_store_support.epoch(cast:, character_id: cast.mine)
  let current = stack_store_support.epoch(cast:, character_id: cast.mine)
  assert save(stale, 1, [change(item: worn, lost: 3)]) == NothingSaved
    as "an older login saves nothing"
  assert lost(cast:, item: worn) == 1
  let unwritten = [version(cast:, item: whole), version(cast:, item: banked)]
  let before = version(cast:, item: worn)
  assert save(current, 5, [
      change(item: worn, lost: 3),
      change(item: whole, lost: 2),
      change(item: bagged, lost: 4),
      change(item: banked, lost: 7),
    ])
    == PlaceSaved
  assert lost(cast:, item: worn) == 3 as "an item worn"
  assert lost(cast:, item: bagged) == 4 as "an item in the bags"
  assert lost(cast:, item: whole) == 2 && lost(cast:, item: banked) == 0
  assert [version(cast:, item: whole), version(cast:, item: banked)]
    == unwritten
    as "a row that does not differ is not written, nor an item in the bank"
  assert version(cast:, item: worn) != before as "a written row is told apart"
  assert save(current, 4, [change(item: worn, lost: 9)]) == NothingSaved
    as "an older save writes nothing"
  assert lost(cast:, item: worn) == 3
}

pub fn a_turn_ins_place_save_writes_the_wear_or_does_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = emptied()
  let worn = holding(cast:, location: equipped, bag_index: 0, lost: 1)
  db.set_credits(store: cast.store, character_id: cast.mine, amount: 500)
  let session_epoch = stack_store_support.epoch(cast:, character_id: cast.mine)
  let turned_in = fn(credits_held) {
    let assert store.Items(store.TurnInQuest(..) as turn_in) =
      account_store_support.turn_in_request(
        account: cast.account,
        character_id: character(cast:),
        epoch: store.session_epoch_number(session_epoch),
        sequence: 5,
        quests: [],
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
        credits_held:,
        credits_after: 500,
        currencies: [],
        placed: [],
        reputations: [],
        account_currencies: [],
        tradeskills: [],
        achievements: [],
        path_experience: character_support.no_path_experience,
      )
      as "a turn-in is an ask about items"
    asked(
      cast:,
      request: store.TurnInQuest(..turn_in, wear: [change(item: worn, lost: 3)]),
    )
  }
  assert turned_in(400) == ItemsNotSaved as "the purse holds another amount"
  assert lost(cast:, item: worn) == 1 as "a turn-in not saved writes no wear"
  let assert store.TurnedIn(..) = turned_in(500)
    as "the purse holds this amount"
  assert lost(cast:, item: worn) == 3
  assert place_saved(cast:, session_epoch:, sequence: 4, wear: [
      change(item: worn, lost: 2),
    ])
    == NothingSaved
    as "the save the turn-in overtook writes nothing"
  assert lost(cast:, item: worn) == 3
}

pub fn a_repair_save_takes_the_money_and_restores_the_items_or_does_neither_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = emptied()
  let worn = holding(cast:, location: equipped, bag_index: 0, lost: 4)
  let bagged = holding(cast:, location: bags, bag_index: 0, lost: 2)
  let banked = holding(cast:, location: bank, bag_index: 0, lost: 2)
  db.set_credits(store: cast.store, character_id: cast.mine, amount: 500)
  let session_epoch = stack_store_support.epoch(cast:, character_id: cast.mine)
  let repair = fn(held, cost, repaired) {
    asked(
      cast:,
      request: store.RepairItems(
        account_id: cast.account,
        character_id: character(cast:),
        session_epoch:,
        currency_type_id: 1,
        held:,
        cost:,
        repaired:,
      ),
    )
  }
  let both = [change(item: worn, lost: 0), change(item: bagged, lost: 0)]
  [
    #("the purse holds another amount", 400, 100, both),
    #("the cost is above the purse", 500, 501, both),
    #("an item of the bank", 500, 100, [change(item: banked, lost: 0), ..both]),
  ]
  |> list.each(fn(row) {
    let #(why, held, cost, repaired) = row
    assert repair(held, cost, repaired) == ItemsNotSaved as why
    assert db.credits_of(store: cast.store, character_id: cast.mine) == 500
      as { why <> ": no money taken" }
    assert lost(cast:, item: worn) == 4 && lost(cast:, item: bagged) == 2
      as { why <> ": no item restored" }
  })
  // The row is behind the character: a death's wear no place save has written yet.
  run(
    cast:,
    sql: "update character_item set durability_lost = 1 where item_guid = $1",
    values: [worn.item_guid],
  )
  assert repair(500, 100, both) == ItemsSaved
  assert db.credits_of(store: cast.store, character_id: cast.mine) == 400
  assert lost(cast:, item: worn) == 0
    && lost(cast:, item: bagged) == 0
    && lost(cast:, item: banked) == 2
}

/// The side of a trade of `character_id`, who gives `gives` and no credits.
fn side(
  cast cast: Cast,
  character_id character_id: Int,
  gives gives: List(store.GivenStack),
) -> store.TradeSide {
  store.TradeSide(
    account_id: cast.account,
    character_id: store.character_id(character_id),
    session_epoch: stack_store_support.epoch(cast:, character_id:),
    credits_held: db.credits_of(store: cast.store, character_id:),
    credits_given: 0,
    most_credits: 500_000,
    gives:,
  )
}

/// The swap of `item`, given by the character for nothing.
fn traded_away(cast cast: Cast, item item: HeldItem) -> Nil {
  assert asked(
      cast:,
      request: store.SwapTrade(store.TradeSwap(
        inviter: side(cast:, character_id: cast.mine, gives: [
          store.GivenStack(item:, to_index: 5),
        ]),
        invited: side(cast:, character_id: cast.theirs, gives: []),
      )),
    )
    == ItemsSaved
}

/// A worn item whose row holds 1 point lost while the character holds 4, a death's wear no place
/// save has written: however it leaves the worn slots its row holds the 4, and a place save that
/// comes after and names it writes nothing to it once it is not the character's to wear or carry.
pub fn an_item_worn_since_the_last_save_keeps_its_wear_however_it_leaves_test() -> Nil {
  use <- owned_test.run(60_000)
  let bagged = fn(cast, item) {
    stack_store_support.moved(cast:, item:, location: bags, bag_index: 0)
    HeldItem(..item, location: bags, bag_index: 0)
  }
  [
    #("the character's own bank", "character_item", fn(cast, item) {
      stack_store_support.moved(cast:, item:, location: bank, bag_index: 0)
    }),
    #("the realm bank", "account.realm_bank_item", fn(cast, item) {
      stack_store_support.moved(
        cast:,
        item: bagged(cast, item),
        location: realm,
        bag_index: 0,
      )
    }),
    #("a mail", "\"character\".mail_item", fn(cast, item) {
      let item = bagged(cast, item)
      assert db.posted(
          cast: db.Cast(
            ..cast,
            epoch: stack_store_support.epoch(cast:, character_id: cast.mine),
          ),
          gift: 0,
          cod: 0,
          items: [item],
          after: 0,
        )
        > 0
        as "the mail is sent"
    }),
    #("a trade", "character_item", fn(cast, item) {
      traded_away(cast:, item: bagged(cast, item))
    }),
  ]
  |> list.each(fn(row) {
    let #(why, table, leave) = row
    let cast = emptied()
    let item = holding(cast:, location: equipped, bag_index: 0, lost: 1)
    let item =
      HeldItem(..item, words: ItemWords(..item.words, durability_lost: 4))
    leave(cast, item)
    assert lost_in(cast:, table:, guid: item.item_guid) == 4 as why
    assert place_saved(
        cast:,
        session_epoch: stack_store_support.epoch(cast:, character_id: cast.mine),
        sequence: 1,
        wear: [
          change(item:, lost: 9),
        ],
      )
      == PlaceSaved
    assert lost_in(cast:, table:, guid: item.item_guid) == 4
      as { why <> ": a later place save" }
  })
}

pub fn wear_stays_on_an_item_through_the_bank_the_mail_and_a_trade_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = emptied()
  let item = holding(cast:, location: bags, bag_index: 0, lost: 3)
  let mine_at = fn(location, bag_index) {
    stack_store_support.loaded_at(
      cast:,
      character_id: cast.mine,
      location:,
      bag_index:,
    )
  }
  let lost_of = fn(item: HeldItem) { item.words.durability_lost }
  assert lost_of(mine_at(bags, 0)) == 3 as "a login loads it"
  stack_store_support.moved(cast:, item:, location: bank, bag_index: 0)
  let item = mine_at(bank, 0)
  assert lost_of(item) == 3 as "the bank"
  stack_store_support.moved(cast:, item:, location: realm, bag_index: 0)
  assert lost_in(cast:, table: "account.realm_bank_item", guid: item.item_guid)
    == 3
    as "into the realm bank"
  let item = mine_at(realm, 0)
  assert lost_of(item) == 3 as "loaded from the realm bank"
  stack_store_support.moved(cast:, item:, location: bags, bag_index: 1)
  let item = mine_at(bags, 1)
  assert lost_of(item) == 3 as "out of the realm bank"

  // Mailed to the other character: the take compares the held item with the row.
  let mail_id =
    db.posted(
      cast: db.Cast(
        ..cast,
        epoch: stack_store_support.epoch(cast:, character_id: cast.mine),
      ),
      gift: 0,
      cod: 0,
      items: [item],
      after: 0,
    )
  assert lost_in(cast:, table: "\"character\".mail_item", guid: item.item_guid)
    == 3
  let assert [mail] =
    db.settle(
      store: cast.store,
      account: cast.account,
      character_id: cast.theirs,
      epoch: cast.their_epoch,
    )
  let assert [carried] = mail.items
  assert carried.words.durability_lost == 3 as "listed"
  let assert store.MailItemTaken =
    db.ask(
      store: cast.store,
      request: db.their_take_request(cast:, mail_id:, item:),
    )
  let theirs =
    stack_store_support.loaded_at(
      cast:,
      character_id: cast.theirs,
      location: bags,
      bag_index: 3,
    )
  assert lost_of(theirs) == 3 as "taken"

  // Traded back.
  assert asked(
      cast:,
      request: store.SwapTrade(store.TradeSwap(
        inviter: side(cast:, character_id: cast.theirs, gives: [
          store.GivenStack(item: theirs, to_index: 2),
        ]),
        invited: side(cast:, character_id: cast.mine, gives: []),
      )),
    )
    == ItemsSaved
  let item = mine_at(bags, 2)
  assert lost_of(item) == 3 as "traded"

  // Sold, bought back, and loaded again.
  let credits = db.credits_of(store: cast.store, character_id: cast.mine)
  let assert store.Sold(words: [sold], ..) =
    asked(
      cast:,
      request: store.SellToVendor(
        account_id: cast.account,
        character_id: character(cast:),
        session_epoch: stack_store_support.epoch(cast:, character_id: cast.mine),
        currency_type_id: 1,
        held: credits,
        after: credits,
        sold: [
          store.SoldStack(
            item_guid: item.item_guid,
            location: bags,
            held_count: 1,
            sold_count: 1,
          ),
        ],
      ),
    )
  assert sold.words.durability_lost == 3 as "the sale returns the wear"
  let assert store.Bought(made: [bought], ..) =
    asked(
      cast:,
      request: store.BuyFromVendor(
        account_id: cast.account,
        character_id: character(cast:),
        session_epoch: stack_store_support.epoch(cast:, character_id: cast.mine),
        currency_type_id: 1,
        held: credits,
        cost: 0,
        grow: [],
        make: [
          store.NewStack(
            location: bags,
            bag_index: 4,
            stack_count: 1,
            words: sold.words,
          ),
        ],
        satchel: [],
        item2_id: Item2Id(item2),
        reuse_item_guid: None,
      ),
    )
  assert lost_of(bought) == 3 as "bought back"
  assert lost_of(mine_at(bags, 4)) == 3 as "and after a reload"
}
