//// Every statement that saves a stack of items keeps the stack's words: the random-stat word,
//// the charges, the flags byte, the moment it runs out and its refund. A statement that saved
//// defaults would take them from the player at the next login, so each row here saves a stack
//// with every word the statement keeps and reads it back from the database. Expected values are
//// the words the test itself saves.
////
//// Three statements keep fewer words. A craft, a daily login claim, a reward track claim, an
//// opened bag and a take from the account's inventory make a stack with no refund, as none of
//// them sells it. The realm bank keeps no refund. A mail holds no refund and no time limit,
//// and the rule sends no item that has one.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldItem, type ItemWords, ItemWords, Refund,
}
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support
import platform/store/crafted_item_support
import pog
import support/mail_store_support.{type Cast} as db
import tools/owned_test

/// A stack that no rule of the store treats differently: the store reads no item table.
const item2 = 14_781

/// The bags and the realm bank (`CodeEnumInventoryLocation`).
const bags = 1

const realm = 10

/// A moment far enough ahead that no login deletes the stack or ends its refund.
const far_ahead_ms = 4_000_000_000_000

/// The words of a stack a claim, a craft or an opened bag makes, every one of them set.
fn made_words() -> ItemWords {
  ItemWords(
    ..store.plain_words,
    // A word of the one version the store takes, its roll not 0.
    random_stats: 0x010000000012D687,
    charges: 3,
    item_flags: 9,
    expires_at_unix_ms: Some(far_ahead_ms),
  )
}

/// The words of a stack a move out of the satchel makes: those, and a refund.
fn refundable_words() -> ItemWords {
  ItemWords(
    ..made_words(),
    refund: Some(Refund(
      until_unix_ms: far_ahead_ms,
      unit_price: 7,
      currency_type_id: 1,
    )),
  )
}

fn placed(bag_index bag_index: Int, words words: ItemWords) -> store.Placed {
  store.Placed(item2_id: Item2Id(item2), grow: [], make: [
    store.NewStack(location: bags, bag_index:, stack_count: 2, words:),
  ])
}

/// The stack `character_id` is loaded with at this place.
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

fn mine_at(cast cast: Cast, bag_index bag_index: Int) -> HeldItem {
  loaded_at(cast:, character_id: cast.mine, location: bags, bag_index:)
}

fn items(cast cast: Cast, request request: store.ItemsRequest) -> Nil {
  let assert store.ForItems(answer) =
    account_store_support.ask(store: cast.store, request: store.Items(request:))
  assert answer != store.ItemsNotSaved as "the write is saved"
  Nil
}

