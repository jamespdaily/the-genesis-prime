//// What an item move on a guild's bank writes (`genesis_prime/platform/guilds/guild_bank_change`,
//// run through `guild_change.decide` where the asker's membership or the day matters). The
//// rights word is the client's: six bits a tab, the withdraw limit's index in bits 0 to 2,
//// visible bit 3 and deposit bit 4 (`0x140699e60`). Tabs are item locations 100 and on for a
//// guild and 200 and on for a war party (`0x14057ee50`), each of GameFormula 644's 128 slots.
//// The limits a day of the indexes 1 to 6 are GameFormula 757 to 762. That one withdrawal
//// counts one and a move inside the bank counts none are a server choice, as is what a drop on
//// a taken slot does.

import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_result
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/guilds/guild_bank_change.{
  Effects, Free, Joins, PutIn, Swap, TakeOut, Within,
}
import genesis_prime/platform/guilds/guild_change.{BankFacts, Facts, Membership}
import genesis_prime/platform/store/store.{
  type BankItemMove, type HeldItem, BankItemLimits, BankPlace, FromBag, GuildId,
  HeldItem, ToBag, WithinBank,
}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import qcheck
import support/item_builder
import tools/owned_test

const ours = GuildId(7)

const tab_slots = 128

/// The most one stack of the tests' items holds, the tests' own.
const stack = 10

/// The rights of one tab: the limit's index, visible and deposit.
fn rights(limit: Int, visible: Bool, deposit: Bool) -> Int {
  limit
  + case visible {
    True -> 8
    False -> 0
  }
  + case deposit {
    True -> 16
    False -> 0
  }
}

/// The word of a rank with `first` on tab 0 and `second` on tab 1.
fn word(first: Int, second: Int) -> Int {
  first + second * 64
}

/// Every right and no limit on both tabs.
fn all_rights() -> Int {
  word(rights(7, True, True), rights(7, True, True))
}

fn limits() -> store.BankItemLimits {
  BankItemLimits(stack:, daily: [1, 2, 5, 10, 25, 50])
}

fn item(
  guid: Int,
  kind: Int,
  location: Int,
  slot: Int,
  count: Int,
) -> HeldItem {
  HeldItem(
    ..item_builder.held_item(),
    item_guid: guid,
    item2_id: Item2Id(kind),
    location:,
    bag_index: slot,
    stack_count: count,
  )
}

fn banked(guid: Int, kind: Int, tab: Int, slot: Int, count: Int) -> HeldItem {
  item(guid, kind, store.bank_location(tab), slot, count)
}

fn bagged(guid: Int, kind: Int, slot: Int, count: Int) -> HeldItem {
  item(guid, kind, 1, slot, count)
}

fn decide(
  rights: Int,
  items: List(HeldItem),
  move: BankItemMove,
) -> Result(guild_bank_change.Write, guild_result.GuildResult) {
  guild_bank_change.decide(
    rights:,
    tabs: [0, 1],
    taken: [0, 0, 0, 0, 0],
    items:,
    move:,
    limits: limits(),
  )
}

// ---- conservation ----

/// What the tests' guild and its members hold.
type World {
  World(
    bags: Dict(Int, List(HeldItem)),
    bank: List(HeldItem),
    mail: List(HeldItem),
    members: List(Int),
    standing: Bool,
    next_guid: Int,
    accepted: Int,
  )
}

/// One thing a member does. A pick is taken modulo what it picks from.
type Op {
  PutsIn(member: Int, pick: Int, tab: Int, slot: Int, count: Int)
  TakesOut(member: Int, pick: Int, slot: Int, count: Int)
  MovesInside(member: Int, pick: Int, tab: Int, slot: Int, count: Int)
  Kicked(member: Int)
  Disbands
}

fn start() -> World {
  World(
    bags: dict.from_list([
      #(1, [bagged(1, 1, 0, 7), bagged(2, 2, 1, 3), bagged(3, 1, 2, 10)]),
      #(2, [bagged(4, 1, 0, 4), bagged(5, 2, 1, 10)]),
      #(3, [bagged(6, 1, 0, 1)]),
    ]),
    bank: [],
    mail: [],
    members: [1, 2, 3],
    standing: True,
    next_guid: 100,
    accepted: 0,
  )
}

