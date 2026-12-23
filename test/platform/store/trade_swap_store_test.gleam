//// The swap of a player trade on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from the store's contract in
//// the doc comment of `SwapTrade` (`genesis_prime/platform/store/store`): each side's stacks
//// and credits move to the other all or none, only while both logins hold their characters,
//// both purses hold what the request says and each stack is as it was read, and no purse that
//// gets credits passes its cap. The stacks keep their guids.

import genesis_prime/platform/store/store.{
  type HeldItem, type TradeSide, type TradeSwap, ForItems, GivenStack, Items,
  ItemsNotSaved, ItemsSaved, SwapTrade, TradeSide, TradeSwap,
}
import genesis_prime/shared/item/item_refund
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/order
import platform/store/account_store_support.{type Store}
import qcheck
import support/trade_store_support.{type Holding, type Who, Holding}
import tools/open_wait
import tools/owned_test

/// Above any credits a test's characters hold.
const no_cap = 1_000_000

/// The whole numbers from `first` to `last`.
fn from_to(first: Int, last: Int) -> List(Int) {
  int.range(from: last, to: first - 1, with: [], run: fn(numbers, number) {
    [number, ..numbers]
  })
}

/// The side of a swap that gives `credits` and the stacks of `moves`, each the inventory index
/// it is at and the index of the other side's bags it goes to.
fn side(
  held: Holding,
  credits credits: Int,
  moves moves: List(#(Int, Int)),
) -> TradeSide {
  TradeSide(
    account_id: held.who.account,
    character_id: held.who.character_id,
    session_epoch: held.epoch,
    credits_held: held.credits,
    credits_given: credits,
    most_credits: no_cap,
    gives: list.map(moves, fn(move) {
      GivenStack(item: at(held, move.0), to_index: move.1)
    }),
  )
}

fn at(held: Holding, index: Int) -> HeldItem {
  let assert Ok(item) =
    list.find(held.items, fn(item) { item.bag_index == index })
    as "a stack at the index"
  item
}

fn swap(store: Store, swap: TradeSwap) -> store.ItemsAnswer {
  let assert ForItems(answer) =
    account_store_support.ask(store:, request: Items(SwapTrade(swap:)))
  answer
}

/// Each asks at the same time; the answers in the order they came.
fn at_once(store: Store, swaps: List(TradeSwap)) -> List(store.ItemsAnswer) {
  let answers = process.new_subject()
  list.each(swaps, fn(one) {
    process.spawn(fn() { process.send(answers, swap(store, one)) })
  })
  list.map(swaps, fn(_) {
    open_wait.received(from: answers, what: "a swap's answer")
  })
}

/// The guid at each inventory index, and the credits.
fn stored(store: Store, who: Who) -> #(List(#(Int, Int)), Int) {
  let held = trade_store_support.holding(store:, who:)
  #(
    list.map(held.items, fn(item) { #(item.bag_index, item.item_guid) }),
    held.credits,
  )
}

fn guid(held: Holding, index: Int) -> Int {
  at(held, index).item_guid
}

pub fn a_swap_moves_every_item_and_coin_or_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(2)
  let ann =
    trade_store_support.character(store:, name: "Ann Trader", indexes: [0, 1])
  let bo =
    trade_store_support.character(store:, name: "Bo Trader", indexes: [0])
  let trade = fn(a: Holding, b: Holding) {
    TradeSwap(
      inviter: side(a, credits: 100, moves: [#(0, 3), #(1, 4)]),
      invited: side(b, credits: 0, moves: [#(0, 0)]),
    )
  }
  // The other side's one stack is not as it was read: nothing of either side moves.
  let #(a, b) = #(
    trade_store_support.holding(store:, who: ann),
    trade_store_support.holding(store:, who: bo),
  )
  let whole = trade(a, b)
  let assert [given] = whole.invited.gives
  let grown =
    GivenStack(
      ..given,
      item: store.HeldItem(
        ..given.item,
        stack_count: given.item.stack_count + 1,
      ),
    )
  assert swap(
      store,
      TradeSwap(..whole, invited: TradeSide(..whole.invited, gives: [grown])),
    )
    == ItemsNotSaved
  assert stored(store, ann) == #([#(0, guid(a, 0)), #(1, guid(a, 1))], 1000)
  assert stored(store, bo) == #([#(0, guid(b, 0))], 1000)

  let #(a, b) = #(
    trade_store_support.holding(store:, who: ann),
    trade_store_support.holding(store:, who: bo),
  )
  assert swap(store, trade(a, b)) == ItemsSaved
  assert stored(store, ann) == #([#(0, guid(b, 0))], 900)
  assert stored(store, bo) == #([#(3, guid(a, 0)), #(4, guid(a, 1))], 1100)
  account_store_support.stop(store)
}

/// Over random offers, one after another, the two characters hold 2,000 credits between them
/// and every stack is held by exactly one of them.
pub fn a_swap_keeps_the_sum_of_items_and_credits_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(2)
  let ann =
    trade_store_support.character(store:, name: "Ann Trader", indexes: [0, 1, 2])
  let bo =
    trade_store_support.character(store:, name: "Bo Trader", indexes: [0, 1])
  let guids = fn(a: Holding, b: Holding) {
    list.append(a.items, b.items)
    |> list.map(fn(item) { item.item_guid })
    |> list.sort(int.compare)
  }
  let first =
    guids(
      trade_store_support.holding(store:, who: ann),
      trade_store_support.holding(store:, who: bo),
    )
  let offer =
    qcheck.tuple2(
      qcheck.bounded_int(from: 0, to: 31),
      qcheck.bounded_int(from: 0, to: 1200),
    )
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(20),
    qcheck.tuple2(offer, offer),
    fn(drawn) {
      let #(from_ann, from_bo) = drawn
      let #(a, b) = #(
        trade_store_support.holding(store:, who: ann),
        trade_store_support.holding(store:, who: bo),
      )
      // Bit n of the offer's mask gives the n-th stack held, into the slots past 10 that the
      // other side's own stacks have not taken.
      let chosen = fn(held: Holding, mask: Int, other: Holding) {
        let free =
          from_to(10, 40)
          |> list.filter(fn(index) {
            !list.any(other.items, fn(item) { item.bag_index == index })
          })
        let given =
          list.index_map(held.items, fn(item, place) { #(place, item) })
          |> list.filter(fn(entry) {
            int.bitwise_and(mask, int.bitwise_shift_left(1, entry.0)) != 0
          })
          |> list.map(fn(entry) { { entry.1 }.bag_index })
        list.zip(given, free)
      }
      let offered =
        TradeSwap(
          inviter: side(
            a,
            credits: int.min(from_ann.1, a.credits),
            moves: chosen(a, from_ann.0, b),
          ),
          invited: side(
            b,
            credits: int.min(from_bo.1, b.credits),
            moves: chosen(b, from_bo.0, a),
          ),
        )
      assert swap(store, offered) == ItemsSaved
      let #(a, b) = #(
        trade_store_support.holding(store:, who: ann),
        trade_store_support.holding(store:, who: bo),
      )
      assert a.credits + b.credits == 2000
      assert guids(a, b) == first
    },
  )
  account_store_support.stop(store)
}

