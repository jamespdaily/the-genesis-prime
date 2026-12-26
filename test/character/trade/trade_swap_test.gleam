//// The swap of an open trade both sides committed, against the trades service's rule with no
//// process (`support/trade_desk_support`): what the service answers each waiting connection,
//// the store ask the inviter's connection makes, what each client is written and what each
//// character then holds. Ann invited Bo. Expected values come from these places.
//// - `P2PTrading.P2PTradeResultCode`: 2 PlayerCanceled, 6 to 9 the commits and their taking
////   back, 11 FinishedSuccess, 13 DbFailed, and the end flag (`opcode.0x196`). [client]
//// - `Item.CodeEnumItemUpdateReason` 23 Trade, on 0x148 and 0x111; item error 27, no room
////   (0x56A); the bags hold 16 slots with no bag worn (`opcode.0x182`); a character holds
////   entitlement 14, so credits have no cap below 9,223,372,036,854,775,807 (`0x1403b59f0`).
////   [client]
//// - The server's own design: a swap is asked of the store once, by the inviter's connection,
////   while the invited player's waits; no answer ends a connection (reason 8). [repo]

import genesis_prime/character/item/currency
import genesis_prime/data/message/trade_asked as asked
import genesis_prime/data/message/trade_cancel.{TradeCancel}
import genesis_prime/data/message/trade_commit.{TradeCommit}
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/message/trade_money_set.{TradeMoneySet}
import genesis_prime/platform/store/store.{GivenStack, HeldItem}
import genesis_prime/platform/trades/trades_rule.{
  NotSwapped, SwapNotSaved, SwapSaved, SwapUnknown, Swapped, Unknown,
}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/trade_desk_support.{
  type Desk, Came, Gained, Gone, Person, Purse, Refused, Result, StoreAsk,
} as desk
import support/worn_item_support
import tools/owned_test

const ann = desk.ann

const bo = desk.bo

/// Ann offers its stack 11 and 100 credits and Bo its stack 21, with the time for a commit
/// after it passed.
fn offered() -> Desk {
  desk.opened()
  |> desk.does(ann, asked.TradeItemAdd(TradeItemAdd(11)))
  |> desk.does(ann, asked.TradeMoneySet(TradeMoneySet(100)))
  |> desk.does(bo, asked.TradeItemAdd(TradeItemAdd(21)))
  |> desk.after(ms: 1000)
  |> desk.forget
}

/// Both commit: the `Settle` of each is delivered, and whatever follows it.
fn committed(played: Desk) -> Desk {
  played
  |> desk.does(ann, asked.TradeCommit(TradeCommit))
  |> desk.does(bo, asked.TradeCommit(TradeCommit))
}

/// The messages of both commits delivered but those for `held`, whose `Settle` waits.
fn committed_except(played: Desk, held: Int) -> Desk {
  played
  |> desk.does(ann, asked.TradeCommit(TradeCommit))
  |> desk.ask(number: bo, asked: asked.TradeCommit(TradeCommit))
  |> desk.deliver_except(held:)
}

