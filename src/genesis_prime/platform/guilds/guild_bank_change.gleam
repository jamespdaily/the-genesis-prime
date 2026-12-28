//// What an item move on a guild's bank writes, or why it is refused, and what the move tells
//// the asker's bag and the tabs' readers. `guild_change.decide` runs it on the facts the store
//// reads under the guild's row lock.
////
//// A rank's rights word holds six bits a tab (`0x140699e60`): bits 0 to 2 the index of the
//// daily withdraw limit, bit 3 visible and bit 4 deposit. Index 0 allows no withdrawal and
//// index 7 has no limit (`GuildBank.lua`). Bit 5, the authenticator, is never asked for (a
//// stated gap). That one withdrawal counts one, whatever its count, and that a move inside the
//// bank counts none and is not logged, are a server choice.
////
//// A move onto a taken slot: the same item with room joins and what does not fit stays; another
//// item swaps when both are in the bank, the move is of a whole stack and the client saw that
//// item there (`opcode.0x471`), and is refused between bag and bank (a stated gap).

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/platform/market/order_book
import genesis_prime/platform/store/store.{
  type BagChange, type BankItemLimits, type BankItemMove, type BankNews,
  type BankPlace, type HeldItem, BagCounted, BagGone, BagGot, BankAdded,
  BankCounted, BankPlace, BankRemoved, HeldItem,
}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The bits of one tab's rights in a rank's word.
const tab_bits = 6

const limit_mask = 7

const visible_bit = 8

const deposit_bit = 16

/// The limit index that has no limit.
const no_limit_index = 7

pub type Write {
  /// `count` of the bag stack `bag` goes into the bank.
  PutIn(bag: HeldItem, count: Int, into: Into)
  /// `count` of the bank stack `bank` goes into the bag slot `bag_index`, on the stack `onto`.
  TakeOut(bank: HeldItem, count: Int, bag_index: Int, onto: Option(HeldItem))
  /// `count` of the bank stack `bank` goes to another slot of the bank.
  Within(bank: HeldItem, count: Int, into: Into)
  /// The two whole stacks of the bank trade their slots.
  Swap(bank: HeldItem, other: HeldItem)
}

/// What the bank slot a move aims at holds.
pub type Into {
  Free(place: BankPlace)
  /// The same item with room, which takes the count.
  Joins(stack: HeldItem)
}

/// What a write makes of the asker's bag and of the bank.
pub type Effects {
  Effects(bag: List(BagChange), bank: List(BankNews))
}

/// Whether the rights word lets its rank see the tab `tab`.
pub fn visible(rights rights: Int, tab tab: Int) -> Bool {
  int.bitwise_and(tab_rights(rights, tab), visible_bit) != 0
}

fn tab_rights(rights: Int, tab: Int) -> Int {
  int.bitwise_shift_right(rights, tab * tab_bits)
}

fn limit_index(rights: Int, tab: Int) -> Int {
  int.bitwise_and(tab_rights(rights, tab), limit_mask)
}

fn may_deposit(rights: Int, tab: Int) -> Bool {
  int.bitwise_and(tab_rights(rights, tab), deposit_bit) != 0
}

/// The line of a tab's log a write leaves: the tab, the way, the item and how many.
pub type Line {
  Line(tab: Int, kind: store.BankMove, item2_id: Item2Id, count: Int)
}

/// The line a write leaves in a tab's log; a move inside the bank leaves none.
pub fn logged(write write: Write) -> Result(Line, Nil) {
  case write {
    PutIn(bag:, count:, into:) -> {
      let tab = case into {
        Free(place) -> place.tab
        Joins(stack) -> tab_of(stack)
      }
      Ok(Line(tab:, kind: store.PutIn, item2_id: bag.item2_id, count:))
    }
    TakeOut(bank:, count:, ..) ->
      Ok(Line(
        tab: tab_of(bank),
        kind: store.TakenOut,
        item2_id: bank.item2_id,
        count:,
      ))
    Within(..) | Swap(..) -> Error(Nil)
  }
}

/// The slot of the bank an item lies in.
pub fn place_of(item item: HeldItem) -> BankPlace {
  BankPlace(tab: tab_of(item), slot: item.bag_index)
}

