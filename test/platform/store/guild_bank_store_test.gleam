//// Items in a guild's bank on the real store, against a migrated database of the test's own.
//// The expected values come from the contract of `store.MoveItem` and of the disband in
//// `genesis_prime/platform/store/store`, and the tables of migrations 0108, 0122, 0146 and
//// 0157. Ten stacks a mail and the leader as their reader are a server choice. A tab has
//// GameFormula 644's 128 slots. The rows a test starts from are written straight to the tables.

import genesis_prime/data/message/guild_result
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/store/store.{
  type BankItemMove, type HeldItem, BagCounted, BagGone, BagGot, BankAdded,
  BankCounted, BankItemLimits, BankPlace, BankRemoved, ForGuilds, FromBag,
  GuildId, HeldItem, ToBag, WithinBank,
}
import genesis_prime/platform/store/worker
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import platform/store/account_store_support.{type Store}
import platform/store/guild_store_support.{type Founder}
import pog
import support/item_builder
import tools/open_wait
import tools/owned_test

/// A guild of a leader, at rank 0, and a member at rank 9, which has every right on the bank
/// too, with two tabs.
type Bank {
  Bank(
    store: Store,
    leader: Founder,
    member: Founder,
    guild: store.GuildId,
    number: Int,
    epoch: Int,
  )
}

fn a_bank(pool_size pool_size: Int) -> Bank {
  let store = account_store_support.start_store(pool_size:)
  let #(leader, member) = guild_store_support.two_founders(store:)
  let guild =
    guild_store_support.founded(store:, founder: leader, name: "Iron Oak")
  guild_store_support.joins(store:, number: member.number, guild:)
  let GuildId(number) = guild
  let n = int.to_string(number)
  write(
    store,
    "insert into guild_bank_tab (guild_id, tab) select " <> n <> ", tab from
     generate_series(0, 1) tab",
  )
  write(
    store,
    "update guild_rank set bank_tab_rights = "
      <> int.to_string(guild_change.full_bank.tab_rights)
      <> " where rank_index = 9",
  )
  let #(epoch, _) =
    guild_store_support.settle(store:, characters: [leader.character])
  Bank(store:, leader:, member:, guild:, number:, epoch:)
}

fn write(store: Store, query: String) -> Nil {
  let assert Ok(_) = pog.query(query) |> pog.execute(store.pool)
    as { "written by " <> query }
  Nil
}

/// A stack in the bag, as the connection holds it.
fn stack(guid: Int, item2: Int, slot: Int, count: Int) -> HeldItem {
  HeldItem(
    ..item_builder.held_item(),
    item_guid: guid,
    item2_id: Item2Id(item2),
    location: 1,
    bag_index: slot,
    stack_count: count,
  )
}

/// Writes the stack into the character's bag, under its guid.
fn carries(bank: Bank, founder: Founder, held: HeldItem) -> Nil {
  let values =
    list.map(
      [
        held.item_guid,
        founder.number,
        held.item2_id.value,
        held.location,
        held.bag_index,
        held.stack_count,
        held.words.random_stats,
        held.words.charges,
        held.words.item_flags,
        held.words.durability_lost,
      ],
      int.to_string,
    )
  write(
    bank.store,
    "insert into character_item (item_guid, character_id, item2_id, location, bag_index,
     stack_count, random_stats, charges, item_flags, durability_lost)
     overriding system value values ("
      <> string.join(values, ", ")
      <> ")",
  )
}

/// Writes a stack into a slot of a tab.
fn holds(
  bank: Bank,
  guid guid: Int,
  item2 item2: Int,
  tab tab: Int,
  slot slot: Int,
  count count: Int,
) -> Nil {
  let values =
    list.map([guid, bank.number, tab, slot, item2, count], int.to_string)
  write(
    bank.store,
    "insert into guild_bank_item (item_guid, guild_id, tab, slot, item2_id, stack_count,
     random_stats, charges, item_flags, durability_lost) values ("
      <> string.join(values, ", ")
      <> ", 0, 0, 0, 0)",
  )
}

