//// The refund of a stack bought from a vendor, in the database (`character_item`'s
//// `refund_until_unix_ms`, `refund_unit_price` and `refund_currency_type_id`): the refund a
//// stack is made with, loads with, keeps through a merge and leaves with in a sale. Expected
//// values come from these places.
//// - `opcode.0x111.shared_item_fields`, `0x140569d30`: a stack has one window and one price
////   for each of its items, so a merge keeps a refund only when both stacks carry the same
////   one, and a split copies it.
//// - `0x1403d8bc0`: the window is open while its end is after the time of the check, so a
////   row whose end has passed is kept as it was and the rule reads it as closed.
//// - Failure table of the step: a restart with a stack inside its window keeps its end; two
////   sales of the same stack at once, the second answers as for a missing item.
//// - Jim's answer, 2026-12-13: a stack sold back goes to the buyback list with its words, the
////   refund among them.
//// - The stacks are of Item2 1039 (`account_store_support.stackable_item2`), which stacks to
////   20, on a character holding the Novice set and 1000 credits.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldItem, Bought, ForItems, Items, ItemsNotSaved, MergeItems, Sold,
}
import gleam/dynamic/decode
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support.{type Store}
import pog
import support/character_support
import tools/owned_test

/// A refund of `unit_price` credits for each item that ends at `until`.
fn refund(
  until until: Int,
  unit_price unit_price: Int,
) -> Option(store.Refund) {
  Some(store.Refund(until_unix_ms: until, unit_price:, currency_type_id: 1))
}

fn words_with(refund refund: Option(store.Refund)) -> store.ItemWords {
  store.ItemWords(..store.plain_words, refund:)
}

/// The stacks of one purchase: `count` of the stackable Item2 at each inventory slot, with the
/// refund given.
fn made_stacks(
  stacks stacks: List(#(Int, Option(store.Refund))),
  count count: Int,
) -> List(store.NewStack) {
  list.map(stacks, fn(stack) {
    store.NewStack(
      location: 1,
      bag_index: stack.0,
      stack_count: count,
      words: words_with(refund: stack.1),
    )
  })
}

/// A purchase of the stacks, which costs nothing, of the stackable Item2.
fn buy(
  store store: Store,
  account account: store.AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  make make: List(store.NewStack),
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Items(
      store.BuyFromVendor(
        account_id: account,
        character_id:,
        session_epoch: character_support.epoch(epoch),
        currency_type_id: 1,
        held: 1000,
        cost: 0,
        grow: [],
        make:,
        item2_id: Item2Id(account_store_support.stackable_item2),
        satchel: [],
      ),
    ),
  )
}

/// A character holding nothing but its Novice set, on a store of its own, logged in.
fn character(store store: Store) -> #(store.AccountId, store.CharacterId, Int) {
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [])
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  #(account, character_id, epoch)
}

/// The refund the load finds on the item of the inventory slot.
fn refund_in(
  items items: List(HeldItem),
  index index: Int,
) -> Option(store.Refund) {
  account_store_support.item_in_bag(items:, index:).words.refund
}

/// Why an update was refused: by the named check constraint, or by something else.
type Refusal {
  Constraint(name: String)
  NotAConstraint
}

/// An update of the refund columns of an item, with the values given, answering the name of the
/// check that refused it.
fn set_refund(
  store store: Store,
  guid guid: Int,
  until until: Option(Int),
  price price: Option(Int),
  currency currency: Option(Int),
) -> Result(Nil, Refusal) {
  pog.query(
    "update character_item set refund_until_unix_ms = $2, refund_unit_price = $3, refund_currency_type_id = $4 where item_guid = $1",
  )
  |> pog.parameter(pog.int(guid))
  |> pog.parameter(pog.nullable(pog.int, until))
  |> pog.parameter(pog.nullable(pog.int, price))
  |> pog.parameter(pog.nullable(pog.int, currency))
  |> pog.returning(decode.success(Nil))
  |> pog.execute(store.pool)
  |> result_to_check
}