/// The bank slot a message's location and slot name, among the tabs `tabs` the guild has, each
/// of `slots` slots.
pub fn place(
  location location: Int,
  slot slot: Int,
  tabs tabs: List(Int),
  slots slots: Int,
) -> Result(BankPlace, GuildResult) {
  let tab = store.tab_of_location(location)
  use <- bool.guard(!list.contains(tabs, tab), Error(guild_result.NotABankTab))
  use <- bool.guard(
    slot < 0 || slot >= slots,
    Error(guild_result.UnableToProcess),
  )
  Ok(BankPlace(tab:, slot:))
}

/// The slots of the bank a move names: those whose content the move turns on.
pub fn places_of(move move: BankItemMove) -> List(BankPlace) {
  case move {
    store.FromBag(to:, ..) -> [to]
    store.ToBag(from:, ..) -> [from]
    store.WithinBank(from:, to:, ..) -> [from, to]
  }
}

/// The tabs of the slots a move names.
pub fn tabs_of(move move: BankItemMove) -> List(Int) {
  places_of(move) |> list.map(fn(place) { place.tab }) |> list.unique
}

/// What the move writes, else the result its asker is told. `rights` is the asker's rank's
/// word, `tabs` the tabs the guild has, `taken` the withdrawals of the asker from each tab
/// today and `items` what the slots the move names hold.
pub fn decide(
  rights rights: Int,
  tabs tabs: List(Int),
  taken taken: List(Int),
  items items: List(HeldItem),
  move move: BankItemMove,
  limits limits: BankItemLimits,
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    !list.all(tabs_of(move), list.contains(tabs, _)),
    Error(guild_result.NotABankTab),
  )
  use <- bool.guard(
    !list.all(tabs_of(move), visible(rights, _)),
    Error(guild_result.BankTabNotVisible),
  )
  case move {
    store.FromBag(held:, count:, to:) ->
      put_in(rights, items, held:, count:, to:, stack: limits.stack)
    store.ToBag(item_guid:, from:, count:, bag_index:, onto:) -> {
      use bank <- result.try(item_at(items, item_guid, from))
      use count <- result.try(part_of(bank, count))
      use <- withdrawal(rights, taken, limits, from.tab)
      take_out(bank, count:, bag_index:, onto:, stack: limits.stack)
    }
    store.WithinBank(item_guid:, from:, to:, count:, onto_guid:) -> {
      use bank <- result.try(item_at(items, item_guid, from))
      use count <- result.try(part_of(bank, count))
      use <- bool.guard(from == to, Error(guild_result.UnableToProcess))
      use <- moves_within(rights, from.tab, to.tab)
      use write <- result.try(within(
        items,
        bank,
        count:,
        to:,
        onto_guid:,
        stack: limits.stack,
      ))
      case write {
        // A swap also takes the other item to the tab this one leaves.
        Swap(..) -> moves_within(rights, to.tab, from.tab, fn() { Ok(write) })
        PutIn(..) | TakeOut(..) | Within(..) -> Ok(write)
      }
    }
  }
}

/// The item `guid` in the slot the move names.
fn item_at(
  items: List(HeldItem),
  guid: Int,
  place: BankPlace,
) -> Result(HeldItem, GuildResult) {
  list.find(items, fn(item) { item.item_guid == guid && at(item, place) })
  |> result.replace_error(guild_result.BankItemMoved)
}

fn at(item: HeldItem, place: BankPlace) -> Bool {
  item.location == store.bank_location(place.tab)
  && item.bag_index == place.slot
}

/// The count a move is of: 0 is the whole stack, and more than it holds says it has changed.
fn part_of(item: HeldItem, count: Int) -> Result(Int, GuildResult) {
  case count {
    0 -> Ok(item.stack_count)
    _ if count > 0 && count <= item.stack_count -> Ok(count)
    _ -> Error(guild_result.BankItemMoved)
  }
}

/// A withdrawal from the tab, which the rank may make `limits.daily` times a day.
fn withdrawal(
  rights: Int,
  taken: List(Int),
  limits: BankItemLimits,
  tab: Int,
  then: fn() -> Result(Write, GuildResult),
) -> Result(Write, GuildResult) {
  case limit_index(rights, tab) {
    0 -> Error(guild_result.BankTabCannotWithdraw)
    index if index == no_limit_index -> then()
    index -> {
      let allowed =
        limits.daily |> list.drop(index - 1) |> list.first |> result.unwrap(0)
      let made = taken |> list.drop(tab) |> list.first |> result.unwrap(0)
      case made < allowed {
        True -> then()
        False -> Error(guild_result.BankTabWithdrawsExceeded)
      }
    }
  }
}

