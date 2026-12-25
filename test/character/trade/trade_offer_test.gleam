//// What two players offer in an open trade, and commit, against the trades service's rule with
//// no process (`support/trade_desk_support`): what each client is written. Ann invited Bo, so
//// Ann is the initiator. Expected values come from these places.
//// - `0x1403adc30`: the client offers an item only when it is in the player's bags, may be
////   given to the partner, is not offered yet and the player's side holds fewer than 8. [client]
//// - `P2PTrading.P2PTradeResultCode`: 2 PlayerCanceled, 6 InitiatorCommitted, 7
////   InitiatorUncommitted, 8 TargetCommitted, 9 TargetUncommitted, 10 NothingToTrade, 14
////   ErrorAddingItem, 17 TargetNotAllowedToTrade; and the end flag (`opcode.0x196`). [client]
//// - `opcode.0x18e`, `opcode.0x195`, `opcode.0x198`: an item added, an item removed, a side's
////   credits, each naming the side by its own unit id or the item by its guid. [client]
//// - The server's own rules: any change takes back both commits; a commit within 1,000 ms of a
////   change by the partner is not taken (a marked guess); no trade between factions (a marked
////   guess). [repo]

import genesis_prime/data/message/trade_asked as asked
import genesis_prime/data/message/trade_cancel.{TradeCancel}
import genesis_prime/data/message/trade_commit.{TradeCommit}
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/message/trade_item_remove.{TradeItemRemove}
import genesis_prime/data/message/trade_money_set.{TradeMoneySet}
import genesis_prime/platform/store/store.{type HeldItem, HeldItem, ItemWords}
import gleam/list
import gleam/set
import support/place_support
import support/trade_desk_support.{
  type Desk, type Person, Added, Money, Person, Removed, Result,
} as desk
import support/worn_item_support
import tools/owned_test

const ann = desk.ann

const bo = desk.bo

/// Item2 49969, which is bound to the account.
const account_bound = 49_969

/// The open trade with Ann's stack 11 offered, the time for a commit after it passed, and what
/// was written forgotten.
fn offered() -> Desk {
  desk.opened()
  |> desk.does(ann, asked.TradeItemAdd(TradeItemAdd(11)))
  |> desk.after(ms: 1000)
  |> desk.forget
}

/// The held items with `change` made to the one of the guid.
fn with_stack(
  played: Desk,
  number: Int,
  guid: Int,
  change: fn(HeldItem) -> HeldItem,
) -> List(HeldItem) {
  list.map(desk.person(played, number:).items, fn(item) {
    case item.item_guid == guid {
      True -> change(item)
      False -> item
    }
  })
}

/// Player `number` holding these items from now on, with no word to its trade.
fn holding(played: Desk, number: Int, items: List(HeldItem)) -> Desk {
  desk.with_person(played, number:, change: fn(person) {
    Person(..person, items:)
  })
}

pub fn an_offered_item_is_shown_to_both_sides_with_its_own_words_test() -> Nil {
  use <- owned_test.run(10_000)
  let played = desk.opened()
  let items =
    with_stack(played, ann, 11, fn(item) {
      HeldItem(
        ..item,
        stack_count: 5,
        words: ItemWords(..item.words, random_stats: 77),
      )
    })
  let played =
    holding(played, ann, items)
    |> desk.does(ann, asked.TradeItemAdd(TradeItemAdd(11)))
    |> desk.does(ann, asked.TradeItemAdd(TradeItemAdd(12)))
  let assert [
    Added(entry_id: first, ..) as stack,
    Added(entry_id: second, ..) as other,
  ] = desk.written(played, ann)
  assert stack == Added(first, 101, desk.stacking, 11, 5, 77)
  assert other == Added(second, 101, desk.tradable, 12, 1, other.random_stats)
  // The client names an entry by its id to take it back, so no two entries share one.
  assert first != second
  assert desk.written(played, bo) == [stack, other]
  assert desk.offered(played, ann) == set.from_list([11, 12])
  assert desk.offered(played, bo) == set.new()
}