fn request(
  bank: Bank,
  founder: Founder,
  change: store.GuildChange,
) -> store.Request {
  guild_store_support.change_of(founder:, epoch: bank.epoch, change:)
}

/// The change that moves an item, of which a stack holds 100 at most, with no daily limit
/// below 50.
fn move(bank: Bank, move: BankItemMove) -> store.GuildChange {
  store.MoveItem(
    guild: bank.guild,
    move:,
    limits: BankItemLimits(stack: 100, daily: [1, 2, 5, 10, 25, 50]),
  )
}

fn asks(
  bank: Bank,
  founder: Founder,
  change: store.GuildChange,
) -> store.Answer {
  account_store_support.ask(
    store: bank.store,
    request: request(bank, founder, change),
  )
}

fn moves(bank: Bank, founder: Founder, item: BankItemMove) -> store.Answer {
  asks(bank, founder, move(bank, item))
}

fn moved(
  answer: store.Answer,
) -> #(List(store.BagChange), List(store.BankNews)) {
  let assert ForGuilds(store.GuildChanged(store.ItemsMoved(bag:, bank:, ..))) =
    answer
  #(bag, bank)
}

fn refused(result: guild_result.GuildResult) -> store.Answer {
  ForGuilds(store.GuildChangeRefused(result))
}

fn bags(bank: Bank) -> List(String) {
  guild_store_support.texts(
    bank.store,
    "select concat_ws(' ', character_id, item_guid, item2_id, bag_index, stack_count,
     item_flags, charges, durability_lost) from character_item where location = 1
     order by item_guid",
  )
}

fn vault(bank: Bank) -> List(String) {
  guild_store_support.texts(
    bank.store,
    "select concat_ws(' ', item_guid, item2_id, tab, slot, stack_count, item_flags, charges,
     durability_lost) from guild_bank_item order by item_guid",
  )
}

/// Every row an item move writes.
fn tables(bank: Bank) -> List(List(String)) {
  [
    bags(bank),
    vault(bank),
    guild_store_support.texts(
      bank.store,
      "select concat_ws(' ', character_id, items_taken) from guild_bank_use order by character_id",
    ),
    guild_store_support.texts(
      bank.store,
      "select concat_ws(' ', log, kind, character_id, item2_id, amount) from guild_bank_log
       order by entry_id",
    ),
  ]
}

fn row(values: List(Int)) -> String {
  list.map(values, int.to_string) |> string.join(" ")
}

fn place(tab: Int, slot: Int) -> store.BankPlace {
  BankPlace(tab:, slot:)
}

fn takes(guid: Int, slot: Int) -> BankItemMove {
  ToBag(
    item_guid: guid,
    from: place(0, 0),
    count: 0,
    bag_index: slot,
    onto: None,
  )
}

