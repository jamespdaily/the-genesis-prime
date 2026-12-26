//// What the store keeps of a crafted item: its core, the property and charge of each of its
//// five entries, what one click of charge was worth, the split and the maker. Expected values
//// are the values the test itself saves: the store reads no item table.
////
//// The values are the item's for as long as it keeps its guid, so each move reads them back
//// from the database. They outlive the maker's character, as the item does.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldItem, type ItemWords, GivenStack, ItemWords, TradeSide, TradeSwap,
}
import gleam/list
import gleam/option.{Some}
import gleam/string
import platform/store/account_store_support
import platform/store/crafted_item_support
import pog
import support/mail_store_support.{type Cast} as db
import tools/owned_test

/// A stack of one: the store reads no item table.
const item2 = 81_404

/// Where a stack is: the bags, the bank and the realm bank (`CodeEnumInventoryLocation`).
const bags = 1

const bank = 2

const realm = 10

/// What the crafted item sells for, and buys back for.
const price = 1530

fn words(maker maker: Int) -> ItemWords {
  ItemWords(
    ..store.plain_words,
    crafted: Some(crafted_item_support.crafted(maker:)),
  )
}

fn epoch(
  cast cast: Cast,
  character_id character_id: Int,
) -> store.SessionEpoch {
  account_store_support.login_epoch(
    store: cast.store,
    account: cast.account,
    character_id: store.character_id(character_id),
  )
}

/// Practises a tradeskill and crafts the item into the bag slot 0 of `mine`, `maker` its maker,
/// and returns what the store answered.
fn craft(cast cast: Cast, maker maker: Int) -> List(HeldItem) {
  let assert Ok(_) =
    pog.query(
      "insert into character_tradeskill (character_id, tradeskill_id, experience, active) values ($1, 1, 0, true)",
    )
    |> pog.parameter(pog.int(cast.mine))
    |> pog.execute(cast.store.pool)
    as "the tradeskill is stored"
  let assert store.ForItems(store.StacksMade(made:)) =
    account_store_support.ask(
      store: cast.store,
      request: store.Items(
        store.CraftItem(
          account_id: cast.account,
          character_id: store.character_id(cast.mine),
          session_epoch: epoch(cast:, character_id: cast.mine),
          tradeskill_id: 1,
          experience: 0,
          experience_after: 10,
          taken: [],
          satchel: [],
          placed: [
            store.Placed(item2_id: Item2Id(item2), grow: [], make: [
              store.NewStack(
                location: bags,
                bag_index: 0,
                stack_count: 1,
                words: words(maker:),
              ),
            ]),
          ],
        ),
      ),
    )
    as "the craft is saved"
  made
}

/// The stack of `character_id` at the place, read by a login.
fn loaded_at(
  cast cast: Cast,
  character_id character_id: Int,
  location location: Int,
  bag_index bag_index: Int,
) -> HeldItem {
  let held =
    account_store_support.held_by(
      store: cast.store,
      account: cast.account,
      character_id: store.character_id(character_id),
    )
  let assert Ok(item) =
    list.find(held, fn(item) {
      item.location == location && item.bag_index == bag_index
    })
    as "the stack is loaded at its place"
  item
}

fn items(
  cast cast: Cast,
  request request: store.ItemsRequest,
) -> store.ItemsAnswer {
  let assert store.ForItems(answer) =
    account_store_support.ask(store: cast.store, request: store.Items(request:))
  assert answer != store.ItemsNotSaved as "the write is saved"
  answer
}

fn moved(
  cast cast: Cast,
  item item: HeldItem,
  location location: Int,
  bag_index bag_index: Int,
) -> HeldItem {
  items(
    cast:,
    request: store.MoveItems(
      account_id: cast.account,
      character_id: store.character_id(cast.mine),
      session_epoch: epoch(cast:, character_id: cast.mine),
      moves: [
        store.ItemMove(
          item_guid: item.item_guid,
          from: store.ItemPlace(
            location: item.location,
            bag_index: item.bag_index,
          ),
          to: store.ItemPlace(location:, bag_index:),
          flags_set: 0,
        ),
      ],
    ),
  )
  loaded_at(cast:, character_id: cast.mine, location:, bag_index:)
}

pub fn a_made_crafted_item_is_stored_with_its_values_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let assert [made] = craft(cast:, maker: cast.mine)
  assert made.words == words(maker: cast.mine) as "the craft's answer"
  let held =
    loaded_at(cast:, character_id: cast.mine, location: bags, bag_index: 0)
  assert held.words == words(maker: cast.mine) as "the next login"
  assert held.item_guid == made.item_guid
}