pub fn an_item_the_client_would_not_offer_is_refused_and_the_trade_stays_open_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = fn(item2_id, location) {
    worn_item_support.held(item2_id:, item_guid: 50, location:, bag_index: 5)
  }
  let flagged = fn(item_flags) {
    let item = held(desk.tradable, 1)
    HeldItem(..item, words: ItemWords(..item.words, item_flags:))
  }
  let cases = [
    #("a guid the player holds no item of", held(desk.tradable, 1), 999),
    #("a worn item", held(desk.tradable, 0), 50),
    #("an item in the bank", held(desk.tradable, 2), 50),
    #("an item bound to the account", held(account_bound, 1), 50),
    #("a soulbound item", flagged(1), 50),
    #("an item never given", flagged(128), 50),
  ]
  list.each(cases, fn(refused) {
    let #(what, item, asked) = refused
    let played = desk.opened()
    let items = [item, ..desk.person(played, number: ann).items]
    let played =
      holding(played, ann, items)
      |> desk.does(ann, asked.TradeItemAdd(TradeItemAdd(asked)))
    assert desk.both(played) == #([Result(14, 0)], []) as what
    assert desk.offered(played, ann) == set.new() as what
    let played =
      played
      |> desk.forget
      |> desk.does(ann, asked.TradeItemAdd(TradeItemAdd(11)))
    let assert [Added(item_guid: 11, ..)] = desk.written(played, bo) as what
  })
}

pub fn a_ninth_item_or_a_second_offer_of_one_item_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let guids = [31, 32, 33, 34, 35, 36, 37, 38, 39]
  let items =
    list.index_map(guids, fn(item_guid, bag_index) {
      worn_item_support.held(
        item2_id: desk.tradable,
        item_guid:,
        location: 1,
        bag_index:,
      )
    })
  let played =
    list.fold(
      list.take(guids, 8),
      holding(desk.opened(), ann, items),
      fn(played, guid) {
        desk.does(played, ann, asked.TradeItemAdd(TradeItemAdd(guid)))
      },
    )
  assert list.length(desk.written(played, bo)) == 8
  list.each([39, 31], fn(guid) {
    let refused =
      played
      |> desk.forget
      |> desk.does(ann, asked.TradeItemAdd(TradeItemAdd(guid)))
    assert desk.both(refused) == #([Result(14, 0)], [])
    assert set.size(desk.offered(refused, ann)) == 8
  })
}

/// The client cancels its open trade when a check of the invite fails (`0x1403ada10`), so one
/// that goes on is refused each offer and commit. 8.5 m is past 6.0 m and the two hit circles.
pub fn an_offer_or_a_commit_that_an_invite_would_be_refused_for_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let states: List(#(String, fn(Person) -> Person)) = [
    #("too far", fn(person) {
      Person(..person, place: place_support.east_of_live(8.5))
    }),
    #("dead", fn(person) { Person(..person, dead: True) }),
    #("fighting", fn(person) { Person(..person, in_combat: True) }),
    #("riding", fn(person) { Person(..person, riding: True) }),
  ]
  let asks = [
    #(asked.TradeItemAdd(TradeItemAdd(21)), Result(14, 0)),
    #(asked.TradeMoneySet(TradeMoneySet(5)), Result(14, 0)),
    #(asked.TradeCommit(TradeCommit), Result(9, 0)),
  ]
  list.each(states, fn(state) {
    let #(name, change) = state
    let played = desk.opened() |> desk.with_person(number: bo, change:)
    list.each(asks, fn(ask) {
      assert desk.both(desk.does(played, bo, ask.0)) == #([], [ask.1]) as name
    })
  })
}

pub fn an_offer_above_the_purse_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let above =
    desk.opened() |> desk.does(ann, asked.TradeMoneySet(TradeMoneySet(1001)))
  assert desk.both(above) == #([Result(14, 0)], [])
  let whole =
    above
    |> desk.forget
    |> desk.does(ann, asked.TradeMoneySet(TradeMoneySet(1000)))
  assert desk.both(whole) == #([Money(101, 1000)], [Money(101, 1000)])
}