pub fn a_swap_run_twice_at_once_happens_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(2)
  let ann =
    trade_store_support.character(store:, name: "Ann Trader", indexes: [0])
  let bo =
    trade_store_support.character(store:, name: "Bo Trader", indexes: [0])
  let #(a, b) = #(
    trade_store_support.holding(store:, who: ann),
    trade_store_support.holding(store:, who: bo),
  )
  let once =
    TradeSwap(
      inviter: side(a, credits: 100, moves: [#(0, 1)]),
      invited: side(b, credits: 0, moves: []),
    )
  let answers = at_once(store, [once, once])
  assert list.count(answers, fn(answer) { answer == ItemsSaved }) == 1
  assert list.count(answers, fn(answer) { answer == ItemsNotSaved }) == 1
  assert stored(store, ann) == #([], 900)
  assert stored(store, bo) == #([#(0, guid(b, 0)), #(1, guid(a, 0))], 1100)
  account_store_support.stop(store)
}

pub fn two_opposite_swaps_do_not_deadlock_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(2)
  let ann =
    trade_store_support.character(store:, name: "Ann Trader", indexes: [0])
  let bo =
    trade_store_support.character(store:, name: "Bo Trader", indexes: [0])
  // Each names the two characters in the other order.
  list.each(from_to(1, 10), fn(_) {
    let #(a, b) = #(
      trade_store_support.holding(store:, who: ann),
      trade_store_support.holding(store:, who: bo),
    )
    let one_way = side(a, credits: 10, moves: [])
    let other_way = side(b, credits: 5, moves: [])
    let answers =
      at_once(store, [
        TradeSwap(inviter: one_way, invited: other_way),
        TradeSwap(inviter: other_way, invited: one_way),
      ])
    // Neither is refused for a deadlock; one finds the purses changed.
    assert list.sort(answers, fn(x, y) {
        case x == ItemsSaved, y == ItemsSaved {
          True, False -> order.Lt
          False, True -> order.Gt
          _, _ -> order.Eq
        }
      })
      == [ItemsSaved, ItemsNotSaved]
  })
  account_store_support.stop(store)
}