/// Inside one tab the rank needs the deposit right or a limit above 0; across tabs it needs
/// deposit on the target and a limit on the source.
fn moves_within(
  rights: Int,
  from: Int,
  to: Int,
  then: fn() -> Result(Write, GuildResult),
) -> Result(Write, GuildResult) {
  let withdraws = limit_index(rights, from) != 0
  let deposits = may_deposit(rights, to)
  case from == to {
    True if deposits || withdraws -> then()
    True -> Error(guild_result.BankTabDoesNotAcceptDeposits)
    False if !deposits -> Error(guild_result.BankTabDoesNotAcceptDeposits)
    False if !withdraws -> Error(guild_result.BankTabCannotWithdraw)
    False -> then()
  }
}

/// How many of `count` the stack takes on: `None` when it holds another item or is full.
fn joining(
  stack: HeldItem,
  item: HeldItem,
  count: Int,
  limit: Int,
) -> Option(Int) {
  let room = limit - stack.stack_count
  case stack.item2_id == item.item2_id && room > 0 {
    True -> Some(int.min(room, count))
    False -> None
  }
}

fn occupant(items: List(HeldItem), place: BankPlace) -> Option(HeldItem) {
  list.find(items, at(_, place)) |> option.from_result
}

fn put_in(
  rights: Int,
  items: List(HeldItem),
  held held: HeldItem,
  count count: Int,
  to to: BankPlace,
  stack stack: Int,
) -> Result(Write, GuildResult) {
  use <- bool.guard(
    !may_deposit(rights, to.tab),
    Error(guild_result.BankTabDoesNotAcceptDeposits),
  )
  use count <- result.try(part_of(held, count))
  case occupant(items, to) {
    None -> Ok(PutIn(bag: held, count:, into: Free(to)))
    Some(there) ->
      case joining(there, held, count, stack) {
        Some(count) -> Ok(PutIn(bag: held, count:, into: Joins(there)))
        None -> Error(guild_result.CannotDepositBankItem)
      }
  }
}

fn take_out(
  bank: HeldItem,
  count count: Int,
  bag_index bag_index: Int,
  onto onto: Option(HeldItem),
  stack stack: Int,
) -> Result(Write, GuildResult) {
  case onto {
    None -> Ok(TakeOut(bank:, count:, bag_index:, onto: None))
    Some(there) ->
      case joining(there, bank, count, stack) {
        Some(count) -> Ok(TakeOut(bank:, count:, bag_index:, onto:))
        None -> Error(guild_result.CannotWithdrawBankItem)
      }
  }
}

fn within(
  items: List(HeldItem),
  bank: HeldItem,
  count count: Int,
  to to: BankPlace,
  onto_guid onto_guid: Option(Int),
  stack stack: Int,
) -> Result(Write, GuildResult) {
  case occupant(items, to) {
    None -> Ok(Within(bank:, count:, into: Free(to)))
    Some(there) -> {
      let seen = onto_guid == Some(there.item_guid)
      case joining(there, bank, count, stack) {
        Some(count) -> Ok(Within(bank:, count:, into: Joins(there)))
        None if seen && count == bank.stack_count ->
          Ok(Swap(bank:, other: there))
        None -> Error(guild_result.CannotDepositBankItem)
      }
    }
  }
}

/// The stack as it lies in the slot of a tab.
fn in_bank(item: HeldItem, place: BankPlace) -> HeldItem {
  HeldItem(
    ..item,
    location: store.bank_location(place.tab),
    bag_index: place.slot,
  )
}

/// The tab, counted from 0, of an item in the bank.
pub fn tab_of(item item: HeldItem) -> Int {
  store.tab_of_location(item.location)
}

/// A part of a stack as a stack of its own under `guid`: the words that follow a guid, its
/// crafting and its runes, stay with the stack it is taken from. Only a stack of one has them.
fn part(item: HeldItem, guid: Int, count: Int) -> HeldItem {
  HeldItem(
    ..item,
    item_guid: guid,
    stack_count: count,
    words: store.ItemWords(..item.words, crafted: None, runes: None),
  )
}