pub fn a_crafted_item_keeps_its_values_through_every_move_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let kept = words(maker: cast.mine)
  let assert [made] = craft(cast:, maker: cast.mine)
  // Each place the item comes to holds the same guid and the same values.
  let same = fn(item: HeldItem) {
    #(item.item_guid, item.words) == #(made.item_guid, kept)
  }

  let banked = moved(cast:, item: made, location: bank, bag_index: 0)
  assert same(banked) as "bank"
  let realm_banked = moved(cast:, item: banked, location: realm, bag_index: 0)
  assert same(realm_banked) as "realm bank deposit"
  let back = moved(cast:, item: realm_banked, location: bags, bag_index: 1)
  assert same(back) as "realm bank withdrawal"

  // Mailed to the other character and taken into its bag slot 3.
  let sender = db.Cast(..cast, epoch: epoch(cast:, character_id: cast.mine))
  let mail_id =
    db.posted(cast: sender, gift: 0, cod: 0, items: [back], after: 0)
  let receiver =
    db.Cast(..cast, their_epoch: epoch(cast:, character_id: cast.theirs))
  let assert [mail] =
    db.settle(
      store: cast.store,
      account: cast.account,
      character_id: cast.theirs,
      epoch: receiver.their_epoch,
    )
  let assert [carried] = mail.items
  assert #(carried.item_guid, carried.words) == #(made.item_guid, kept)
    as "mail listing"
  let assert store.MailItemTaken =
    db.ask(
      store: cast.store,
      request: db.their_take_request(cast: receiver, mail_id:, item: back),
    )
  let taken =
    loaded_at(cast:, character_id: cast.theirs, location: bags, bag_index: 3)
  assert same(taken) as "mail take"

  // Traded back.
  let side = fn(character_id, gives) {
    TradeSide(
      account_id: cast.account,
      character_id: store.character_id(character_id),
      session_epoch: epoch(cast:, character_id:),
      credits_held: db.credits_of(store: cast.store, character_id:),
      credits_given: 0,
      most_credits: 1_000_000_000,
      gives:,
    )
  }
  items(
    cast:,
    request: store.SwapTrade(swap: TradeSwap(
      inviter: side(cast.theirs, [GivenStack(item: taken, to_index: 2)]),
      invited: side(cast.mine, []),
    )),
  )
  let traded =
    loaded_at(cast:, character_id: cast.mine, location: bags, bag_index: 2)
  assert same(traded) as "trade"

  // Sold to a vendor and bought back.
  let credits = db.credits_of(store: cast.store, character_id: cast.mine)
  let assert store.Sold(words: [sold], ..) =
    items(
      cast:,
      request: store.SellToVendor(
        account_id: cast.account,
        character_id: store.character_id(cast.mine),
        session_epoch: epoch(cast:, character_id: cast.mine),
        currency_type_id: 1,
        held: credits,
        after: credits + price,
        sold: [
          store.SoldStack(
            item_guid: made.item_guid,
            location: bags,
            held_count: 1,
            sold_count: 1,
          ),
        ],
      ),
    )
  assert sold == store.SoldWord(item_guid: made.item_guid, words: kept)
    as "the sale answers with the values the buyback entry shows"
  let assert store.Bought(made: [bought], ..) =
    items(
      cast:,
      request: store.BuyFromVendor(
        account_id: cast.account,
        character_id: store.character_id(cast.mine),
        session_epoch: epoch(cast:, character_id: cast.mine),
        currency_type_id: 1,
        held: credits + price,
        cost: price,
        grow: [],
        make: [
          store.NewStack(
            location: bags,
            bag_index: 0,
            stack_count: 1,
            words: sold.words,
          ),
        ],
        satchel: [],
        item2_id: Item2Id(item2),
        reuse_item_guid: Some(made.item_guid),
      ),
    )
  assert same(bought) as "buyback"
  assert same(loaded_at(
    cast:,
    character_id: cast.mine,
    location: bags,
    bag_index: 0,
  ))
    as "a second login"
}

pub fn a_crafted_item_outlives_its_makers_character_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let _ = craft(cast:, maker: cast.theirs)
  db.delete_character(cast:, character_id: cast.theirs)
  let held =
    loaded_at(cast:, character_id: cast.mine, location: bags, bag_index: 0)
  assert held.words == words(maker: cast.theirs)
    as "the item keeps its values and still names its maker"
}

/// What the table answers a row whose values are the SQL `values`, in the order item_guid,
/// core_item2_id, property_ids, charges, charge_step, split, crafter_character_id: the name of
/// the constraint that refused it, or "stored".
fn planted(cast cast: Cast, values values: String) -> String {
  let result =
    pog.query(
      "insert into crafted_item (item_guid, core_item2_id, property_ids, charges, charge_step, split, crafter_character_id) values ("
      <> values
      <> ")",
    )
    |> pog.execute(cast.store.pool)
  case result {
    Ok(_) -> "stored"
    Error(pog.ConstraintViolated(constraint:, ..)) -> constraint
    Error(error) -> panic as pog_error(error)
  }
}

fn pog_error(error: pog.QueryError) -> String {
  "the row was refused for no constraint: " <> string.inspect(error)
}

pub fn the_crafted_item_table_refuses_what_no_craft_makes_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  assert planted(
      cast:,
      values: "1, 84107, '{32,5,0,0,0}', '{512,-512,0,0,0}', 32, 255, 1",
    )
    == "stored"
    as "the most a craft makes"
  let rows = [
    #(
      "no core",
      "2, 0, '{32,5,0,0,0}', '{0,0,0,0,0}', 32, 0, 1",
      "crafted_item_core_is_an_item",
    ),
    #(
      "a sixth entry",
      "2, 84107, '{32,5,0,0,0,0}', '{0,0,0,0,0}', 32, 0, 1",
      "crafted_item_holds_five_properties",
    ),
    #(
      "a charge past 512",
      "2, 84107, '{32,5,0,0,0}', '{513,0,0,0,0}', 32, 0, 1",
      "crafted_item_holds_five_charges_in_range",
    ),
    #(
      "a split past 255",
      "2, 84107, '{32,5,0,0,0}', '{0,0,0,0,0}', 32, 256, 1",
      "crafted_item_split_is_a_byte",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, values, constraint) = row
    assert planted(cast:, values:) == constraint as what
  })
}
