//// The opening of a loot bag on the real store against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract of `OpenBag` (`genesis_prime/platform/store/store`): one request removes the bag
////   (or lowers its stack to `bag_after`) and gives the yield, growing a held stack or making a new
////   one, in one transaction; a stack not held as the request says, a login that is no longer
////   current, or a refusal of the database leaves every row as it was.
//// - `priv/migrations/0019_*`: the table's unique key `character_item_one_per_slot` is deferred to
////   the commit, so a bag removed and the yield made at its place, in one statement, is allowed,
////   and a made stack at a taken place is refused.
//// - Item2 49996 is a loot bag (stack 30) and 49988 its yield (stack 99).
//// - A salvage into a material is the same request with the satchel's change beside it
////   (`OpenBag.satchel`): Item2 447 is armor, and 81857 the metal that is material 188.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldItem, ForItems, ItemMade, ItemsNotSaved, ItemsSaved, NewStack,
  OpenBag, Placed, SaveRefused, StackGrowth,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support.{type Stored}
import shared/item/item_charge_support
import tools/owned_test

const bag = 49_996

const yield = 49_988

fn opening(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  bag bag: HeldItem,
  bag_after bag_after: Int,
  grow grow: List(store.StackGrowth),
  make make: List(store.NewStack),
) -> store.Request {
  store.Items(OpenBag(
    account_id: stored.account,
    character_id: stored.character_id,
    session_epoch: epoch,
    bag:,
    bag_after:,
    placed: Placed(item2_id: Item2Id(yield), grow:, make:),
    satchel: None,
  ))
}

fn made(location location: Int, bag_index bag_index: Int) -> store.NewStack {
  NewStack(location:, bag_index:, stack_count: 1, words: store.plain_words)
}

/// A login: the epoch it is told and the items of the bags it finds, by place. Each login raises
/// the epoch, so a request is made under the epoch of the login just before it.
fn login(stored stored: Stored) -> #(store.SessionEpoch, List(HeldItem)) {
  let #(number, items) = item_charge_support.loaded(stored:)
  let assert Ok(epoch) = store.session_epoch(number) as "a login's epoch"
  #(epoch, list.sort(items, fn(a, b) { int.compare(a.bag_index, b.bag_index) }))
}

fn summary(items items: List(HeldItem)) -> List(#(Int, Int, Int, Int)) {
  list.map(items, fn(item) {
    #(item.item_guid, item.item2_id.value, item.bag_index, item.stack_count)
  })
}