pub fn a_swap_against_a_moved_item_a_spent_coin_or_a_newer_login_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(2)
  let ann =
    trade_store_support.character(store:, name: "Ann Trader", indexes: [0])
  let bo =
    trade_store_support.character(store:, name: "Bo Trader", indexes: [0])
  let cases = [
    #("the stack was moved", fn(side: TradeSide) {
      let assert [given] = side.gives
      let item = store.HeldItem(..given.item, bag_index: 7)
      TradeSide(..side, gives: [GivenStack(..given, item:)])
    }),
    #("a coin was spent", fn(side: TradeSide) {
      TradeSide(..side, credits_held: side.credits_held + 1)
    }),
    #("a newer login holds the character", fn(side: TradeSide) {
      let assert Ok(session_epoch) =
        store.session_epoch(
          number: store.session_epoch_number(side.session_epoch) - 1,
        )
      TradeSide(..side, session_epoch:)
    }),
  ]
  list.each(cases, fn(tampered) {
    let #(what, tamper) = tampered
    list.each([True, False], fn(inviter_is_stale) {
      let #(a, b) = #(
        trade_store_support.holding(store:, who: ann),
        trade_store_support.holding(store:, who: bo),
      )
      let inviter = side(a, credits: 100, moves: [#(0, 1)])
      let invited = side(b, credits: 50, moves: [#(0, 2)])
      let offered = case inviter_is_stale {
        True -> TradeSwap(inviter: tamper(inviter), invited:)
        False -> TradeSwap(inviter:, invited: tamper(invited))
      }
      assert swap(store, offered) == ItemsNotSaved as what
      assert stored(store, ann) == #([#(0, guid(a, 0))], 1000) as what
      assert stored(store, bo) == #([#(0, guid(b, 0))], 1000) as what
    })
  })
  // A character cannot trade with itself.
  let a = trade_store_support.holding(store:, who: ann)
  assert swap(
      store,
      TradeSwap(
        inviter: side(a, credits: 100, moves: []),
        invited: side(a, credits: 0, moves: []),
      ),
    )
    == ItemsNotSaved
  assert stored(store, ann) == #([#(0, guid(a, 0))], 1000)
  account_store_support.stop(store)
}

/// A connection marks a stack whose refund window ended (flags bit 3) in memory alone, so the
/// stored flags lack the bit (`item_refund.closed_at`, `item_refund.marked_at_load`). What was
/// paid for a stack goes back to its buyer only, so whoever gets it in a swap has no refund.
pub fn a_bought_stack_is_swapped_and_its_new_holder_has_no_refund_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(2)
  let now_unix_ms = account_store_support.machine_unix_ms()
  let by_the_timer = fn(items) { item_refund.closed_at(items:, now_unix_ms:).0 }
  let by_a_load = item_refund.marked_at_load(items: _, now_unix_ms:)
  // The end of the refund from now, what the connection made of it, and whether it holds bit 3.
  let rows = [
    #("Ann Timer", "Bo Timer", -1000, by_the_timer, True),
    #("Ann Load", "Bo Load", -1000, by_a_load, True),
    #("Ann Open", "Bo Open", 3_600_000, by_a_load, False),
  ]
  list.each(rows, fn(row) {
    let #(buyer, taker, ends_in_ms, closed, marked) = row
    let ann = trade_store_support.character(store:, name: buyer, indexes: [])
    let bo = trade_store_support.character(store:, name: taker, indexes: [])
    trade_store_support.buys(
      store:,
      who: ann,
      refund: store.Refund(
        until_unix_ms: now_unix_ms + ends_in_ms,
        unit_price: 67,
        currency_type_id: 1,
      ),
    )
    let a = trade_store_support.holding(store:, who: ann)
    let b = trade_store_support.holding(store:, who: bo)
    let a = Holding(..a, items: closed(a.items))
    assert item_refund.forfeited(words: at(a, 0).words) == marked as buyer
    let offered =
      TradeSwap(
        inviter: side(a, credits: 0, moves: [#(0, 1)]),
        invited: side(b, credits: 0, moves: []),
      )
    assert swap(store, offered) == ItemsSaved as buyer
    let after = trade_store_support.holding(store:, who: bo)
    let got = at(after, 1)
    assert got.item_guid == guid(a, 0) as buyer
    assert got.words.refund == None as buyer
  })
  account_store_support.stop(store)
}

pub fn full_bags_can_trade_item_for_item_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(2)
  let every_slot = from_to(0, 15)
  let ann =
    trade_store_support.character(
      store:,
      name: "Ann Trader",
      indexes: every_slot,
    )
  let bo =
    trade_store_support.character(
      store:,
      name: "Bo Trader",
      indexes: every_slot,
    )
  let #(a, b) = #(
    trade_store_support.holding(store:, who: ann),
    trade_store_support.holding(store:, who: bo),
  )
  assert swap(
      store,
      TradeSwap(
        inviter: side(a, credits: 0, moves: [#(3, 5)]),
        invited: side(b, credits: 0, moves: [#(5, 3)]),
      ),
    )
    == ItemsSaved
  let after = trade_store_support.holding(store:, who: ann)
  assert guid(after, 3) == guid(b, 5)
  assert list.length(after.items) == 16
  assert guid(trade_store_support.holding(store:, who: bo), 5) == guid(a, 3)
  account_store_support.stop(store)
}

pub fn a_swap_past_the_credit_cap_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(2)
  let ann =
    trade_store_support.character(store:, name: "Ann Trader", indexes: [0])
  let bo = trade_store_support.character(store:, name: "Bo Trader", indexes: [])
  let with_cap = fn(a: Holding, b: Holding, most_credits: Int) {
    TradeSwap(
      inviter: side(a, credits: 100, moves: [#(0, 0)]),
      invited: TradeSide(..side(b, credits: 0, moves: []), most_credits:),
    )
  }
  let #(a, b) = #(
    trade_store_support.holding(store:, who: ann),
    trade_store_support.holding(store:, who: bo),
  )
  assert swap(store, with_cap(a, b, 1099)) == ItemsNotSaved
  assert stored(store, ann) == #([#(0, guid(a, 0))], 1000)
  assert stored(store, bo) == #([], 1000)
  let #(a, b) = #(
    trade_store_support.holding(store:, who: ann),
    trade_store_support.holding(store:, who: bo),
  )
  assert swap(store, with_cap(a, b, 1100)) == ItemsSaved
  assert stored(store, bo) == #([#(0, guid(a, 0))], 1100)
  account_store_support.stop(store)
}