fn result_to_check(
  result: Result(pog.Returned(Nil), pog.QueryError),
) -> Result(Nil, Refusal) {
  case result {
    Ok(_) -> Ok(Nil)
    Error(pog.ConstraintViolated(constraint:, ..)) ->
      Error(Constraint(constraint))
    Error(_) -> Error(NotAConstraint)
  }
}

pub fn the_refund_columns_are_all_null_or_all_set_and_refuse_a_price_below_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, epoch) = character(store:)
  let assert ForItems(Bought(made: [stack], ..)) =
    buy(
      store:,
      account:,
      character_id:,
      epoch:,
      make: made_stacks(stacks: [#(1, None)], count: 5),
    )
    as "a purchase makes one stack"
  let put = fn(until, price, currency) {
    set_refund(store:, guid: stack.item_guid, until:, price:, currency:)
  }
  // The columns are all set or all empty, and a price is at least 1 credit: a refund for
  // nothing is no refund (`0x1403d8cb0` shows an entry only for an amount above 0).
  assert put(Some(5000), Some(67), Some(1)) == Ok(Nil)
    as "all three set is accepted"
  assert put(None, None, None) == Ok(Nil) as "all three empty is accepted"
  let whole = "character_item_refund_is_whole"
  assert put(Some(5000), None, None) == Error(Constraint(whole))
    as "an end with no price is refused"
  assert put(None, Some(67), Some(1)) == Error(Constraint(whole))
    as "a price with no end is refused"
  assert put(Some(5000), Some(67), None) == Error(Constraint(whole))
    as "a price with no currency is refused"
  let positive = "character_item_refund_price_is_positive"
  assert put(Some(5000), Some(0), Some(1)) == Error(Constraint(positive))
    as "a price of 0 is refused"
  assert put(Some(5000), Some(-3), Some(1)) == Error(Constraint(positive))
    as "a negative price is refused"
  account_store_support.stop(store)
}

pub fn a_refund_currency_type_outside_1_to_14_is_refused_by_the_store_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, epoch) = character(store:)
  let assert ForItems(Bought(made: [stack], ..)) =
    buy(
      store:,
      account:,
      character_id:,
      epoch:,
      make: made_stacks(stacks: [#(1, None)], count: 5),
    )
    as "a purchase makes one stack"
  let put = fn(currency) {
    set_refund(
      store:,
      guid: stack.item_guid,
      until: Some(5000),
      price: Some(67),
      currency: Some(currency),
    )
  }
  // The wallet holds the types 1 to 14 (character_currency), and the client's reader takes a
  // type of 15 as a marker, not money (`0x140569d30.refund`, `0x1406756d0`): no other type
  // is a refund's currency.
  assert put(1) == Ok(Nil) as "type 1, the lowest the wallet holds"
  assert put(14) == Ok(Nil) as "type 14, the highest the wallet holds"
  let money = "character_item_refund_currency_type_is_money"
  assert put(0) == Error(Constraint(money)) as "type 0 is refused"
  assert put(15) == Error(Constraint(money))
    as "type 15, the reader's marker, is refused"
  assert put(-1) == Error(Constraint(money)) as "a negative type is refused"
  account_store_support.stop(store)
}

pub fn buy_from_vendor_writes_the_refund_of_each_new_stack_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, epoch) = character(store:)
  let first = refund(until: 1_700_000_100_000, unit_price: 67)
  let second = refund(until: 1_700_000_200_000, unit_price: 9)
  let assert ForItems(Bought(made:, ..)) =
    buy(
      store:,
      account:,
      character_id:,
      epoch:,
      make: made_stacks(
        stacks: [#(1, first), #(2, second), #(3, None)],
        count: 5,
      ),
    )
    as "a purchase of three stacks is saved"
  assert list.map(made, fn(item) { item.words.refund }) == [first, second, None]
    as "the answer carries the refund of each stack it made, in the order of the request"
  let #(_, items) =
    account_store_support.bought_state(store:, account:, character_id:)
  assert refund_in(items:, index: 1) == first
  assert refund_in(items:, index: 2) == second
    as "each stack was written with its own end and price"
  assert refund_in(items:, index: 3) == None
    as "a stack made with no refund holds none"
  account_store_support.stop(store)
}