pub fn guild_store_two_members_take_one_item_and_one_gets_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let bank = a_bank(pool_size: 4)
  holds(bank, guid: 1001, item2: 9, tab: 0, slot: 0, count: 5)
  let answers = process.new_subject()
  list.each([bank.leader, bank.member], fn(founder) {
    let assert Ok(_) =
      worker.ask(
        bank.store.name,
        request(bank, founder, move(bank, takes(1001, 3))),
        account_store_support.ask_deadline(),
        fn(answer) { process.send(answers, #(founder, answer)) },
      )
      as "the store started a worker"
  })
  let answered =
    list.map([1, 2], fn(_) {
      open_wait.selected(
        selector: process.new_selector() |> process.select(answers),
        what: "an answer of the store",
      )
    })
  let assert [#(winner, _)] =
    list.filter(answered, fn(one) {
      case one.1 {
        ForGuilds(store.GuildChanged(store.ItemsMoved(..))) -> True
        _ -> False
      }
    })
    as "one takes it"
  assert list.contains(
    list.map(answered, fn(one) { one.1 }),
    refused(guild_result.BankItemMoved),
  )
    as "the other finds it gone"
  assert bags(bank) == [row([winner.number, 1001, 9, 3, 5, 0, 0, 0])]
  assert vault(bank) == []
  assert list.length(guild_store_support.texts(
      bank.store,
      "select 1::text from guild_bank_log",
    ))
    == 1
  account_store_support.stop(bank.store)
}

pub fn guild_store_deposit_needs_the_exact_stack_test() -> Nil {
  use <- owned_test.run(60_000)
  let bank = a_bank(pool_size: 2)
  let member = bank.member
  let real = stack(1001, 9, 2, 6)
  carries(bank, member, real)
  let deposit = fn(held, count) {
    moves(bank, member, FromBag(held:, count:, to: place(0, 0)))
  }
  let not_held = ForGuilds(store.GuildStackNotHeld)
  let before = tables(bank)
  let flagged = fn(flags) {
    HeldItem(
      ..real,
      words: store.ItemWords(..store.plain_words, item_flags: flags),
    )
  }
  list.each(
    [
      #("another count", HeldItem(..real, stack_count: 7)),
      #("another slot", HeldItem(..real, bag_index: 3)),
      #("another item", HeldItem(..real, item2_id: Item2Id(10))),
      #("another flag", flagged(1)),
    ],
    fn(one) {
      assert deposit(one.1, 0) == not_held as one.0
      assert tables(bank) == before as one.0
    },
  )
  write(bank.store, "update character_item set expires_at_unix_ms = 1")
  assert deposit(real, 0) == not_held as "a stack that runs out"
  assert tables(bank) == before
  write(bank.store, "update character_item set expires_at_unix_ms = null")

  // The connection does not say the bit 8 the row holds: the stack is the same.
  write(bank.store, "update character_item set item_flags = 8")
  let assert #([BagGone(1001)], [BankAdded(_)]) = moved(deposit(real, 0))
  assert vault(bank) == [row([1001, 9, 0, 0, 6, 8, 0, 0])]

  // The bank's stack grows before the bag is read: nothing of it stays.
  let more = stack(1002, 9, 4, 3)
  carries(bank, member, more)
  let before = tables(bank)
  assert deposit(HeldItem(..more, stack_count: 2), 0) == not_held
  assert tables(bank) == before

  // A withdrawal leaves the bank, the day's count and the log before the bag is read.
  let onto = Some(HeldItem(..more, stack_count: 2))
  let out =
    ToBag(item_guid: 1001, from: place(0, 0), count: 1, bag_index: 4, onto:)
  assert moves(bank, member, out) == not_held
  assert tables(bank) == before
  account_store_support.stop(bank.store)
}

pub fn guild_store_item_keeps_its_guid_words_and_runes_through_the_bank_test() -> Nil {
  use <- owned_test.run(60_000)
  let bank = a_bank(pool_size: 2)
  let crafted =
    store.Crafted(
      core_item2_id: Item2Id(84_107),
      property_ids: [32, 5, 0, 0, 0],
      charges: [1, -4, 0, 0, 0],
      charge_step: 32,
      split: 255,
      crafter_character_id: bank.member.number,
    )
  let held =
    HeldItem(
      ..stack(1001, 9, 2, 1),
      words: store.ItemWords(
        ..store.plain_words,
        charges: 3,
        item_flags: 1,
        durability_lost: 5,
      ),
    )
  carries(bank, bank.member, held)
  write(
    bank.store,
    "insert into crafted_item (item_guid, core_item2_id, property_ids, charges, charge_step,
     split, crafter_character_id) values (1001, 84107, '{32,5,0,0,0}', '{1,-4,0,0,0}', 32, 255, "
      <> int.to_string(bank.member.number)
      <> ")",
  )
  write(
    bank.store,
    "insert into item_runes (item_guid, slot_word, rune_item_ids) values (1001, 2229634, '{78320,0}')",
  )
  let item_runes =
    "select concat_ws(' ', slot_word, rune_item_ids) from item_runes where item_guid = 1001"
  let runes_before = guild_store_support.texts(bank.store, item_runes)
  let _in =
    moved(moves(bank, bank.member, FromBag(held:, count: 0, to: place(1, 127))))
  assert vault(bank) == [row([1001, 9, 1, 127, 1, 9, 3, 5])]

  let assert ForGuilds(store.GuildBankTabRead(items: [read])) =
    account_store_support.ask(
      store: bank.store,
      request: store.Guilds(store.ReadGuildBankTab(bank.guild, 1)),
    )
  assert #(read.item_guid, read.location, read.bag_index, read.words.charges)
    == #(1001, 101, 127, 3)
  assert read.words.crafted == Some(crafted)
  assert read.words.runes != None

  let assert #([BagGot(got)], [BankRemoved(1, 1001)]) =
    moved(moves(
      bank,
      bank.leader,
      ToBag(
        item_guid: 1001,
        from: place(1, 127),
        count: 0,
        bag_index: 7,
        onto: None,
      ),
    ))
  assert got
    == HeldItem(
      ..read,
      location: 1,
      bag_index: 7,
      words: store.ItemWords(..read.words, item_flags: 9),
    )
  assert bags(bank) == [row([bank.leader.number, 1001, 9, 7, 1, 9, 3, 5])]
  assert guild_store_support.texts(bank.store, item_runes) == runes_before
  assert guild_store_support.texts(
      bank.store,
      "select item_guid::text from crafted_item",
    )
    == ["1001"]
  account_store_support.stop(bank.store)
}

pub fn guild_store_part_of_a_stack_gets_a_new_guid_test() -> Nil {
  use <- owned_test.run(60_000)
  let bank = a_bank(pool_size: 2)
  let member = bank.member
  let held = stack(1001, 9, 2, 10)
  carries(bank, member, held)
  let #(bag, news) =
    moved(moves(bank, member, FromBag(held:, count: 4, to: place(0, 5))))
  let assert [BankAdded(part)] = news
  assert bag == [BagCounted(1001, 6)]
  assert part.item_guid != 1001
  assert bags(bank) == [row([member.number, 1001, 9, 2, 6, 0, 0, 0])]
  assert vault(bank) == [row([part.item_guid, 9, 0, 5, 4, 8, 0, 0])]

  let #(bag, news) =
    moved(moves(
      bank,
      member,
      ToBag(
        item_guid: part.item_guid,
        from: place(0, 5),
        count: 3,
        bag_index: 9,
        onto: None,
      ),
    ))
  let assert [BagGot(got)] = bag
  assert news == [BankCounted(0, part.item_guid, 1)]
  assert got.item_guid != 1001 && got.item_guid != part.item_guid
  // The new stack's guid may sort before the planted one.
  assert list.sort(bags(bank), string.compare)
    == list.sort(
      [
        row([member.number, 1001, 9, 2, 6, 0, 0, 0]),
        row([member.number, got.item_guid, 9, 9, 3, 8, 0, 0]),
      ],
      string.compare,
    )
  assert vault(bank) == [row([part.item_guid, 9, 0, 5, 1, 8, 0, 0])]

  // Inside the bank too.
  holds(bank, guid: 2001, item2: 9, tab: 1, slot: 0, count: 8)
  let #(_, news) =
    moved(moves(
      bank,
      member,
      WithinBank(
        item_guid: 2001,
        from: place(1, 0),
        to: place(1, 1),
        count: 2,
        onto_guid: None,
      ),
    ))
  let assert [BankCounted(1, 2001, 6), BankAdded(split)] = news
  assert split.item_guid != 2001 && split.stack_count == 2
  account_store_support.stop(bank.store)
}

pub fn guild_store_disband_mails_every_item_and_the_money_test() -> Nil {
  use <- owned_test.run(60_000)
  let mails =
    "select concat_ws(' ', recipient_id, kind, gift_credits, subject = '', sender_id is null)
     from character_mail order by mail_id"
  let in_mail =
    "select concat_ws(' ', count(*), count(distinct mail_id), max(position), count(distinct item_guid))
     from mail_item"
  list.each([#(640, 64), #(1, 1)], fn(one) {
    let #(stacks, letters) = one
    let bank = a_bank(pool_size: 2)
    let n = int.to_string(bank.number)
    write(
      bank.store,
      "insert into guild_bank_tab (guild_id, tab) select "
        <> n
        <> ", tab from generate_series(2, 4) tab",
    )
    write(
      bank.store,
      "insert into guild_bank_item (item_guid, guild_id, tab, slot, item2_id, stack_count,
       random_stats, charges, item_flags, durability_lost)
       select 5000 + line, "
        <> n
        <> ", line / 128, line % 128, 9, 1, 0, 0, 0, 0
       from generate_series(0, "
        <> int.to_string(stacks - 1)
        <> ") line",
    )
    write(bank.store, "update guild set bank_money = 700")
    let assert Error(_) =
      pog.query("delete from guild") |> pog.execute(bank.store.pool)
      as "a guild cannot go while its bank holds an item"
    assert asks(bank, bank.leader, store.Disband(bank.guild))
      == ForGuilds(store.GuildChanged(store.Disbanded(mailed: True)))
    let leader = int.to_string(bank.leader.number)
    assert guild_store_support.texts(bank.store, mails)
      == [
        leader <> " 13 700 t t",
        ..list.repeat(leader <> " 13 0 t t", letters - 1)
      ]
    assert guild_store_support.texts(bank.store, in_mail)
      == [
        row([stacks, letters, int.min(stacks, 10) - 1, stacks]),
      ]
    assert vault(bank) == []
    assert guild_store_support.texts(
        bank.store,
        "select count(*)::text from guild",
      )
      == ["0"]
    account_store_support.stop(bank.store)
  })
}

pub fn guild_store_kick_and_item_withdrawal_hold_in_both_orders_test() -> Nil {
  use <- owned_test.run(60_000)
  let setup = fn(pool_size) {
    let bank = a_bank(pool_size:)
    holds(bank, guid: 1001, item2: 9, tab: 0, slot: 0, count: 5)
    let assert [name] =
      guild_store_support.texts(
        bank.store,
        "select name from character where character_id = "
          <> int.to_string(bank.member.number),
      )
    #(bank, store.Kick(guild: bank.guild, name:))
  }
  let kicked = fn(answer) {
    case answer {
      ForGuilds(store.GuildNoted(store.MemberKicked(..), _)) -> True
      _ -> False
    }
  }
  let gone = refused(guild_result.NotInThatGuild)

  // The withdrawal first: both stand.
  let #(bank, kick) = setup(2)
  let _taken = moved(moves(bank, bank.member, takes(1001, 3)))
  assert kicked(asks(bank, bank.leader, kick))
  assert bags(bank) == [row([bank.member.number, 1001, 9, 3, 5, 0, 0, 0])]
  account_store_support.stop(bank.store)

  // The kick first: the withdrawal is refused and changes nothing.
  let #(bank, kick) = setup(2)
  assert kicked(asks(bank, bank.leader, kick))
  let before = tables(bank)
  assert moves(bank, bank.member, takes(1001, 3)) == gone
  assert tables(bank) == before
  account_store_support.stop(bank.store)

  // Both at once: the item is where the answer says it is.
  let #(bank, kick) = setup(4)
  let answered =
    guild_store_support.both(
      store: bank.store,
      first: request(bank, bank.leader, kick),
      second: request(bank, bank.member, move(bank, takes(1001, 3))),
    )
  assert list.any(answered, kicked)
  let took = !list.contains(answered, gone)
  assert #(bags(bank) != [], vault(bank) != []) == #(took, !took)
  account_store_support.stop(bank.store)
}

pub fn guild_store_disband_and_item_withdrawal_hold_in_both_orders_test() -> Nil {
  use <- owned_test.run(60_000)
  let setup = fn(pool_size) {
    let bank = a_bank(pool_size:)
    holds(bank, guid: 1001, item2: 9, tab: 0, slot: 0, count: 5)
    #(bank, store.Disband(bank.guild))
  }
  let disbanded = fn(mailed) {
    ForGuilds(store.GuildChanged(store.Disbanded(mailed:)))
  }
  let gone = refused(guild_result.NotInThatGuild)
  // Each mailed item with its letter's reader and its count.
  let mailed = fn(bank: Bank) {
    guild_store_support.texts(
      bank.store,
      "select concat_ws(' ', mail.recipient_id, item.item_guid, item.stack_count)
       from mail_item as item join character_mail as mail on mail.mail_id = item.mail_id
       order by item.item_guid",
    )
  }
  let in_bag = fn(bank: Bank) {
    #([row([bank.member.number, 1001, 9, 3, 5, 0, 0, 0])], [])
  }
  let in_mail = fn(bank: Bank) { #([], [row([bank.leader.number, 1001, 5])]) }

  // The withdrawal first: the disband mails no item.
  let #(bank, disband) = setup(2)
  let _taken = moved(moves(bank, bank.member, takes(1001, 3)))
  assert asks(bank, bank.leader, disband) == disbanded(False)
  assert #(bags(bank), mailed(bank)) == in_bag(bank)
  account_store_support.stop(bank.store)

  // The disband first: the withdrawal is refused and changes nothing.
  let #(bank, disband) = setup(2)
  assert asks(bank, bank.leader, disband) == disbanded(True)
  assert #(bags(bank), mailed(bank)) == in_mail(bank)
  let before = #(tables(bank), mailed(bank))
  assert moves(bank, bank.member, takes(1001, 3)) == gone
  assert #(tables(bank), mailed(bank)) == before
  account_store_support.stop(bank.store)

  // Both at once: the item is in the one place the answers say.
  let #(bank, disband) = setup(4)
  let answered =
    guild_store_support.both(
      store: bank.store,
      first: request(bank, bank.leader, disband),
      second: request(bank, bank.member, move(bank, takes(1001, 3))),
    )
  let took = !list.contains(answered, gone)
  assert list.contains(answered, disbanded(!took))
  assert #(bags(bank), mailed(bank))
    == case took {
      True -> in_bag(bank)
      False -> in_mail(bank)
    }
  assert vault(bank) == []
  account_store_support.stop(bank.store)
}

pub fn guild_store_withdrawal_to_a_taken_slot_is_refused_and_writes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let bank = a_bank(pool_size: 2)
  holds(bank, guid: 1001, item2: 9, tab: 0, slot: 0, count: 5)
  carries(bank, bank.member, stack(1002, 10, 3, 1))
  let before = tables(bank)
  // The connection holds the slot as empty, as after a grant it has not read.
  assert moves(bank, bank.member, takes(1001, 3))
    == refused(guild_result.CannotWithdrawBankItem)
  assert tables(bank) == before
  account_store_support.stop(bank.store)
}

// ---- repairs and the tax ----

/// A weapon in the character's bag, or worn, that has lost `lost` points of durability.
fn worn_item(
  bank: Bank,
  founder: Founder,
  guid guid: Int,
  location location: Int,
  slot slot: Int,
  lost lost: Int,
) -> Nil {
  let held = stack(guid, 13_176, slot, 1)
  carries(
    bank,
    founder,
    HeldItem(
      ..held,
      location:,
      words: store.ItemWords(..held.words, durability_lost: lost),
    ),
  )
}

fn repair(
  bank: Bank,
  worn: List(#(Int, Int)),
  cost cost: Int,
) -> store.GuildChange {
  store.PayRepair(
    guild: bank.guild,
    worn: list.map(worn, fn(item) {
      store.DurabilityChange(item_guid: item.0, lost: item.1)
    }),
    cost:,
  )
}

/// The wear of every item, the bank's money, the day's use and the repair log.
fn repair_tables(bank: Bank) -> List(List(String)) {
  list.map(
    [
      "select concat_ws(' ', item_guid, durability_lost) from character_item
       where item_guid > 900 order by item_guid",
      "select bank_money::text from guild",
      "select concat_ws(' ', character_id, money_taken, repair_spent, items_taken)
       from guild_bank_use order by character_id",
      "select concat_ws(' ', log, kind, character_id, amount, item2_id)
       from guild_bank_log order by entry_id",
    ],
    fn(query) { guild_store_support.texts(bank.store, query) },
  )
}

fn repaired(bank_money bank_money: Int, spent spent: Int) -> store.Answer {
  ForGuilds(
    store.GuildChanged(store.RepairPaid(
      bank_money:,
      own_use: store.BankUse(..store.no_bank_use, repair_spent: spent),
    )),
  )
}

/// A guild's repair makes the named items whole and takes the cost from the bank in one
/// transaction. An item the character does not have, or whose row has lost more than the asker
/// named (it was worn after the ask), changes nothing at all. A row that has lost less than
/// named is behind the connection (a death's wear is written with a later place save), and is
/// made whole.
pub fn guild_store_repair_makes_items_whole_and_charges_the_bank_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let bank = a_bank(pool_size: 2)
  write(bank.store, "update guild set bank_money = 1000")
  worn_item(bank, bank.leader, guid: 901, location: 1, slot: 0, lost: 10)
  worn_item(bank, bank.leader, guid: 902, location: 0, slot: 9, lost: 7)
  worn_item(bank, bank.leader, guid: 903, location: 1, slot: 1, lost: 4)
  worn_item(bank, bank.member, guid: 904, location: 1, slot: 0, lost: 3)
  let purse = fn() {
    guild_store_support.held_credits(bank.store, bank.leader.number)
  }
  let purse_before = purse()

  assert asks(bank, bank.leader, repair(bank, [#(901, 10), #(902, 7)], 300))
    == repaired(bank_money: 700, spent: 300)
  let leader = bank.leader.number
  assert repair_tables(bank)
    == [
      ["901 0", "902 0", "903 4", "904 3"],
      ["700"],
      [row([leader, 0, 300]) <> " {0,0,0,0,0}"],
      [row([11, 1, leader, 300, 0])],
    ]
  assert purse() == purse_before as "the purse pays nothing"

  let before = repair_tables(bank)
  let not_held = ForGuilds(store.GuildStackNotHeld)
  list.each(
    [
      #("one item more worn than named", [#(903, 3)]),
      #("an item of another character", [#(903, 4), #(904, 3)]),
      #("an item no one has", [#(903, 4), #(905, 1)]),
    ],
    fn(row) {
      let #(what, worn) = row
      assert asks(bank, bank.leader, repair(bank, worn, 100)) == not_held
        as what
      assert repair_tables(bank) == before as what
    },
  )

  // The row is behind what the connection holds.
  assert asks(bank, bank.leader, repair(bank, [#(903, 9)], 100))
    == repaired(bank_money: 600, spent: 400)
  account_store_support.stop(bank.store)
}

/// A take of `gain` looted credits by a member of a guild whose tax its connection saw on.
fn take(
  founder: Founder,
  held held: Int,
  gain gain: Int,
  guild guild: store.GuildId,
) -> store.Request {
  store.Items(store.TakeTaxedCredits(
    account_id: founder.account,
    character_id: founder.character,
    session_epoch: founder.epoch,
    held:,
    after: held + gain,
    guild:,
  ))
}

/// A take of looted money of a member whose guild has the tax on pays the purse 95 in 100 and
/// the bank the rest, both or neither. With the tax off, the member gone or the guild gone, the
/// purse gets all of it.
pub fn guild_store_taxed_loot_pays_purse_and_bank_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let bank = a_bank(pool_size: 2)
  let purse = fn(founder: Founder) {
    guild_store_support.held_credits(bank.store, founder.number)
  }
  let takes = fn(founder: Founder, held: Int, gain: Int, guild) {
    account_store_support.ask(
      store: bank.store,
      request: take(founder, held:, gain:, guild:),
    )
  }
  let set = fn(amount) { store.ForItems(store.CurrencySet(amount:)) }
  let banked = fn() {
    guild_store_support.count(bank.store, "select bank_money from guild")
  }
  // What a take of `gain` pays the purse and leaves in the bank.
  let pays = fn(founder, gain, guild, to_purse, in_bank, what: String) {
    let held = purse(founder)
    assert takes(founder, held, gain, guild) == set(held + to_purse) as what
    assert purse(founder) == held + to_purse as what
    assert banked() == in_bank as what
  }

  pays(bank.leader, 1000, bank.guild, 1000, 0, "the tax is off")
  write(bank.store, "update guild set flags = 1")
  pays(bank.leader, 1000, bank.guild, 950, 50, "the tax is on")
  pays(bank.member, 100, bank.guild, 95, 55, "a member's too")
  pays(bank.leader, 19, bank.guild, 19, 55, "too little for a part")
  pays(bank.leader, 1000, GuildId(bank.number + 1), 1000, 55, "no such guild")

  // Money the connection does not hold changes neither.
  let held = purse(bank.leader)
  assert takes(bank.leader, held + 1, 1000, bank.guild)
    == store.ForItems(store.ItemsNotSaved)
  assert #(purse(bank.leader), banked()) == #(held, 55)

  write(
    bank.store,
    "delete from guild_member where character_id = "
      <> int.to_string(bank.member.number),
  )
  pays(bank.member, 1000, bank.guild, 1000, 55, "no longer a member")

  // A bank that cannot hold the part takes none.
  write(bank.store, "update guild set bank_money = 9223372036854775807")
  pays(
    bank.leader,
    1000,
    bank.guild,
    1000,
    9_223_372_036_854_775_807,
    "a full bank",
  )
  account_store_support.stop(bank.store)
}

/// Two members spend the last of the bank at once: one repair is paid and the other refused,
/// whose items stay worn.
pub fn guild_store_two_repairs_of_the_last_money_pass_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let bank = a_bank(pool_size: 4)
  write(bank.store, "update guild set bank_money = 300")
  write(
    bank.store,
    "update guild_rank set bank_repair_limit = 9223372036854775807",
  )
  worn_item(bank, bank.leader, guid: 901, location: 1, slot: 0, lost: 10)
  worn_item(bank, bank.member, guid: 904, location: 1, slot: 0, lost: 3)
  let answered =
    guild_store_support.both(
      store: bank.store,
      first: request(bank, bank.leader, repair(bank, [#(901, 10)], 300)),
      second: request(bank, bank.member, repair(bank, [#(904, 3)], 300)),
    )
  let paid = repaired(bank_money: 0, spent: 300)
  let short = refused(guild_result.InsufficientMoneyInGuild)
  assert list.contains(answered, paid) && list.contains(answered, short)
  let assert [wear, ["0"], [_], [_]] = repair_tables(bank)
  assert wear == ["901 0", "904 3"] || wear == ["901 10", "904 0"]
  account_store_support.stop(bank.store)
}

/// A take that waits for the guild's row reads what the write before it committed: with the
/// tax turned off or the looter kicked the purse gets all of it, and money put in meanwhile
/// stays in the bank beside the tax.
pub fn guild_store_a_take_that_waits_for_the_guild_reads_its_new_tax_test() -> Nil {
  use <- owned_test.run(60_000)
  let bank = a_bank(pool_size: 4)
  let member = bank.member
  let purse = fn() {
    guild_store_support.held_credits(bank.store, member.number)
  }
  list.each(
    [
      #("the tax is turned off", "update guild set flags = 0", 1000, 0),
      #("a member puts 7 in", "update guild set bank_money = 7", 950, 57),
      #(
        "the looter is kicked",
        "delete from guild_member where character_id = "
          <> int.to_string(member.number),
        1000,
        0,
      ),
    ],
    fn(row) {
      let #(what, written, to_purse, in_bank) = row
      write(bank.store, "update guild set flags = 1, bank_money = 0")
      let held = purse()
      let answer =
        guild_store_support.asked_during_a_write(
          store: bank.store,
          writes: [written],
          request: take(member, held:, gain: 1000, guild: bank.guild),
        )
      let banked =
        guild_store_support.count(bank.store, "select bank_money from guild")
      assert answer == store.ForItems(store.CurrencySet(held + to_purse))
        as what
      assert #(purse(), banked) == #(held + to_purse, in_bank) as what
    },
  )
  account_store_support.stop(bank.store)
}