fn moved(
  cast cast: Cast,
  item item: HeldItem,
  location location: Int,
  bag_index bag_index: Int,
) -> Nil {
  items(
    cast:,
    request: store.MoveItems(
      account_id: cast.account,
      character_id: store.character_id(cast.mine),
      session_epoch: account_store_support.login_epoch(
        store: cast.store,
        account: cast.account,
        character_id: store.character_id(cast.mine),
      ),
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
}

pub fn every_statement_that_saves_a_stack_keeps_its_words_test() -> Nil {
  use <- owned_test.run(60_000)
  let cast = db.cast()
  let account_id = cast.account
  let character_id = store.character_id(cast.mine)
  // Each read of the stacks is a login, which raises the character's epoch.
  let epoch = fn() {
    account_store_support.login_epoch(
      store: cast.store,
      account: cast.account,
      character_id:,
    )
  }
  // A craft earns experience of a tradeskill the character practises.
  let assert Ok(_) =
    pog.query(
      "insert into character_tradeskill (character_id, tradeskill_id, experience, active) values ($1, 1, 0, true)",
    )
    |> pog.parameter(pog.int(cast.mine))
    |> pog.execute(cast.store.pool)
    as "the tradeskill is stored"

  items(
    cast:,
    request: store.CraftItem(
      account_id:,
      character_id:,
      session_epoch: epoch(),
      tradeskill_id: 1,
      experience: 0,
      experience_after: 10,
      taken: [],
      satchel: [],
      placed: [placed(bag_index: 0, words: made_words())],
    ),
  )
  assert mine_at(cast:, bag_index: 0).words == made_words() as "craft"

  items(
    cast:,
    request: store.ClaimDailyLogin(
      account_id:,
      character_id:,
      session_epoch: epoch(),
      expected_claimed_through: 0,
      daily_login: store.HeldDailyLogin(
        login_days: 1,
        streak: 1,
        last_login_day: 1,
        claimed_through: 1,
      ),
      placed: [placed(bag_index: 1, words: made_words())],
      held_days: [],
    ),
  )
  assert mine_at(cast:, bag_index: 1).words == made_words()
    as "daily login claim"

  let credits = db.credits_of(store: cast.store, character_id: cast.mine)
  items(
    cast:,
    request: store.ClaimRewardTrack(
      account_id:,
      character_id:,
      session_epoch: epoch(),
      expected_claimed_mask: 0,
      row: store.HeldRewardTrack(
        reward_track_id: 1,
        points: 10,
        claimed_mask: 1,
      ),
      reward: store.TrackItem(placed: placed(bag_index: 2, words: made_words())),
      credits_held: credits,
      credits_after: credits,
    ),
  )
  assert mine_at(cast:, bag_index: 2).words == made_words()
    as "reward track claim"

  let bag =
    db.give_item(
      store: cast.store,
      character_id: cast.mine,
      item2_id: item2,
      bag_index: 3,
      stack_count: 1,
    )
  items(
    cast:,
    request: store.OpenBag(
      account_id:,
      character_id:,
      session_epoch: epoch(),
      bag:,
      bag_after: 0,
      placed: placed(bag_index: 4, words: made_words()),
    ),
  )
  assert mine_at(cast:, bag_index: 4).words == made_words() as "bag open"

  let assert store.ForAccountItems(store.AccountItemAdded(held: entry, ..)) =
    account_store_support.ask(
      store: cast.store,
      request: store.AccountItems(store.AddAccountItem(
        account_id:,
        account_item_id: 1,
      )),
    )
  let assert store.ForAccountItems(store.AccountItemTaken(..)) =
    account_store_support.ask(
      store: cast.store,
      request: store.AccountItems(store.TakeAccountItem(
        account_id:,
        character_id:,
        session_epoch: epoch(),
        entry_id: entry.entry_id,
        keeps_entry: False,
        grant: store.GrantedItem(placed: placed(
          bag_index: 5,
          words: made_words(),
        )),
      )),
    )
  assert mine_at(cast:, bag_index: 5).words == made_words()
    as "account item take"

  items(
    cast:,
    request: store.MoveFromSatchel(
      account_id:,
      character_id:,
      session_epoch: epoch(),
      material: store.MaterialChange(material_id: 1, held: 0, after: 0),
      item2_id: Item2Id(item2),
      grow: [],
      make: [
        store.NewStack(
          location: bags,
          bag_index: 6,
          stack_count: 2,
          words: refundable_words(),
        ),
      ],
    ),
  )
  let refundable = mine_at(cast:, bag_index: 6)
  assert refundable.words == refundable_words() as "move out of the satchel"

  items(
    cast:,
    request: store.SplitItem(
      account_id:,
      character_id:,
      session_epoch: epoch(),
      source: refundable,
      count: 1,
      to: store.ItemPlace(location: bags, bag_index: 7),
    ),
  )
  assert mine_at(cast:, bag_index: 7).words == refundable_words() as "split"

  // Into the realm bank and out of it again, the refundable stack.
  moved(cast:, item: refundable, location: realm, bag_index: 0)
  let banked =
    loaded_at(cast:, character_id: cast.mine, location: realm, bag_index: 0)
  assert banked.words == made_words() as "realm bank deposit"
  moved(cast:, item: banked, location: bags, bag_index: 8)
  assert mine_at(cast:, bag_index: 8).words == made_words()
    as "realm bank withdrawal"

  // A mail holds the roll, the charges and the flags. A crafted item holds no roll: it keeps
  // what its craft chose, which a craft writes and a mail carries.
  let mailable =
    ItemWords(
      ..made_words(),
      expires_at_unix_ms: None,
      random_stats: 0,
      crafted: Some(crafted_item_support.crafted(maker: cast.mine)),
    )
  items(
    cast:,
    request: store.CraftItem(
      account_id:,
      character_id:,
      session_epoch: epoch(),
      tradeskill_id: 1,
      experience: 10,
      experience_after: 20,
      taken: [],
      satchel: [],
      placed: [placed(bag_index: 9, words: mailable)],
    ),
  )
  let sent = mine_at(cast:, bag_index: 9)
  let sender = db.Cast(..cast, epoch: epoch())
  let mail_id =
    db.posted(cast: sender, gift: 0, cod: 0, items: [sent], after: 0)
  let assert [mail] =
    db.settle(
      store: cast.store,
      account: account_id,
      character_id: cast.theirs,
      epoch: cast.their_epoch,
    )
  let assert [carried] = mail.items
  assert carried.words == mailable as "mail send"

  let assert store.MailItemTaken =
    db.ask(
      store: cast.store,
      request: db.their_take_request(cast:, mail_id:, item: sent),
    )
  assert loaded_at(
      cast:,
      character_id: cast.theirs,
      location: bags,
      bag_index: 3,
    ).words
    == mailable
    as "mail take"
}