/// The count of each item over every bag, the bank and the mail.
fn held(world: World) -> Dict(Int, Int) {
  [world.bank, world.mail, ..dict.values(world.bags)]
  |> list.flatten
  |> list.fold(dict.new(), fn(sums, item) {
    dict.upsert(sums, item.item2_id.value, fn(sum) {
      option.unwrap(sum, 0) + item.stack_count
    })
  })
}

/// No slot holds two stacks, no guid is twice anywhere and no stack is empty or over its limit.
fn sound(world: World) -> Bool {
  let lists = [world.bank, ..dict.values(world.bags)]
  let all = list.flatten([world.mail, ..lists])
  let one_each = fn(items: List(a)) {
    set.size(set.from_list(items)) == list.length(items)
  }
  one_each(list.map(all, fn(item) { item.item_guid }))
  && list.all(lists, fn(items) {
    one_each(list.map(items, fn(item) { #(item.location, item.bag_index) }))
  })
  && list.all(all, fn(item) {
    item.stack_count >= 1 && item.stack_count <= stack
  })
}

fn facts(world: World, member: Int) -> guild_change.Facts {
  let rank = case member {
    1 -> 0
    _ -> 9
  }
  let membership =
    Membership(
      guild: ours,
      character: store.character_id(member),
      rank_index: rank,
      permissions: 0,
    )
  Facts(
    kind: Some(guild_kind.guild),
    memberships: 1,
    actor: case world.standing && list.contains(world.members, member) {
      True -> Some(membership)
      False -> None
    },
    member_count: list.length(world.members),
    other: case member {
      1 -> None
      _ -> Some(membership)
    },
    ranks: list.map([0, 9], fn(index) {
      store.GuildRank(
        rank_index: index,
        name: int.to_string(index),
        permissions: 0,
        bank: store.RankBank(
          tab_rights: all_rights(),
          money_limit: 0,
          repair_limit: 0,
        ),
      )
    }),
    held_ranks: [],
    bank: BankFacts(
      money: 0,
      used: None,
      today: 1,
      influence: 0,
      tabs: [0, 1],
      items: world.bank,
      perks: [],
    ),
  )
}

/// The element of `items` the pick names, when there is one.
fn picked(items: List(a), pick: Int) -> Result(a, Nil) {
  case list.length(items) {
    0 -> Error(Nil)
    length -> items |> list.drop(pick % length) |> list.first
  }
}

fn bag(world: World, member: Int) -> List(HeldItem) {
  dict.get(world.bags, member) |> result.unwrap([])
}

/// The move the op asks, when the member holds or sees something to move.
fn asked(world: World, op: Op) -> Result(#(Int, BankItemMove), Nil) {
  let at = fn(item: HeldItem) {
    BankPlace(tab: item.location - 100, slot: item.bag_index)
  }
  case op {
    PutsIn(member:, pick:, tab:, slot:, count:) -> {
      use held <- result.map(picked(bag(world, member), pick))
      #(member, FromBag(held:, count:, to: BankPlace(tab:, slot:)))
    }
    TakesOut(member:, pick:, slot:, count:) -> {
      use from <- result.map(picked(world.bank, pick))
      let onto =
        list.find(bag(world, member), fn(item) { item.bag_index == slot })
        |> option.from_result
      #(
        member,
        ToBag(
          item_guid: from.item_guid,
          from: at(from),
          count:,
          bag_index: slot,
          onto:,
        ),
      )
    }
    MovesInside(member:, pick:, tab:, slot:, count:) -> {
      use from <- result.map(picked(world.bank, pick))
      #(
        member,
        WithinBank(
          item_guid: from.item_guid,
          from: at(from),
          to: BankPlace(tab:, slot:),
          count:,
          onto_guid: list.find(world.bank, fn(item) {
            at(item) == BankPlace(tab:, slot:)
          })
            |> result.map(fn(item) { item.item_guid })
            |> option.from_result,
        ),
      )
    }
    Kicked(..) | Disbands -> Error(Nil)
  }
}

fn changed_bag(
  items: List(HeldItem),
  change: store.BagChange,
) -> List(HeldItem) {
  case change {
    store.BagGone(item_guid:) ->
      list.filter(items, fn(item) { item.item_guid != item_guid })
    store.BagCounted(item_guid:, count:) ->
      list.map(items, fn(item) {
        case item.item_guid == item_guid {
          True -> HeldItem(..item, stack_count: count)
          False -> item
        }
      })
    store.BagGot(item:) -> [item, ..items]
  }
}

fn changed_bank(items: List(HeldItem), news: store.BankNews) -> List(HeldItem) {
  case news {
    store.BankRemoved(item_guid:, ..) ->
      list.filter(items, fn(item) { item.item_guid != item_guid })
    store.BankAdded(item:) -> [item, ..items]
    store.BankCounted(item_guid:, count:, ..) ->
      list.map(items, fn(item) {
        case item.item_guid == item_guid {
          True -> HeldItem(..item, stack_count: count)
          False -> item
        }
      })
  }
}

fn after(world: World, op: Op) -> World {
  case op {
    Kicked(member:) if member != 1 ->
      case guild_change.decide(facts(world, member), store.Leave(ours)) {
        Ok(guild_change.Remove(..)) ->
          World(
            ..world,
            members: list.filter(world.members, fn(one) { one != member }),
          )
        _ -> world
      }
    Kicked(..) -> world
    Disbands ->
      case guild_change.decide(facts(world, 1), store.Disband(ours)) {
        Ok(guild_change.Delete(items:, money:, ..)) -> {
          let letters = guild_bank_change.letters(items:, money:)
          World(
            ..world,
            standing: False,
            bank: [],
            mail: list.append(
              world.mail,
              list.flat_map(letters, fn(letter) { letter.1 }),
            ),
          )
        }
        _ -> world
      }
    PutsIn(..) | TakesOut(..) | MovesInside(..) -> moved(world, op)
  }
}

fn moved(world: World, op: Op) -> World {
  case asked(world, op) {
    Error(Nil) -> world
    Ok(#(member, move)) -> {
      let change = store.MoveItem(guild: ours, move:, limits: limits())
      case guild_change.decide(facts(world, member), change) {
        Ok(guild_change.MoveItem(write:, ..)) -> {
          let Effects(bag: bag_changes, bank: news) =
            guild_bank_change.effects(write:, new_guid: world.next_guid)
          World(
            ..world,
            bags: dict.insert(
              world.bags,
              member,
              list.fold(bag_changes, bag(world, member), changed_bag),
            ),
            bank: list.fold(news, world.bank, changed_bank),
            next_guid: world.next_guid + 1,
            accepted: world.accepted + 1,
          )
        }
        _ -> world
      }
    }
  }
}

fn ops() -> qcheck.Generator(Op) {
  let small = qcheck.bounded_int(0, 11)
  let member = qcheck.bounded_int(1, 3)
  let tab = qcheck.bounded_int(0, 1)
  // Few slots, so a move often meets a stack.
  let slot = qcheck.bounded_int(0, 3)
  let count = qcheck.bounded_int(0, 11)
  qcheck.from_generators(qcheck.map5(member, small, tab, slot, count, PutsIn), [
    qcheck.map5(member, small, tab, slot, count, PutsIn),
    qcheck.map4(member, small, slot, count, TakesOut),
    qcheck.map4(member, small, slot, count, TakesOut),
    qcheck.map5(member, small, tab, slot, count, MovesInside),
    qcheck.map5(member, small, tab, slot, count, MovesInside),
    qcheck.map(member, Kicked),
    qcheck.return(Disbands),
  ])
}

pub fn guild_bank_items_are_never_lost_or_doubled_in_any_order_test() -> Nil {
  use <- owned_test.run(60_000)
  // Moves that are taken, and a disband, so the property cannot pass on refusals alone.
  let some =
    list.fold(
      [
        PutsIn(2, 0, 0, 0, 0),
        MovesInside(1, 0, 1, 2, 3),
        TakesOut(3, 0, 1, 0),
      ],
      start(),
      after,
    )
  assert some.accepted == 3 && list.length(some.bank) == 1
    as string.inspect(some)
  assert held(some) == held(start()) && sound(some)
  let ended = after(some, Disbands)
  assert !ended.standing && ended.bank == [] && ended.mail != []
  assert held(ended) == held(start()) && sound(ended)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(500),
    qcheck.list_from(ops()),
    fn(steps) {
      list.fold(steps, start(), fn(world, op) {
        let next = after(world, op)
        assert held(next) == held(start()) && sound(next)
          as string.inspect(#(world, op, next))
        next
      })
      Nil
    },
  )
}

// ---- rights and limits ----

pub fn guild_bank_tab_rights_decide_each_move_test() -> Nil {
  use <- owned_test.run(60_000)
  let into =
    FromBag(held: bagged(1, 1, 0, 5), count: 0, to: BankPlace(tab: 0, slot: 0))
  let out =
    ToBag(
      item_guid: 2,
      from: BankPlace(tab: 0, slot: 0),
      count: 0,
      bag_index: 3,
      onto: None,
    )
  let inside =
    WithinBank(
      item_guid: 2,
      from: BankPlace(tab: 0, slot: 0),
      to: BankPlace(tab: 0, slot: 1),
      count: 0,
      onto_guid: None,
    )
  let across =
    WithinBank(
      item_guid: 2,
      from: BankPlace(tab: 0, slot: 0),
      to: BankPlace(tab: 1, slot: 1),
      count: 0,
      onto_guid: None,
    )
  // Onto the other item of tab 1, which the swap moves to tab 0.
  let swap =
    WithinBank(
      item_guid: 2,
      from: BankPlace(tab: 0, slot: 0),
      to: BankPlace(tab: 1, slot: 2),
      count: 0,
      onto_guid: Some(3),
    )
  let answer = fn(rights, move) {
    // A move into the bank meets an empty tab, and every other the item it moves.
    let items = case move {
      FromBag(..) -> []
      ToBag(..) | WithinBank(..) -> [
        banked(2, 1, 0, 0, 5),
        banked(3, 2, 1, 2, 5),
      ]
    }
    decide(rights, items, move) |> result.replace(Nil)
  }
  let hidden = Error(guild_result.BankTabNotVisible)
  let no_deposits = Error(guild_result.BankTabDoesNotAcceptDeposits)
  let no_withdrawals = Error(guild_result.BankTabCannotWithdraw)
  let open = rights(7, True, True)
  list.each(
    [
      #("in, unseen", word(rights(7, False, True), open), into, hidden),
      #("in, no deposit", word(rights(7, True, False), open), into, no_deposits),
      #("in, deposit alone", word(rights(0, True, True), open), into, Ok(Nil)),
      #("out, unseen", word(rights(7, False, True), open), out, hidden),
      #("out, limit 0", word(rights(0, True, True), open), out, no_withdrawals),
      #("out, limit 1", word(rights(1, True, False), open), out, Ok(Nil)),
      #("inside, unseen", word(rights(7, False, True), open), inside, hidden),
      #("inside, deposit", word(rights(0, True, True), open), inside, Ok(Nil)),
      #("inside, a limit", word(rights(1, True, False), open), inside, Ok(Nil)),
      #(
        "inside, neither",
        word(rights(0, True, False), open),
        inside,
        no_deposits,
      ),
      #(
        "across, both",
        word(rights(1, True, False), rights(0, True, True)),
        across,
        Ok(Nil),
      ),
      #(
        "across, no deposit there",
        word(open, rights(7, True, False)),
        across,
        no_deposits,
      ),
      #(
        "across, no limit here",
        word(rights(0, True, True), open),
        across,
        no_withdrawals,
      ),
      #(
        "across, the source unseen",
        word(rights(7, False, True), open),
        across,
        hidden,
      ),
      #(
        "across, the target unseen",
        word(open, rights(7, False, True)),
        across,
        hidden,
      ),
      // A swap moves both items, so each tab's rights are asked both ways.
      #(
        "swap, the other may not come back",
        word(rights(7, True, False), rights(0, True, True)),
        swap,
        no_deposits,
      ),
      #(
        "swap, the tabs' rights exchanged",
        word(rights(0, True, True), rights(7, True, False)),
        swap,
        no_deposits,
      ),
      #(
        "swap, the other may not be withdrawn",
        word(open, rights(0, True, True)),
        swap,
        no_withdrawals,
      ),
      #(
        "swap, deposit and a limit on both",
        word(rights(1, True, True), rights(1, True, True)),
        swap,
        Ok(Nil),
      ),
      #(
        "no deposit here, to an empty slot there",
        word(rights(7, True, False), rights(0, True, True)),
        across,
        Ok(Nil),
      ),
    ],
    fn(row) {
      let #(name, rights, move, expected) = row
      assert answer(rights, move) == expected as name
    },
  )
}