pub fn load_character_items_returns_the_refund_and_a_restart_keeps_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, epoch) = character(store:)
  // One end that is far ahead of any clock and one long past: a load reads both as saved,
  // and the rule reads the past one as closed (`0x1403d8bc0`).
  let open = refund(until: 4_000_000_000_000, unit_price: 67)
  let ended = refund(until: 1000, unit_price: 12)
  let assert ForItems(Bought(..)) =
    buy(
      store:,
      account:,
      character_id:,
      epoch:,
      make: made_stacks(stacks: [#(1, open), #(2, ended), #(3, None)], count: 2),
    )
    as "a purchase of three stacks is saved"
  list.each([1, 2], fn(_) {
    // Each login is a restart of the connection: the items come back from the table.
    let #(_, items) =
      account_store_support.login(store:, account:, character_id:)
    assert refund_in(items:, index: 1) == open
      as "a stack inside its window is loaded with its end and price"
    assert refund_in(items:, index: 2) == ended
      as "a stack after its window is loaded as it was saved"
    assert refund_in(items:, index: 3) == None
  })
  let before = account_store_support.held_by(store:, account:, character_id:)
  let novice =
    list.filter(before, fn(item) { item.bag_index != 1 && item.location == 0 })
  assert list.all(novice, fn(item) { item.words.refund == None })
    as "an item that was never bought holds no refund"
  account_store_support.stop(store)
}

pub fn a_merge_keeps_the_refund_only_when_both_stacks_carry_the_same_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, epoch) = character(store:)
  let same = refund(until: 4_000_000_000_000, unit_price: 67)
  let later = refund(until: 4_000_000_000_500, unit_price: 67)
  let dearer = refund(until: 4_000_000_000_000, unit_price: 68)
  // #(why, source's refund, target's refund, the target's refund after the merge)
  let rows = [
    #("the same refund", same, same, same),
    #("another end", same, later, None),
    #("another price", same, dearer, None),
    #("a refund against none", same, None, None),
    #("none against a refund", None, same, None),
    #("none against none", None, None, None),
  ]
  // The source of row n is at slot 2n and its target at slot 2n + 1.
  let stacks =
    list.index_map(rows, fn(row, n) {
      let #(_, source, target, _) = row
      [#(2 * n, source), #(2 * n + 1, target)]
    })
    |> list.flatten
  let assert ForItems(Bought(..)) =
    buy(
      store:,
      account:,
      character_id:,
      epoch:,
      make: made_stacks(stacks:, count: 3),
    )
    as "a purchase of the twelve stacks is saved"
  let #(epoch, items) =
    account_store_support.login(store:, account:, character_id:)
  list.index_map(rows, fn(row, n) {
    let #(why, _, _, _) = row
    let source = account_store_support.item_in_bag(items:, index: 2 * n)
    let target = account_store_support.item_in_bag(items:, index: 2 * n + 1)
    assert account_store_support.ask(
        store:,
        request: Items(MergeItems(
          account_id: account,
          character_id:,
          session_epoch: character_support.epoch(epoch),
          source:,
          target:,
          count: 3,
        )),
      )
      == ForItems(store.ItemsSaved)
      as { why <> ": the merge is saved" }
    Nil
  })
  let #(_, after) = account_store_support.login(store:, account:, character_id:)
  list.index_map(rows, fn(row, n) {
    let #(why, _, _, kept) = row
    let target =
      account_store_support.item_in_bag(items: after, index: 2 * n + 1)
    assert target.stack_count == 6 as { why <> ": the target holds the sum" }
    assert target.words.refund == kept
      as {
        why
        <> ": a stack has one window and one price for all its items, so the merged stack keeps the refund only when both carried it"
      }
  })
  account_store_support.stop(store)
}