pub fn bag_open_store_removes_the_bag_and_gives_the_item_in_one_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored =
    item_charge_support.stored_holding([
      item_charge_support.bag_item(
        item2: bag,
        bag_index: 0,
        count: 1,
        charges: 0,
      ),
      item_charge_support.bag_item(
        item2: bag,
        bag_index: 1,
        count: 3,
        charges: 0,
      ),
      item_charge_support.bag_item(
        item2: yield,
        bag_index: 2,
        count: 10,
        charges: 0,
      ),
    ])
  let #(epoch, before) = login(stored:)
  let assert [single, stack, yielded] = before as "the three stacks are held"
  // A failure leaves every row as it was: the held count of the grown stack is not the stored one.
  assert account_store_support.ask(
      store: stored.store,
      request: opening(
        stored:,
        epoch:,
        bag: single,
        bag_after: 0,
        grow: [
          StackGrowth(
            item_guid: yielded.item_guid,
            held_count: 9,
            new_count: 10,
          ),
        ],
        make: [],
      ),
    )
    == ForItems(ItemsNotSaved)
    as "a stack not held as asked saves nothing"
  let #(epoch, now_held) = login(stored:)
  assert summary(items: now_held) == summary(items: before)
    as "the bag was not removed"
  // A made stack at a place that holds an item breaks the unique key: the bag stays.
  assert account_store_support.ask(
      store: stored.store,
      request: opening(
        stored:,
        epoch:,
        bag: single,
        bag_after: 0,
        grow: [],
        make: [made(location: 1, bag_index: 1)],
      ),
    )
    == ForItems(SaveRefused(constraint: "character_item_one_per_slot"))
    as "a made stack at a taken place is refused"
  let #(epoch, now_held) = login(stored:)
  assert summary(items: now_held) == summary(items: before)
    as "the refused open left the bag"
  // The last bag of a stack goes and the yield is made in its place, in one request.
  let answer =
    account_store_support.ask(
      store: stored.store,
      request: opening(
        stored:,
        epoch:,
        bag: single,
        bag_after: 0,
        grow: [],
        make: [made(location: 1, bag_index: 0)],
      ),
    )
  let assert ForItems(ItemMade(item_guid:)) = answer
    as "the store answers with the made stack's guid"
  let #(epoch, after) = login(stored:)
  assert summary(items: after)
    == [
      #(item_guid, yield, 0, 1),
      #(stack.item_guid, bag, 1, 3),
      #(yielded.item_guid, yield, 2, 10),
    ]
    as "the bag's row is replaced by the yield at its place"
  // A stack of bags is lowered and a held stack grows, in one request answered as saved.
  assert account_store_support.ask(
      store: stored.store,
      request: opening(
        stored:,
        epoch:,
        bag: stack,
        bag_after: 2,
        grow: [
          StackGrowth(
            item_guid: yielded.item_guid,
            held_count: 10,
            new_count: 11,
          ),
        ],
        make: [],
      ),
    )
    == ForItems(ItemsSaved)
  let #(epoch, after) = login(stored:)
  assert summary(items: after)
    == [
      #(item_guid, yield, 0, 1),
      #(stack.item_guid, bag, 1, 2),
      #(yielded.item_guid, yield, 2, 11),
    ]
    as "the stack of bags is lowered and the held stack grown"
  // The same request again does not match (the bag is no longer held as given): nothing changes.
  assert account_store_support.ask(
      store: stored.store,
      request: opening(
        stored:,
        epoch:,
        bag: stack,
        bag_after: 1,
        grow: [
          StackGrowth(
            item_guid: yielded.item_guid,
            held_count: 10,
            new_count: 11,
          ),
        ],
        make: [],
      ),
    )
    == ForItems(ItemsNotSaved)
    as "a bag no longer held as given saves nothing"
  let #(_, last) = login(stored:)
  assert summary(items: last) == summary(items: after)
  account_store_support.stop(stored.store)
}

pub fn a_salvage_takes_the_item_and_fills_the_satchel_or_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored =
    item_charge_support.stored_holding([
      item_charge_support.bag_item(
        item2: 447,
        bag_index: 0,
        count: 1,
        charges: 0,
      ),
    ])
  let held = fn() {
    let assert store.CharacterLoaded(items:, materials:, ..) =
      account_store_support.load_character(
        store: stored.store,
        account: stored.account,
        character_id: stored.character_id,
      )
    #(list.filter(items, fn(item) { item.location == 1 }), materials)
  }
  let salvage = fn(epoch, gear, counted) {
    account_store_support.ask(
      store: stored.store,
      request: store.Items(OpenBag(
        account_id: stored.account,
        character_id: stored.character_id,
        session_epoch: epoch,
        bag: gear,
        bag_after: 0,
        placed: Placed(item2_id: Item2Id(81_857), grow: [], make: []),
        satchel: Some(store.MaterialChange(
          material_id: 188,
          held: counted,
          after: counted + 1,
        )),
      )),
    )
  }
  let #(epoch, before) = login(stored:)
  let assert [gear] = before as "the armor is held"
  // A login that is no longer current.
  let #(_, _) = login(stored:)
  assert salvage(epoch, gear, 0) == ForItems(ItemsNotSaved)
  assert held() == #(before, []) as "nothing changed for a stale login"
  // The satchel count moved.
  let #(epoch, _) = login(stored:)
  assert salvage(epoch, gear, 3) == ForItems(ItemsNotSaved)
  assert held() == #(before, []) as "nothing changed for a moved count"
  // The satchel's count holds, but the gear is not as held: the count written first goes back.
  let #(epoch, _) = login(stored:)
  assert salvage(epoch, store.HeldItem(..gear, stack_count: 2), 0)
    == ForItems(ItemsNotSaved)
  assert held() == #(before, []) as "nothing changed for gear not as held"
  // Both change together.
  let #(epoch, _) = login(stored:)
  assert salvage(epoch, gear, 0) == ForItems(ItemsSaved)
  assert held() == #([], [store.HeldMaterial(material_id: 188, count: 1)])
  account_store_support.stop(stored.store)
}