/// The inventory index each offered guid goes to.
fn moves(gives: List(store.GivenStack)) -> List(#(Int, Int)) {
  list.map(gives, fn(given) { #(given.item.item_guid, given.to_index) })
}

fn guids(played: Desk, number: Int) -> set.Set(Int) {
  desk.person(played, number:).items
  |> list.map(fn(item) { item.item_guid })
  |> set.from_list
}

const commits_and_their_end = [
  Result(6, 0),
  Result(8, 0),
  Result(7, 0),
  Result(9, 0),
]

pub fn a_ready_that_differs_from_the_shown_offer_is_not_swapped_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = desk.person(offered(), number: ann).items
  let of_eleven = fn(change) {
    list.map(items, fn(item: store.HeldItem) {
      case item.item_guid {
        11 -> change(item)
        _ -> item
      }
    })
  }
  // What Ann's or Bo's connection holds when it is asked, with no word to its trade.
  let cases = [
    #("a stack with another count", ann, fn(person: desk.Person) {
      Person(
        ..person,
        items: of_eleven(fn(item) { HeldItem(..item, stack_count: 2) }),
      )
    }),
    #("a stack with other words", ann, fn(person: desk.Person) {
      Person(
        ..person,
        items: of_eleven(fn(item) {
          HeldItem(..item, words: store.ItemWords(..item.words, item_flags: 8))
        }),
      )
    }),
    #("a stack no longer held", ann, fn(person: desk.Person) {
      Person(
        ..person,
        items: list.filter(person.items, fn(item) { item.item_guid != 11 }),
      )
    }),
    #("fewer credits than offered", ann, fn(person: desk.Person) {
      Person(..person, credits: 99)
    }),
    #(
      "a purse the credits would take past its cap",
      bo,
      fn(person: desk.Person) {
        Person(..person, credits: currency.no_cap - 99)
      },
    ),
  ]
  list.each(cases, fn(row) {
    let #(what, number, change) = row
    let played =
      offered()
      |> desk.does(ann, asked.TradeCommit(TradeCommit))
      |> desk.with_person(number:, change:)
      |> desk.does(bo, asked.TradeCommit(TradeCommit))
    assert desk.both(played) == #(commits_and_their_end, commits_and_their_end)
      as what
    assert desk.replies(played, ann) == [NotSwapped] as what
    assert desk.replies(played, bo) == [NotSwapped] as what
    assert desk.store_ask(played, ann) == Error(Nil) as what
    // The trade is open with both offers. A stack counts as offered while it is held as it was
    // offered, so Ann holds hers so again.
    let held_again =
      desk.with_person(played, number: ann, change: fn(person) {
        Person(..person, items:)
      })
    assert desk.offered(held_again, ann) == set.from_list([11]) as what
    assert desk.timer_lengths(played) == [] as what
  })
  // As shown, with the purse at its cap to the credit: the store is asked.
  let played =
    offered()
    |> desk.with_person(number: bo, change: fn(person) {
      Person(..person, credits: currency.no_cap - 100)
    })
    |> committed
  let assert Ok(StoreAsk(swap:, ..)) = desk.store_ask(played, ann)
  assert swap.inviter.credits_given == 100
  assert swap.invited.most_credits == 9_223_372_036_854_775_807
    as "the client's number for a currency with no cap (`0x1403b59f0`)"
  // Each stack goes to the lowest slot the other side has free, its own offered one among
  // them.
  assert moves(swap.inviter.gives) == [#(11, 0)]
  assert moves(swap.invited.gives) == [#(21, 0)]
  assert swap.inviter.gives
    == [
      GivenStack(
        item: worn_item_support.held(
          item2_id: desk.stacking,
          item_guid: 11,
          location: 1,
          bag_index: 0,
        ),
        to_index: 0,
      ),
    ]
}

/// Bo with its 16 slots full, the stacks past its two of the desk having the guids 23 to 36.
fn with_full_bags(played: Desk) -> Desk {
  desk.with_person(played, number: bo, change: fn(person) {
    let more =
      list.map(
        [23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36],
        fn(guid) {
          worn_item_support.held(
            item2_id: desk.tradable,
            item_guid: guid,
            location: 1,
            bag_index: guid - 21,
          )
        },
      )
    Person(..person, items: list.append(person.items, more))
  })
}

pub fn a_swap_that_does_not_fit_leaves_the_trade_open_test() -> Nil {
  use <- owned_test.run(10_000)
  let full =
    desk.opened()
    |> with_full_bags
    |> desk.does(ann, asked.TradeItemAdd(TradeItemAdd(11)))
    |> desk.after(ms: 1000)
    |> desk.forget
    |> committed
  assert desk.replies(full, ann) == [NotSwapped]
  assert desk.replies(full, bo) == [NotSwapped]
  assert desk.written(full, ann) == commits_and_their_end
  let assert [Refused(_, 27)] =
    list.filter(desk.written(full, bo), fn(frame) {
      !list.contains(commits_and_their_end, frame)
    })
  // The trade is open, and takes another offer.
  let again =
    full |> desk.forget |> desk.does(bo, asked.TradeItemAdd(TradeItemAdd(21)))
  let assert [desk.Added(item_guid: 21, ..)] = desk.written(again, ann)
  // Item for item, full bags have room: the slot of the stack given is free.
  let swapped = again |> desk.after(ms: 1000) |> committed
  let assert Ok(StoreAsk(swap:, ..)) = desk.store_ask(swapped, ann)
  assert moves(swap.inviter.gives) == [#(11, 0)]
}

pub fn an_uncertain_swap_is_never_asked_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let played =
    offered()
    |> committed
    |> desk.forget
    |> desk.store_answers(number: ann, outcome: SwapUnknown)
    |> desk.deliver
    |> desk.time_passes
    |> desk.deliver
  assert desk.gone(played, ann)
  assert desk.gone(played, bo)
  assert desk.replies(played, bo) == [Unknown]
  assert desk.store_ask(played, ann) == Error(Nil)
  assert desk.store_ask(played, bo) == Error(Nil)
  // The inviter whose connection ends with its store ask out is just as uncertain.
  let lost =
    offered()
    |> committed
    |> desk.connection_ends(number: ann)
    |> desk.deliver
  assert desk.replies(lost, bo) == [Unknown]
  assert desk.gone(lost, bo)
  assert desk.store_ask(lost, bo) == Error(Nil)
  // A store that changed nothing ends the trade for both, and neither connection.
  let refused =
    offered()
    |> committed
    |> desk.forget
    |> desk.store_answers(number: ann, outcome: SwapNotSaved)
    |> desk.deliver
  assert desk.both(refused) == #([Result(13, 1)], [Result(13, 1)])
  assert !desk.gone(refused, ann) && !desk.gone(refused, bo)
}

pub fn the_store_ask_ends_before_the_invited_sides_wait_test() -> Nil {
  use <- owned_test.run(10_000)
  // Bo asks at once and waits 5,000 ms; Ann's ask reaches the service later. The store ask
  // ends 1,000 ms before Bo stops waiting, and is not made with less than 1,000 ms to run.
  list.each([#(3000, True), #(3001, False)], fn(row) {
    let #(later_ms, asked) = row
    let played =
      offered()
      |> committed_except(ann)
      |> desk.after(ms: later_ms)
      |> desk.deliver
    case asked, desk.store_ask(played, ann) {
      True, Ok(StoreAsk(by_ms:, ..)) -> {
        let waits_until = 1000 + 5000
        assert by_ms == waits_until - 1000
      }
      False, Error(Nil) -> {
        assert desk.replies(played, ann) == [NotSwapped]
        assert desk.replies(played, bo) == [NotSwapped]
      }
      _, _ -> panic as "the store is asked only with the time it needs"
    }
  })
}

pub fn every_ending_answers_each_waiting_connection_once_test() -> Nil {
  use <- owned_test.run(20_000)
  // Before `Go` only Ann has asked, since Bo's `Settle` waits. What ends the attempt reaches
  // the service first; a `Settle` still waiting for Bo then makes its ask, which is answered
  // too.
  let waiting = fn() { offered() |> committed_except(bo) }
  let before_go = [
    #("the settle time", waiting() |> desk.time_passes, [NotSwapped]),
    #(
      "a cancel",
      waiting()
        |> desk.ask(number: bo, asked: asked.TradeCancel(TradeCancel))
        |> desk.deliver_except(held: bo),
      [NotSwapped],
    ),
    #(
      "a leave",
      waiting()
        |> desk.leaves_world(number: bo)
        |> desk.deliver_except(held: bo),
      [],
    ),
    #(
      "the other connection ends",
      waiting()
        |> desk.connection_ends(number: bo)
        |> desk.deliver_except(held: bo),
      [],
    ),
    #(
      "the waiting connection ends",
      waiting()
        |> desk.connection_ends(number: ann)
        |> desk.deliver_except(held: bo),
      [NotSwapped],
    ),
  ]
  list.each(before_go, fn(row) {
    let #(what, ended, bos) = row
    let played = ended |> desk.deliver |> desk.time_passes |> desk.deliver
    assert desk.replies(played, ann) == [NotSwapped] as what
    assert desk.replies(played, bo) == bos as what
    assert desk.timer_lengths(played) == [] as what
    assert !desk.asking(played, ann) && !desk.asking(played, bo) as what
  })
  // After `Go` only Bo waits, and Ann's one answer was the `Go`.
  let go = fn() { offered() |> committed }
  let stored = fn(outcome) { go() |> desk.store_answers(number: ann, outcome:) }
  let after_go = [
    #(
      "the inviter's connection ends",
      go() |> desk.connection_ends(number: ann),
    ),
    #("the store does not answer", stored(SwapUnknown)),
    #("the store changes nothing", stored(SwapNotSaved)),
    #("the store swaps", stored(SwapSaved)),
    #("the invited connection ends", go() |> desk.connection_ends(number: bo)),
  ]
  list.each(after_go, fn(row) {
    let #(what, ended) = row
    let played = ended |> desk.deliver |> desk.time_passes |> desk.deliver
    let assert [trades_rule.Go(..)] = desk.replies(played, ann) as what
    case what, desk.replies(played, bo) {
      "the inviter's connection ends", [Unknown]
      | "the store does not answer", [Unknown]
      | "the store changes nothing", [NotSwapped]
      | "the store swaps", [Swapped(_)]
      | "the invited connection ends", [_]
      -> Nil
      _, _ -> panic as what
    }
    assert !desk.asking(played, bo) as what
  })
  // The swap the store makes after the invited player's connection ended reaches the inviter.
  let played =
    go()
    |> desk.connection_ends(number: bo)
    |> desk.deliver
    |> desk.forget
    |> desk.store_answers(number: ann, outcome: SwapSaved)
    |> desk.deliver
  assert list.length(desk.replies(played, bo)) == 1
  assert list.contains(desk.written(played, ann), Result(11, 1))
}