pub fn any_change_takes_back_both_commits_before_it_is_shown_test() -> Nil {
  use <- owned_test.run(10_000)
  // Ann committed, then Bo changes its offer.
  let committed =
    offered() |> desk.does(ann, asked.TradeCommit(TradeCommit)) |> desk.forget
  let changed =
    committed |> desk.does(bo, asked.TradeMoneySet(TradeMoneySet(5)))
  assert desk.both(changed)
    == #([Result(7, 0), Money(102, 5)], [Result(7, 0), Money(102, 5)])
  // Bo committed, then Ann takes its item back.
  let committed =
    offered() |> desk.does(bo, asked.TradeCommit(TradeCommit)) |> desk.forget
  let changed =
    committed |> desk.does(ann, asked.TradeItemRemove(TradeItemRemove(11)))
  assert desk.both(changed)
    == #([Result(9, 0), Removed(11)], [Result(9, 0), Removed(11)])
  assert desk.offered(changed, ann) == set.new()
  // Neither commit stands: a commit now is the first of the two.
  let again =
    changed
    |> desk.after(ms: 1000)
    |> desk.does(ann, asked.TradeItemAdd(TradeItemAdd(11)))
    |> desk.after(ms: 1000)
    |> desk.forget
    |> desk.does(ann, asked.TradeCommit(TradeCommit))
  assert desk.both(again) == #([Result(6, 0)], [Result(6, 0)])
  assert desk.store_ask(again, ann) == Error(Nil)
  // Taking back an item that is not offered changes nothing.
  let nothing =
    again
    |> desk.forget
    |> desk.does(ann, asked.TradeItemRemove(TradeItemRemove(12)))
  assert desk.both(nothing) == #([Result(15, 0)], [])
}

pub fn a_second_commit_from_one_side_takes_its_commit_back_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([#(ann, 6, 7), #(bo, 8, 9)], fn(row) {
    let #(number, committed, taken_back) = row
    let once = offered() |> desk.does(number, asked.TradeCommit(TradeCommit))
    assert desk.both(once) == #([Result(committed, 0)], [Result(committed, 0)])
    let twice =
      once |> desk.forget |> desk.does(number, asked.TradeCommit(TradeCommit))
    assert desk.both(twice)
      == #([Result(taken_back, 0)], [Result(taken_back, 0)])
  })
}

pub fn a_commit_right_after_the_partners_change_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let changed =
    offered()
    |> desk.does(bo, asked.TradeMoneySet(TradeMoneySet(5)))
    |> desk.forget
  // Ann's client is told its own commit does not stand, and nobody else is told anything.
  let early =
    changed
    |> desk.after(ms: 999)
    |> desk.does(ann, asked.TradeCommit(TradeCommit))
  assert desk.both(early) == #([Result(7, 0)], [])
  let in_time =
    early
    |> desk.after(ms: 1)
    |> desk.forget
    |> desk.does(ann, asked.TradeCommit(TradeCommit))
  assert desk.both(in_time) == #([Result(6, 0)], [Result(6, 0)])
  // The side that made the change may commit at once.
  let own = changed |> desk.does(bo, asked.TradeCommit(TradeCommit))
  assert desk.both(own) == #([Result(8, 0)], [Result(8, 0)])
}

pub fn the_windows_cancel_sequence_never_commits_test() -> Nil {
  use <- owned_test.run(10_000)
  // The window's cancel sends the money as 0, then the commit message, then the cancel. The
  // changed offer may reach Ann's connection before the commit message or after all three.
  let committed =
    offered() |> desk.does(ann, asked.TradeCommit(TradeCommit)) |> desk.forget
  let at_once =
    committed
    |> desk.ask(number: ann, asked: asked.TradeMoneySet(TradeMoneySet(0)))
    |> desk.ask(number: ann, asked: asked.TradeCommit(TradeCommit))
    |> desk.ask(number: ann, asked: asked.TradeCancel(TradeCancel))
    |> desk.deliver
  let in_turn =
    committed
    |> desk.does(ann, asked.TradeMoneySet(TradeMoneySet(0)))
    |> desk.does(ann, asked.TradeCommit(TradeCommit))
    |> desk.does(ann, asked.TradeCancel(TradeCancel))
  list.each([at_once, in_turn], fn(played) {
    assert desk.both(played)
      == #([Result(7, 0), Money(101, 0), Result(7, 0), Result(2, 1)], [
        Result(7, 0),
        Money(101, 0),
        Result(2, 1),
      ])
  })
}