pub fn guild_bank_limit_counts_one_for_each_withdrawal_and_each_tab_test() -> Nil {
  use <- owned_test.run(60_000)
  let items = [banked(2, 1, 0, 0, 10), banked(3, 2, 0, 1, 1)]
  let items = [banked(4, 1, 1, 0, 10), ..items]
  // Index 2 of the limits is 2 a day.
  let ranks = [
    store.GuildRank(
      rank_index: 9,
      name: "Member",
      permissions: 0,
      bank: store.RankBank(
        tab_rights: word(rights(2, True, False), rights(2, True, False)),
        money_limit: 0,
        repair_limit: 0,
      ),
    ),
  ]
  let withdraws = fn(guid: Int, tab: Int, slot: Int, count: Int, day, taken) {
    let facts =
      Facts(
        kind: Some(guild_kind.guild),
        memberships: 1,
        actor: Some(Membership(
          guild: ours,
          character: store.character_id(3),
          rank_index: 9,
          permissions: 0,
        )),
        member_count: 2,
        other: None,
        ranks:,
        held_ranks: [],
        bank: BankFacts(
          money: 0,
          used: Some(#(
            day,
            store.BankUse(..store.no_bank_use, items_taken: taken),
          )),
          today: 20,
          influence: 0,
          tabs: [0, 1],
          items:,
          perks: [],
        ),
      )
    let move =
      ToBag(
        item_guid: guid,
        from: BankPlace(tab:, slot:),
        count:,
        bag_index: 0,
        onto: None,
      )
    let change = store.MoveItem(guild: ours, move:, limits: limits())
    case guild_change.decide(facts, change) {
      Ok(guild_change.MoveItem(write: TakeOut(count:, ..), ..)) -> Ok(count)
      Ok(_) -> Error(guild_result.UnableToProcess)
      Error(result) -> Error(result)
    }
  }
  let exceeded = Error(guild_result.BankTabWithdrawsExceeded)
  // A stack of 10 and one of 1 count one each.
  assert withdraws(2, 0, 0, 0, 20, [0, 0, 0, 0, 0]) == Ok(10)
  assert withdraws(3, 0, 1, 0, 20, [1, 0, 0, 0, 0]) == Ok(1)
  assert withdraws(2, 0, 0, 1, 20, [2, 0, 0, 0, 0]) == exceeded
  assert withdraws(4, 1, 0, 1, 20, [2, 0, 0, 0, 0]) == Ok(1)
    as "another tab has its own count"
  assert withdraws(2, 0, 0, 1, 19, [2, 0, 0, 0, 0]) == Ok(1)
    as "yesterday's count is over"
}