pub fn sell_to_vendor_returns_the_refund_in_the_sold_words_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, epoch) = character(store:)
  let open = refund(until: 4_000_000_000_000, unit_price: 67)
  let assert ForItems(Bought(..)) =
    buy(
      store:,
      account:,
      character_id:,
      epoch:,
      make: made_stacks(stacks: [#(1, open), #(2, None)], count: 4),
    )
    as "a purchase of two stacks is saved"
  let #(epoch, items) =
    account_store_support.login(store:, account:, character_id:)
  let refunded = account_store_support.item_in_bag(items:, index: 1)
  let plain = account_store_support.item_in_bag(items:, index: 2)
  assert sell(store:, account:, character_id:, epoch:, sold: [
      store.SoldStack(
        item_guid: refunded.item_guid,
        location: 1,
        held_count: 4,
        sold_count: 3,
      ),
      store.SoldStack(
        item_guid: plain.item_guid,
        location: 1,
        held_count: 4,
        sold_count: 4,
      ),
    ])
    == ForItems(
      Sold(amount: 1100, words: [
        store.SoldWord(
          item_guid: refunded.item_guid,
          words: words_with(refund: open),
        ),
        store.SoldWord(
          item_guid: plain.item_guid,
          words: words_with(refund: None),
        ),
      ]),
    )
    as "the answer gives the words of each stack sold, the refund of the first among them, which the buyback entry keeps"
  let #(_, after) =
    account_store_support.bought_state(store:, account:, character_id:)
  assert refund_in(items: after, index: 1) == open
    as "the part of the stack left keeps its refund"
  account_store_support.stop(store)
}

pub fn a_second_sale_of_the_same_stack_answers_as_a_missing_item_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, epoch) = character(store:)
  let open = refund(until: 4_000_000_000_000, unit_price: 67)
  let assert ForItems(Bought(..)) =
    buy(
      store:,
      account:,
      character_id:,
      epoch:,
      make: made_stacks(stacks: [#(1, open)], count: 4),
    )
    as "a purchase of a stack is saved"
  let #(epoch, items) =
    account_store_support.login(store:, account:, character_id:)
  let stack = account_store_support.item_in_bag(items:, index: 1)
  let send = fn(after) {
    sell(store:, account:, character_id:, epoch:, sold: [
      store.SoldStack(
        item_guid: stack.item_guid,
        location: 1,
        held_count: 4,
        sold_count: 4,
      ),
    ])
    |> fn(answer) { #(answer, after) }
  }
  let #(first, _) = send(1100)
  assert first
    == ForItems(
      Sold(amount: 1100, words: [
        store.SoldWord(
          item_guid: stack.item_guid,
          words: words_with(refund: open),
        ),
      ]),
    )
    as "the first sale of the stack is saved"
  let #(second, _) = send(1100)
  assert second == ForItems(ItemsNotSaved)
    as "the second names a stack that is gone, so it is answered as a missing item and the credits are paid once"
  let #(credits, after) =
    account_store_support.bought_state(store:, account:, character_id:)
  assert credits == 1100
  assert list.any(after, fn(item) { item.item_guid == stack.item_guid })
    == False
  account_store_support.stop(store)
}

/// A sale of the stacks for credits, from the 1000 the character holds to 1100.
fn sell(
  store store: Store,
  account account: store.AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  sold sold: List(store.SoldStack),
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Items(store.SellToVendor(
      account_id: account,
      character_id:,
      session_epoch: character_support.epoch(epoch),
      currency_type_id: 1,
      held: 1000,
      after: 1100,
      sold:,
    )),
  )
}