pub fn a_commit_on_an_offer_that_changed_since_is_not_taken_test() -> Nil {
  use <- owned_test.run(10_000)
  // Ann commits before the change Bo made has reached it.
  let played =
    offered()
    |> desk.ask(number: bo, asked: asked.TradeMoneySet(TradeMoneySet(5)))
    |> desk.ask(number: ann, asked: asked.TradeCommit(TradeCommit))
    |> desk.deliver
  assert desk.both(played) == #([Money(102, 5), Result(7, 0)], [Money(102, 5)])
  // Bo's commit is then the only one.
  let bos =
    played |> desk.forget |> desk.does(bo, asked.TradeCommit(TradeCommit))
  assert desk.both(bos) == #([Result(8, 0)], [Result(8, 0)])
}

pub fn an_empty_trade_is_not_swapped_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([ann, bo], fn(number) {
    let played =
      desk.opened() |> desk.does(number, asked.TradeCommit(TradeCommit))
    assert desk.both(played) == #([Result(10, 0)], [Result(10, 0)])
    assert desk.timer_lengths(played) == []
  })
  // Neither side is left committed.
  let played =
    desk.opened()
    |> desk.does(ann, asked.TradeCommit(TradeCommit))
    |> desk.does(bo, asked.TradeCommit(TradeCommit))
  assert desk.both(played)
    == #([Result(10, 0), Result(10, 0)], [Result(10, 0), Result(10, 0)])
  assert desk.replies(played, ann) == []
  assert desk.store_ask(played, ann) == Error(Nil)
}

pub fn an_offered_stack_that_changes_is_withdrawn_from_both_sides_test() -> Nil {
  use <- owned_test.run(10_000)
  let committed =
    offered()
    |> desk.does(ann, asked.TradeMoneySet(TradeMoneySet(500)))
    |> desk.after(ms: 1000)
    |> desk.does(bo, asked.TradeCommit(TradeCommit))
    |> desk.forget
  let changes = fn(items, credits) {
    committed
    |> desk.changes(number: ann, change: fn(person) {
      Person(..person, items:, credits:)
    })
    |> desk.deliver
  }
  let items = desk.person(committed, number: ann).items
  // The offered stack loses one, and the offered stack goes.
  let fewer =
    with_stack(committed, ann, 11, fn(item) {
      HeldItem(..item, stack_count: item.stack_count + 1)
    })
  let gone = list.filter(items, fn(item) { item.item_guid != 11 })
  list.each([fewer, gone], fn(now) {
    let played = changes(now, 1000)
    assert desk.both(played)
      == #([Result(9, 0), Removed(11)], [Result(9, 0), Removed(11)])
    assert desk.offered(played, ann) == set.new()
  })
  // The purse falls below the credits offered, which become 0.
  let spent = changes(items, 499)
  assert desk.both(spent)
    == #([Result(9, 0), Money(101, 0)], [Result(9, 0), Money(101, 0)])
  // A stack that is not offered, and a purse that still holds the offer, change nothing.
  let other =
    with_stack(committed, ann, 12, fn(item) { HeldItem(..item, stack_count: 3) })
  assert desk.both(changes(other, 500)) == #([], [])
}

pub fn an_invite_between_factions_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let played =
    desk.desk()
    |> desk.with_person(number: bo, change: fn(person) {
      Person(..person, faction_id: 167)
    })
    |> desk.does(ann, asked.TradeInvite(TradeInvite(desk.unit_id(bo))))
  assert desk.both(played) == #([Result(17, 1)], [])
  // Of one faction, the same invite is shown.
  let shown =
    desk.desk()
    |> desk.does(ann, asked.TradeInvite(TradeInvite(desk.unit_id(bo))))
  assert desk.both(shown) == #([], [desk.Shown(101)])
}