/// The stack `item` as the bank holds it after it leaves a bag: a refund is not kept, which bit
/// 3 of its flags says.
pub fn deposited(item item: HeldItem) -> HeldItem {
  let words = item.words
  HeldItem(
    ..item,
    words: store.ItemWords(
      ..words,
      item_flags: int.bitwise_or(words.item_flags, store.no_refund_bit),
      refund: None,
      expires_at_unix_ms: None,
    ),
  )
}

/// What is left of `stack` in the bag after `count` leaves it.
fn bag_lowered(stack: HeldItem, count: Int) -> BagChange {
  case stack.stack_count - count {
    0 -> BagGone(stack.item_guid)
    left -> BagCounted(stack.item_guid, left)
  }
}

/// What is left of `stack` in the bank after `count` leaves it.
fn bank_lowered(stack: HeldItem, count: Int) -> BankNews {
  case stack.stack_count - count {
    0 -> BankRemoved(tab_of(stack), stack.item_guid)
    left -> BankCounted(tab_of(stack), stack.item_guid, left)
  }
}

fn bank_grown(stack: HeldItem, count: Int) -> BankNews {
  BankCounted(tab_of(stack), stack.item_guid, stack.stack_count + count)
}

/// The stack `item`, or the part of it under `new_guid`, that a move of `count` takes away.
fn moving(item: HeldItem, count: Int, new_guid: Int) -> HeldItem {
  case count == item.stack_count {
    True -> item
    False -> part(item, new_guid, count)
  }
}

/// What the write changes. `new_guid` is the guid of the part of a stack it makes, when it
/// makes one (`makes_part`). Every item removed from the bank comes before any item added, so
/// that a changed slot is free when it is filled.
pub fn effects(write write: Write, new_guid new_guid: Int) -> Effects {
  case write {
    PutIn(bag:, count:, into:) -> {
      let news = case into {
        Free(place) -> [
          BankAdded(in_bank(deposited(moving(bag, count, new_guid)), place)),
        ]
        Joins(stack) -> [bank_grown(stack, count)]
      }
      Effects(bag: [bag_lowered(bag, count)], bank: news)
    }
    TakeOut(bank:, count:, bag_index:, onto:) -> {
      let got = case onto {
        Some(stack) -> BagCounted(stack.item_guid, stack.stack_count + count)
        None ->
          BagGot(
            HeldItem(
              ..moving(bank, count, new_guid),
              location: store.inventory_location,
              bag_index:,
            ),
          )
      }
      Effects(bag: [got], bank: [bank_lowered(bank, count)])
    }
    Within(bank:, count:, into:) -> {
      let left = bank_lowered(bank, count)
      let news = case into {
        Free(place) -> [
          left,
          BankAdded(in_bank(moving(bank, count, new_guid), place)),
        ]
        Joins(stack) -> [left, bank_grown(stack, count)]
      }
      Effects(bag: [], bank: news)
    }
    Swap(bank:, other:) -> {
      let from = place_of(bank)
      let to = place_of(other)
      Effects(bag: [], bank: [
        BankRemoved(from.tab, bank.item_guid),
        BankRemoved(to.tab, other.item_guid),
        BankAdded(in_bank(bank, to)),
        BankAdded(in_bank(other, from)),
      ])
    }
  }
}

/// Whether the write makes a stack with a guid of its own: a part of a stack that joins none.
pub fn makes_part(write write: Write) -> Bool {
  case write {
    PutIn(bag:, count:, into: Free(_)) -> count < bag.stack_count
    TakeOut(bank:, count:, onto: None, ..) -> count < bank.stack_count
    Within(bank:, count:, into: Free(_)) -> count < bank.stack_count
    PutIn(..) | TakeOut(..) | Within(..) | Swap(..) -> False
  }
}

/// The letters a disband's mail is: the items ten to a letter, the money with the first.
pub fn letters(
  items items: List(HeldItem),
  money money: Int,
) -> List(#(Int, List(HeldItem))) {
  case list.sized_chunk(items, order_book.stacks_to_a_letter) {
    [] if money > 0 -> [#(money, [])]
    [] -> []
    [first, ..rest] -> [
      #(money, first),
      ..list.map(rest, fn(chunk) { #(0, chunk) })
    ]
  }
}