// ---- what a drop does ----

pub fn guild_bank_drop_joins_swaps_or_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let source = banked(2, 1, 0, 0, 8)
  let same = banked(3, 1, 0, 1, 6)
  let full = banked(4, 1, 0, 2, stack)
  let other = banked(5, 2, 0, 3, 2)
  let items = [source, same, full, other]
  let place = fn(slot) { BankPlace(tab: 0, slot:) }
  // `seen` is the guid of the item the client saw at the destination.
  let onto = fn(slot, count, seen) {
    decide(
      all_rights(),
      items,
      WithinBank(
        item_guid: 2,
        from: place(0),
        to: place(slot),
        count:,
        onto_guid: seen,
      ),
    )
  }
  let inside = fn(slot, count) {
    let seen =
      list.find(items, fn(item) { item.bag_index == slot })
      |> result.map(fn(item) { item.item_guid })
    onto(slot, count, option.from_result(seen))
  }
  assert inside(9, 0) == Ok(Within(source, 8, Free(place(9))))
  assert inside(9, 3) == Ok(Within(source, 3, Free(place(9))))
  assert inside(1, 0) == Ok(Within(source, 4, Joins(same)))
    as "what does not fit stays"
  assert inside(1, 2) == Ok(Within(source, 2, Joins(same)))
  assert inside(2, 0) == Ok(Swap(source, full))
    as "a full stack of the same item has no room"
  assert inside(3, 0) == Ok(Swap(source, other))
  assert inside(3, 1) == Error(guild_result.CannotDepositBankItem)
    as "a part cannot swap"
  assert inside(0, 0) == Error(guild_result.UnableToProcess)

  // The slot holds another item than the client saw: another member has just filled it.
  let filled = Error(guild_result.CannotDepositBankItem)
  assert onto(3, 0, None) == filled as "seen empty, holding another item"
  assert onto(3, 0, Some(99)) == filled as "seen holding an item that left"
  assert onto(2, 0, None) == filled as "seen empty, holding a full stack"
  assert onto(1, 0, None) == Ok(Within(source, 4, Joins(same)))
    as "seen empty, holding the same item with room"
  assert onto(9, 0, Some(99)) == Ok(Within(source, 8, Free(place(9))))
    as "an empty slot takes the stack whatever the client saw"

  let into = fn(held: HeldItem, slot) {
    decide(all_rights(), items, FromBag(held:, count: 0, to: place(slot)))
  }
  let carried = bagged(10, 1, 0, 5)
  assert into(carried, 9) == Ok(PutIn(carried, 5, Free(place(9))))
  assert into(carried, 1) == Ok(PutIn(carried, 4, Joins(same)))
  assert into(carried, 2) == Error(guild_result.CannotDepositBankItem)
  assert into(carried, 3) == Error(guild_result.CannotDepositBankItem)

  let out = fn(onto, count) {
    decide(
      all_rights(),
      items,
      ToBag(item_guid: 2, from: place(0), count:, bag_index: 4, onto:),
    )
  }
  assert out(None, 0) == Ok(TakeOut(source, 8, 4, None))
  let part = bagged(11, 1, 4, 7)
  assert out(Some(part), 0) == Ok(TakeOut(source, 3, 4, Some(part)))
  list.each([bagged(12, 2, 4, 1), bagged(13, 1, 4, stack)], fn(taken) {
    assert out(Some(taken), 0) == Error(guild_result.CannotWithdrawBankItem)
  })
}