pub fn every_ending_frees_the_offered_items_test() -> Nil {
  use <- owned_test.run(20_000)
  let cases = [
    #("Ann cancels", fn(played) {
      desk.does(played, ann, asked.TradeCancel(TradeCancel))
    }),
    #("Bo cancels", fn(played) {
      desk.does(played, bo, asked.TradeCancel(TradeCancel))
    }),
    #("Ann leaves the world", fn(played) {
      desk.leaves_world(played, number: ann) |> desk.deliver
    }),
    #("Bo leaves the world", fn(played) {
      desk.leaves_world(played, number: bo) |> desk.deliver
    }),
    #("Bo's connection ends", fn(played) {
      desk.connection_ends(played, number: bo) |> desk.deliver
    }),
    #("the service restarts", fn(played) {
      desk.service_restarts(played) |> desk.deliver
    }),
    #("the store changes nothing", fn(played) {
      played
      |> committed
      |> desk.store_answers(number: ann, outcome: SwapNotSaved)
      |> desk.deliver
    }),
    #("the store swaps", fn(played) {
      played
      |> committed
      |> desk.store_answers(number: ann, outcome: SwapSaved)
      |> desk.deliver
    }),
  ]
  list.each(cases, fn(row) {
    let #(what, ending) = row
    let played = offered()
    assert desk.offered(played, ann) == set.from_list([11]) as what
    assert desk.offered(ending(played), ann) == set.new() as what
  })
  // The swap the store made: what each client is written, in order, and what each then holds.
  let swapped =
    offered()
    |> committed
    |> desk.forget
    |> desk.store_answers(number: ann, outcome: SwapSaved)
    |> desk.deliver
  assert desk.both(swapped)
    == #([Gone(11, 23), Came(21, 23), Purse(900), Result(11, 1)], [
      Gone(21, 23),
      Came(11, 23),
      Purse(1100),
      Gained(100),
      Result(11, 1),
    ])
  assert guids(swapped, ann) == set.from_list([12, 21])
  assert guids(swapped, bo) == set.from_list([11, 22])
  assert desk.person(swapped, number: ann).credits == 900
  assert desk.person(swapped, number: bo).credits == 1100
}

/// The connection that gets a stack holds it with no refund, as the store does.
pub fn a_stack_got_in_a_swap_has_no_refund_for_its_new_holder_test() -> Nil {
  use <- owned_test.run(10_000)
  let refund =
    store.Refund(until_unix_ms: 9_000_000, unit_price: 67, currency_type_id: 1)
  let held = fn(played, number, guid) {
    list.find(desk.person(played, number:).items, fn(item) {
      item.item_guid == guid
    })
  }
  let open =
    desk.opened()
    |> desk.with_person(number: ann, change: fn(person) {
      Person(
        ..person,
        items: list.map(person.items, fn(item) {
          HeldItem(
            ..item,
            words: store.ItemWords(..item.words, refund: Some(refund)),
          )
        }),
      )
    })
    |> desk.does(ann, asked.TradeItemAdd(TradeItemAdd(11)))
    |> desk.after(ms: 1000)
  let assert Ok(before) = held(open, ann, 11)
  assert before.words.refund == Some(refund)
  let swapped =
    committed(open)
    |> desk.store_answers(number: ann, outcome: SwapSaved)
    |> desk.deliver
  let assert Ok(got) = held(swapped, bo, 11)
  assert got.words.refund == None
}