// ---- places ----

pub fn guild_bank_refuses_a_bad_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let place = fn(location, slot) {
    guild_bank_change.place(location:, slot:, tabs: [0, 1], slots: tab_slots)
  }
  assert place(100, 0) == Ok(BankPlace(tab: 0, slot: 0))
  assert place(101, 127) == Ok(BankPlace(tab: 1, slot: 127))
  let no_tab = Error(guild_result.NotABankTab)
  assert place(102, 0) == no_tab as "a tab not bought"
  assert place(200, 0) == no_tab as "a war party's tab"
  assert place(99, 0) == no_tab
  assert place(1, 0) == no_tab as "a bag"
  assert place(100, 128) == Error(guild_result.UnableToProcess)

  let items = [banked(2, 1, 0, 0, 5), banked(3, 2, 1, 4, 5)]
  let take = fn(guid, count) {
    decide(
      all_rights(),
      items,
      ToBag(
        item_guid: guid,
        from: BankPlace(tab: 0, slot: 0),
        count:,
        bag_index: 0,
        onto: None,
      ),
    )
  }
  let gone = Error(guild_result.BankItemMoved)
  assert take(2, 5) == Ok(TakeOut(banked(2, 1, 0, 0, 5), 5, 0, None))
  assert take(2, 6) == gone as "more than the stack holds"
  assert take(3, 0) == gone as "the guid of an item of another tab"
  assert take(9, 0) == gone
  assert decide(
      all_rights(),
      [],
      FromBag(
        held: bagged(1, 1, 0, 5),
        count: 0,
        to: BankPlace(tab: 3, slot: 0),
      ),
    )
    == Error(guild_result.NotABankTab)
}
