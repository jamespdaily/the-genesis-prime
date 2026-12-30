//// The character's rule for the account inventory (`character_rule.step`, and the world entry
//// that sends the list), over the shared fixture tables. Expected values come from these places.
//// - `opcode.0x96d`, `opcode.0x975`, `opcode.0x97c`: the list, one new entry and one removed
////   entry; `opcode.0x96d.order`: the list comes before the currency totals.
//// - `opcode.0x966`: the list of currency totals; `opcode.0x967`: one currency's new total, which
////   the client shows as gained from the total it held (`AccountItem.accountCurrencyEnum.shown_total`).
//// - `opcode.0x970`: the answer is an operation and a result of
////   AccountItemLib.CodeEnumAccountOperation: 3 TakeItem; 0 Ok, 1 GenericFail, 8
////   InvalidAccountItem, 14 MaxEntitlementCount, 20 Prereq.
//// - `opcode.0x968`: the account's entitlements, an id and a count each; `opcode.0x973`: one
////   entitlement's new count.
//// - The server gives every account 74 once and, at the client's own 2 character slots, 0 of 12.
//// - Entitlement maxCount: 48 is 3, 49 is 1, 75 is 23.
//// - The AccountItem rows: 1 gives Item2 175 under prerequisite 22 (the player is alive), 2 an
////   entitlement, 5 an instant event, 10 names a prerequisite the server does not read, 22 is of
////   currency 1, 28 is claimable more than once (`AccountItem.flags.multiRedeem`), 62 names an
////   Item2 the client has no row for, 170 gives nothing, 180 gives Item2 83615, 591 an unlock item
////   whose set is GenericUnlockSet 112, 866 a prerequisite of type 241, 2485 and 2486 five and
////   seven of currency 14, 32 ten character slots (entitlement 12), 726 one of entitlement 48,
////   727 one of entitlement 49, 3084 entitlement 74 under Prerequisite 44563 (the count of 74 is
////   below 1) and 3085 entitlement 75 under 44564 (the count of 74 is at least 1 and of 75 below
////   10,000).
//// - Prerequisite 40550 passes off Worlds 3460, 1537 and 1634 (type 109); the character is saved
////   in World 3460.

import character/character_loot_support as loot
import character/character_take_support
import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/chat/dev_command
import genesis_prime/character/costume/costume
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/world_entry
import genesis_prime/data/message/account_item_entry.{
  type AccountItemEntry, AccountItemEntry,
}
import genesis_prime/data/message/account_item_take_request.{
  AccountItemTakeRequest,
}
import genesis_prime/data/message/account_operation_result.{
  type AccountOperationResult, AccountOperationResult,
}
import genesis_prime/data/table/id.{AccountItemId, Item2Id, Spell4BaseId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type HeldAccountCurrency, type HeldAccountItem, HeldAccountCurrency,
  HeldAccountEntitlement, HeldAccountItem,
}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/quest/prerequisite.{Fails, NotRead, Passes}
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/unit/unit_facts.{type Facts}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import gleam/option.{None}
import gleam/set
import shared/quest/prerequisite_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import support/friendship_support
import support/game_connection_support
import support/item_builder
import support/place_support
import support/planted_table.{Integer}
import tools/owned_test
import unit/life/player_life_support

const operation_take_item = 3

const result_ok = 0

const result_generic_fail = 1

const result_invalid_account_item = 8

const result_max_entitlement_count = 14

const result_prerequisite = 20

/// 27 Item_InventoryFull, the code the client's list of generic errors holds for a full bag.
const item_inventory_full = 27

const id_list = 0x096d

const id_added = 0x0975

const id_removed = 0x097c

const id_result = 0x0970

const id_currency_list = 0x0966

const id_items_added = 0x0111

const id_entitlements = 0x0968

const id_entitlement_changed = 0x0973

/// The entry id of the tests' one held item.
const entry = 41

/// The entry id of a second held item.
const second_entry = 42

/// A player of the shared tables whose account holds these entries and currency totals.
fn holding(
  items items: List(HeldAccountItem),
  currencies currencies: List(HeldAccountCurrency),
) -> #(State, Rules) {
  let #(player, rules) = driver.a_player_with(quests: [])
  #(with_held(player.character, items:, currencies:), rules)
}

fn with_held(
  state state: State,
  items items: List(HeldAccountItem),
  currencies currencies: List(HeldAccountCurrency),
) -> State {
  State(
    ..state,
    account_items: items,
    account_currencies: account_currency.from_held(held: currencies),
  )
}

fn stepped(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.after(ms: 1000),
    message:,
  )
}

/// The client's take of an entry, with the unit's facts when it arrived.
fn take(
  entry_id entry_id: Int,
  facts facts: Facts,
) -> character_message.Message {
  character_take_support.forwarded(
    intent: intent_character.AccountItemTake(request: AccountItemTakeRequest(
      entry_id:,
    )),
    facts:,
  )
}

fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.AccountItemsAnswer,
) -> #(State, List(Out)) {
  stepped(
    state:,
    rules:,
    message: character_message.Answered(
      outcome: character_ask.Answered(answer: store.ForAccountItems(answer:)),
    ),
  )
}

fn frames(outs outs: List(Out)) -> List(Frame) {
  driver.link_frames(outs:)
}

/// The frames a take settles with: the client's next frame waits for them.
fn settled(outs outs: List(Out)) -> List(Frame) {
  driver.settled_frames(outs:)
}

fn frame_ids(frames frames: List(Frame)) -> List(Int) {
  list.map(frames, fn(frame) { frame.message_id })
}

fn result(code code: Int) -> AccountOperationResult {
  AccountOperationResult(operation: operation_take_item, result: code)
}

fn results(frames frames: List(Frame)) -> List(AccountOperationResult) {
  world_entry_support.account_operation_results(frames:)
}

fn removed(frames frames: List(Frame)) -> List(Int) {
  list.map(world_entry_support.account_item_removals(frames:), fn(message) {
    message.entry_id
  })
}

/// The pairs of each 0x968 among the frames.
fn entitlement_lists(frames frames: List(Frame)) -> List(List(#(Int, Int))) {
  list.map(world_entry_support.account_entitlement_lists(frames:), fn(message) {
    list.map(message.entitlements, fn(held) {
      #(held.entitlement_id, held.count)
    })
  })
}

/// Each 0x973 among the frames as its entitlement and count.
fn entitlement_changes(frames frames: List(Frame)) -> List(#(Int, Int)) {
  list.map(
    world_entry_support.account_entitlement_changes(frames:),
    fn(message) { #(message.entitlement_id, message.count) },
  )
}

fn listed(entry_id entry_id: Int, account_item_id id: Int) -> AccountItemEntry {
  AccountItemEntry(
    entry_id:,
    account_item_id: id,
    field_3: 0,
    field_4: 0,
    realm_id: 0,
    character_id: 0,
  )
}

fn added(frames frames: List(Frame)) -> List(AccountItemEntry) {
  list.map(world_entry_support.account_item_additions(frames:), fn(message) {
    message.entry
  })
}

pub fn world_entry_sends_the_held_items_then_each_named_currency_total_and_the_entitlements_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let character =
    world_entry_support.character(class: 1, faction: 166, level: 3)
  let entered_holding = fn(items, currencies, entitlements) {
    let #(effects, state) =
      world_entry_support.entry_with_account_items(
        tables:,
        character:,
        account_items: items,
        account_currencies: currencies,
        account_entitlements: entitlements,
      )
    let sent =
      list.filter(world_entry_support.frames_of(effects:), fn(frame) {
        list.contains(
          [id_list, id_currency_list, id_entitlements],
          frame.message_id,
        )
      })
    let warnings =
      list.filter(effects, fn(effect) {
        case effect {
          world_entry.Warn(..) -> True
          _ -> False
        }
      })
    #(sent, state, list.length(warnings))
  }
  let entered = fn(items, currencies) { entered_holding(items, currencies, []) }
  let entries = fn(sent: List(Frame)) {
    let assert [sent_list] =
      world_entry_support.account_item_lists(frames: sent)
      as "one list is sent"
    sent_list.entries
  }

  // Nothing held: neither message, whatever the account holds of a currency.
  let #(sent, _, plain_warnings) =
    entered([], [HeldAccountCurrency(account_currency_type_id: 14, amount: 100)])
  assert sent == []

  // An item alone: the list and no total.
  let item = HeldAccountItem(entry_id: 11, account_item_id: 1)
  let #(sent, state, _) = entered([item], [])
  assert frame_ids(sent) == [id_list]
  assert entries(sent) == [listed(entry_id: 11, account_item_id: 1)]
  assert state.account_items == [item]

  // A currency item of a currency the account has no row of: the total 0 after the list.
  let coins = HeldAccountItem(entry_id: 12, account_item_id: 2485)
  let #(sent, _, _) = entered([item, coins], [])
  assert frame_ids(sent) == [id_list, id_currency_list]
  assert entries(sent)
    == [
      listed(entry_id: 11, account_item_id: 1),
      listed(entry_id: 12, account_item_id: 2485),
    ]
  assert world_entry_support.account_currency_totals(frames: sent)
    == [[#(14, 0)]]

  // Only the currencies a held item names, at the account's totals.
  let #(sent, _, _) =
    entered([coins], [
      HeldAccountCurrency(account_currency_type_id: 5, amount: 30),
      HeldAccountCurrency(account_currency_type_id: 14, amount: 100),
    ])
  assert world_entry_support.account_currency_totals(frames: sent)
    == [[#(14, 100)]]

  // A stored id the tables have no row of is left out of the list, with one warning.
  let lost = HeldAccountItem(entry_id: 13, account_item_id: 999_999)
  let #(sent, _, warnings) = entered([lost, item], [])
  assert entries(sent) == [listed(entry_id: 11, account_item_id: 1)]
  assert warnings == plain_warnings + 1

  // Entitlements and no item: the entitlements alone, each stored id in id order.
  let stored = [
    HeldAccountEntitlement(entitlement_id: 75, count: 2),
    HeldAccountEntitlement(entitlement_id: 48, count: 1),
  ]
  let #(sent, state, _) = entered_holding([], [], stored)
  assert frame_ids(sent) == [id_entitlements]
  assert entitlement_lists(sent) == [[#(48, 1), #(75, 2)]]
    as "and no entry for 12 or 74, which the character list's 0x968 gave"
  assert state.account_entitlements == dict.from_list([#(48, 1), #(75, 2)])

  // After the list and the totals. A stored count of a given id goes on top of what is given.
  let #(sent, _, _) =
    entered_holding([coins], [], [
      HeldAccountEntitlement(entitlement_id: 74, count: 1),
      HeldAccountEntitlement(entitlement_id: 12, count: 3),
    ])
  assert frame_ids(sent) == [id_list, id_currency_list, id_entitlements]
  assert entitlement_lists(sent) == [[#(12, 3), #(74, 2)]]
}

pub fn a_take_of_an_entitlement_item_sends_the_new_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let two = [
    HeldAccountItem(entry_id: entry, account_item_id: 727),
    HeldAccountItem(entry_id: second_entry, account_item_id: 727),
  ]
  let #(state, rules) = holding(items: two, currencies: [])
  let ids = [id_removed, id_entitlement_changed, id_result]
  let taken = fn(state, rules, entry_id, total) {
    let #(asked, outs) =
      stepped(state:, rules:, message: take(entry_id, facts_support.none()))
    let assert store.TakeAccountItem(
      keeps_entry:,
      grant: store.GrantedEntitlement(entitlement_id:, count:, most_stored:),
      ..,
    ) = driver.account_items_asked(outs:)
      as "an entitlement take asks for the entitlement"
    assert settled(outs:) == [] as "nothing is told before the store answers"
    let #(after, outs) =
      answered(
        state: asked,
        rules:,
        answer: store.AccountItemTaken(made: [], total: option.Some(total)),
      )
    #(after, settled(outs:), #(entitlement_id, count, most_stored, keeps_entry))
  }

  // Row 727, one claim: the entry leaves, the new count is told, then Ok.
  let #(after, sent, asked) = taken(state, rules, entry, 1)
  assert asked == #(49, 1, 1, False)
  assert frame_ids(sent) == ids
  assert entitlement_changes(sent) == [#(49, 1)]
  assert results(sent) == [result(result_ok)]
  assert after.account_items
    == [HeldAccountItem(entry_id: second_entry, account_item_id: 727)]
  assert after.account_entitlements == dict.from_list([#(49, 1)])
  // The second take sees the count the first one set: 49 is at its maxCount of 1.
  let #(_, outs) =
    stepped(
      state: after,
      rules:,
      message: take(second_entry, facts_support.none()),
    )
  assert friendship_support.asks_of(outs:) == []
  assert results(settled(outs:)) == [result(result_max_entitlement_count)]

  // What is given counts toward the count told and lowers what may be stored.
  let slot = [HeldAccountItem(entry_id: entry, account_item_id: 726)]
  let #(state, rules) = holding(items: slot, currencies: [])
  let given = Rules(..rules, given_entitlements: dict.from_list([#(48, 1)]))
  let #(_, sent, asked) = taken(state, given, entry, 1)
  assert asked == #(48, 1, 2, False)
  assert entitlement_changes(sent) == [#(48, 2)]

  // A multi-claim row keeps its entry and sends no 0x97C.
  fixture_tables.changes(
    edits: [#("AccountItem", 726, [#("flags", Integer(2))])],
    body: fn(planted) {
      let #(after, sent, asked) =
        taken(state, Rules(..rules, tables: planted), entry, 1)
      assert asked == #(48, 1, 3, True)
      assert frame_ids(sent) == [id_entitlement_changed, id_result]
      assert after.account_items == slot
    },
  )

  // Row 3085: its prerequisite asks for the realm bank unlock, which every account is given.
  let bank = [HeldAccountItem(entry_id: entry, account_item_id: 3085)]
  let #(state, rules) = holding(items: bank, currencies: [])
  let #(_, sent, asked) = taken(state, rules, entry, 1)
  assert asked == #(75, 1, 23, False)
  assert entitlement_changes(sent) == [#(75, 1)]
}

pub fn a_take_of_an_item_removes_the_entry_and_answers_ok_before_the_item_test() -> Nil {
  use <- owned_test.run(60_000)
  // The AccountItem, its Item2, whether the entry stays, and the frames of the saved take.
  let rows = [
    #(1, 175, False, [id_removed, id_result, id_items_added]),
    #(28, 7964, True, [id_result, id_items_added]),
  ]
  list.each(rows, fn(row) {
    let #(account_item_id, item2_id, keeps, ids) = row
    let item = HeldAccountItem(entry_id: entry, account_item_id:)
    let #(state, rules) = holding(items: [item], currencies: [])
    let #(asked, outs) =
      stepped(state:, rules:, message: take(entry, facts_support.none()))
    let assert store.TakeAccountItem(
      account_id:,
      character_id:,
      session_epoch:,
      entry_id:,
      keeps_entry:,
      grant: store.GrantedItem(placed:),
    ) = driver.account_items_asked(outs:)
      as "an item take asks for the item"
    assert account_id == rules.account_id
    assert character_id == state.character_id
    assert session_epoch == state.saves.session_epoch
    assert entry_id == entry
    assert keeps_entry == keeps
    assert placed.item2_id == Item2Id(item2_id)
    assert placed.grow == []
    let assert [new] = placed.make as "one new stack"
    assert frames(outs:) == [] && settled(outs:) == []
      as "nothing is told before the store answers"
    let made = [
      item_builder.made(
        item_guid: 9001,
        item2_id: Item2Id(item2_id),
        stack: new,
      ),
    ]
    let #(after, outs) =
      answered(
        state: asked,
        rules:,
        answer: store.AccountItemTaken(made:, total: option.None),
      )
    assert settled(outs:) == []
      as "the client's next frame waits for the unit to hold the item"
    let #(after, outs) = driver.applied_each(state: after, rules:, outs:)
    assert frame_ids(settled(outs:)) == ids
    assert results(settled(outs:)) == [result(result_ok)]
    assert removed(settled(outs:))
      == case keeps {
        True -> []
        False -> [entry]
      }
    assert after.account_items
      == case keeps {
        True -> [item]
        False -> []
      }
    assert list.any(after.items, fn(held) { held.item_guid == 9001 })
  })
}

pub fn a_take_of_a_currency_item_sends_the_old_total_before_the_new_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = HeldAccountItem(entry_id: entry, account_item_id: 2485)
  let second = HeldAccountItem(entry_id: second_entry, account_item_id: 2486)
  let #(state, rules) =
    holding(items: [first, second], currencies: [
      HeldAccountCurrency(account_currency_type_id: 14, amount: 100),
    ])
  let ids = [id_removed, id_currency_list, 0x0967, id_result]

  let #(asked, outs) =
    stepped(state:, rules:, message: take(entry, facts_support.none()))
  let assert store.TakeAccountItem(
    keeps_entry: False,
    grant: store.GrantedCurrency(account_currency_type_id: 14, amount: 5),
    ..,
  ) = driver.account_items_asked(outs:)
    as "row 2485 gives 5 of currency 14"
  // The store's total, not the rule's older one, is what is told: another character of the
  // account added to it.
  let #(after, outs) =
    answered(
      state: asked,
      rules:,
      answer: store.AccountItemTaken(made: [], total: option.Some(205)),
    )
  assert frame_ids(settled(outs:)) == ids
  assert world_entry_support.account_currency_totals(frames: settled(outs:))
    == [[#(14, 200)]]
  assert list.contains(
    settled(outs:),
    account_currency.total_frame(account_currency_type_id: 14, total: 205),
  )
  assert after.account_items == [second]

  let #(asked, outs) =
    stepped(
      state: after,
      rules:,
      message: take(second_entry, facts_support.none()),
    )
  let assert store.TakeAccountItem(
    grant: store.GrantedCurrency(account_currency_type_id: 14, amount: 7),
    ..,
  ) = driver.account_items_asked(outs:)
    as "row 2486 gives 7 of currency 14"
  let #(after, outs) =
    answered(
      state: asked,
      rules:,
      answer: store.AccountItemTaken(made: [], total: option.Some(212)),
    )
  assert world_entry_support.account_currency_totals(frames: settled(outs:))
    == [[#(14, 205)]]
  assert account_currency.held(
      account_currencies: after.account_currencies,
      account_currency_type_id: 14,
    )
    == 212
  assert after.account_items == []
}

pub fn a_take_the_server_refuses_asks_the_store_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(full, rules) = loot.a_player_with_full_bags(quests: [])
  let alive = facts_support.none()
  let dead =
    shown.facts(
      picture: dict.new(),
      addresses: dict.new(),
      life: player_life_support.dead(),
      control: facts_support.free(),
      place: game_connection_support.entry_place(),
      own_unit_id: facts_support.own_unit_id,
      now_ms: 0,
    )
  let refused = fn(
    rules: Rules,
    account_item_id: Int,
    entry_id: Int,
    unlocks: List(Int),
    facts: Facts,
  ) {
    let held = [HeldAccountItem(entry_id: entry, account_item_id:)]
    let state =
      State(
        ..with_held(full.character, items: held, currencies: []),
        generic_unlocks: set.from_list(unlocks),
      )
    let #(after, outs) = stepped(state:, rules:, message: take(entry_id, facts))
    assert friendship_support.asks_of(outs:) == []
      as "a refused take asks the store nothing"
    #(after, settled(outs:))
  }

  // An entry the account does not hold: the result, then the client drops the row it showed.
  let #(_, sent) = refused(rules, 1, 999, [], alive)
  assert frame_ids(sent) == [id_result, id_removed]
  assert results(sent) == [result(result_invalid_account_item)]
  assert removed(sent) == [999]

  // Each row, the facts of the unit, and the result. The bags are full, so no refusal is a
  // matter of room.
  let rows = [
    #(2, alive, result_generic_fail),
    #(5, alive, result_generic_fail),
    #(22, alive, result_generic_fail),
    #(62, alive, result_generic_fail),
    #(170, alive, result_generic_fail),
    #(10, alive, result_prerequisite),
    #(866, alive, result_prerequisite),
    #(1, dead, result_prerequisite),
    // Character slots; then the unlock of the realm bank, whose prerequisite asks that the
    // account hold none, and every account is given one.
    #(32, alive, result_generic_fail),
    #(3084, alive, result_prerequisite),
  ]
  list.each(rows, fn(row) {
    let #(account_item_id, facts, code) = row
    let #(after, sent) = refused(rules, account_item_id, entry, [], facts)
    assert frame_ids(sent) == [id_result] as "one result and nothing else"
    assert results(sent) == [result(code)]
    assert after.account_items
      == [HeldAccountItem(entry_id: entry, account_item_id:)]
  })

  // An entitlement at its maxCount, by the stored count or by the given one.
  let at_the_cap = fn(rules: Rules, stored) {
    let held = [HeldAccountItem(entry_id: entry, account_item_id: 727)]
    let state =
      State(
        ..with_held(full.character, items: held, currencies: []),
        account_entitlements: dict.from_list(stored),
      )
    let #(_, outs) = stepped(state:, rules:, message: take(entry, alive))
    assert friendship_support.asks_of(outs:) == []
    results(settled(outs:))
  }
  assert at_the_cap(rules, [#(49, 1)]) == [result(result_max_entitlement_count)]
  assert at_the_cap(
      Rules(..rules, given_entitlements: dict.from_list([#(49, 1)])),
      [],
    )
    == [result(result_max_entitlement_count)]

  // Fortune Coins (currency 5) while the account holds entitlement 49.
  fixture_tables.changes(
    edits: [#("AccountItem", 2485, [#("accountCurrencyEnum", Integer(5))])],
    body: fn(planted) {
      let held = [HeldAccountItem(entry_id: entry, account_item_id: 2485)]
      let #(free, free_rules) = holding(items: held, currencies: [])
      let taken_holding = fn(stored) {
        let #(_, outs) =
          stepped(
            state: State(..free, account_entitlements: dict.from_list(stored)),
            rules: Rules(..free_rules, tables: planted),
            message: take(entry, alive),
          )
        outs
      }
      let assert store.TakeAccountItem(..) =
        driver.account_items_asked(outs: taken_holding([]))
      let refused = taken_holding([#(49, 1)])
      assert friendship_support.asks_of(outs: refused) == []
      assert results(settled(outs: refused)) == [result(result_generic_fail)]
    },
  )

  // A row the server takes, with no room: the answer a full bag gives everywhere.
  let #(_, sent) = refused(rules, 180, entry, [], alive)
  assert sent
    == [character_frame.generic_error_frame(code: item_inventory_full)]

  // An unlock item whose whole set the account holds is refused; with another entry held it
  // is taken. Set 112 holds the one entry 112, and a set of more fails the load
  // (`generic_unlock`), so no set is partly held.
  let #(_, sent) = refused(rules, 591, entry, [112], alive)
  assert results(sent) == [result(result_generic_fail)]
  let coins = [HeldAccountItem(entry_id: entry, account_item_id: 591)]
  let #(free, free_rules) = holding(items: coins, currencies: [])
  let #(_, outs) =
    stepped(
      state: State(..free, generic_unlocks: set.from_list([12])),
      rules: free_rules,
      message: take(entry, alive),
    )
  let assert store.TakeAccountItem(..) = driver.account_items_asked(outs:)

  // A dye condition is judged on the unlocks the account holds: comparison 2 passes while the
  // dye of ramp 10, which entry 66 unlocks, is not held.
  fixture_tables.changes(
    edits: [
      #("AccountItem", 180, [#("prerequisiteId", Integer(40_550))]),
      #("Prerequisite", 40_550, [
        #("prerequisiteTypeId0", Integer(245)),
        #("prerequisiteTypeId1", Integer(0)),
        #("prerequisiteTypeId2", Integer(0)),
        #("objectId0", Integer(10)),
      ]),
    ],
    body: fn(planted) {
      let held = [HeldAccountItem(entry_id: entry, account_item_id: 180)]
      let #(free, free_rules) = holding(items: held, currencies: [])
      let taken_with = fn(unlocks) {
        let #(_, outs) =
          stepped(
            state: State(..free, generic_unlocks: set.from_list(unlocks)),
            rules: Rules(..free_rules, tables: planted),
            message: take(entry, alive),
          )
        outs
      }
      let assert store.TakeAccountItem(..) =
        driver.account_items_asked(outs: taken_with([12]))
      let refused = taken_with([66])
      assert friendship_support.asks_of(outs: refused) == []
      assert results(settled(outs: refused)) == [result(result_prerequisite)]
    },
  )

  // The same for a costume item: its row asks that the look is not unlocked yet (type 275,
  // comparison 2), so the server refuses a take that a client asks for all the same.
  fixture_tables.changes(
    edits: [
      #("AccountItem", 180, [#("prerequisiteId", Integer(40_550))]),
      #("Prerequisite", 40_550, [
        #("prerequisiteTypeId0", Integer(275)),
        #("prerequisiteTypeId1", Integer(0)),
        #("prerequisiteTypeId2", Integer(0)),
        #("objectId0", Integer(77_686)),
      ]),
    ],
    body: fn(planted) {
      let held = [HeldAccountItem(entry_id: entry, account_item_id: 180)]
      let #(free, free_rules) = holding(items: held, currencies: [])
      let taken_with = fn(looks) {
        let wardrobe =
          costume.Wardrobe(..free.wardrobe, looks: set.from_list(looks))
        let #(_, outs) =
          stepped(
            state: State(..free, wardrobe:),
            rules: Rules(..free_rules, tables: planted),
            message: take(entry, alive),
          )
        outs
      }
      let assert store.TakeAccountItem(..) =
        driver.account_items_asked(outs: taken_with([]))
      let refused = taken_with([77_686])
      assert friendship_support.asks_of(outs: refused) == []
      assert results(settled(outs: refused)) == [result(result_prerequisite)]
    },
  )

  // A prerequisite on the world is judged on where the unit stands, not on where the
  // character entered.
  use planted <- fixture_tables.changed(table: "AccountItem", id: 180, with: [
    #("prerequisiteId", Integer(40_550)),
  ])
  let held = [HeldAccountItem(entry_id: entry, account_item_id: 180)]
  let #(free, free_rules) = holding(items: held, currencies: [])
  let free_rules = Rules(..free_rules, tables: planted)
  let elsewhere =
    unit_facts.Facts(
      ..alive,
      place: place_support.at(
        world_id: 870,
        world_zone_id: 1411,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
    )
  let #(_, outs) =
    stepped(state: free, rules: free_rules, message: take(entry, elsewhere))
  let assert store.TakeAccountItem(..) = driver.account_items_asked(outs:)
  let #(_, outs) =
    stepped(state: free, rules: free_rules, message: take(entry, alive))
  assert friendship_support.asks_of(outs:) == []
  assert results(settled(outs:)) == [result(result_prerequisite)]
}

pub fn a_refused_take_answer_from_the_store_changes_nothing_but_a_gone_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  let asked_for = fn(account_item_id: Int) {
    let item = HeldAccountItem(entry_id: entry, account_item_id:)
    let #(state, rules) = holding(items: [item], currencies: [])
    let #(asked, outs) =
      stepped(state:, rules:, message: take(entry, facts_support.none()))
    let assert store.TakeAccountItem(..) = driver.account_items_asked(outs:)
    #(asked, rules)
  }

  // Another login took the entry: it leaves the list, and nothing is given.
  let #(asked, rules) = asked_for(1)
  let #(after, outs) =
    answered(
      state: asked,
      rules:,
      answer: store.AccountItemGone(total: option.None),
    )
  assert frame_ids(settled(outs:)) == [id_result, id_removed]
  assert results(settled(outs:)) == [result(result_invalid_account_item)]
  assert removed(settled(outs:)) == [entry]
  assert after.account_items == []
  assert after.items == asked.items

  // A gone currency item: the total the account holds now is told as well.
  let #(asked, rules) = asked_for(2485)
  let #(after, outs) =
    answered(
      state: asked,
      rules:,
      answer: store.AccountItemGone(total: option.Some(100)),
    )
  assert frame_ids(settled(outs:)) == [id_result, id_removed, id_currency_list]
  assert world_entry_support.account_currency_totals(frames: settled(outs:))
    == [[#(14, 100)]]
  assert account_currency.held(
      account_currencies: after.account_currencies,
      account_currency_type_id: 14,
    )
    == 100

  // The store found the entitlement at its cap, or the entry gone: the stored count it answers
  // is kept, and the client is sent the count it stands for, given plus stored, in a 0x968. A
  // count of 0 is none to tell.
  let #(asked, rules) = asked_for(726)
  let #(after, outs) =
    answered(state: asked, rules:, answer: store.AccountItemOverCap(stored: 3))
  assert frame_ids(settled(outs:)) == [id_result, id_entitlements]
  assert results(settled(outs:)) == [result(result_max_entitlement_count)]
  assert entitlement_lists(settled(outs:)) == [[#(48, 3)]]
  assert after.account_items == asked.account_items
  assert after.account_entitlements == dict.from_list([#(48, 3)])
  let given = Rules(..rules, given_entitlements: dict.from_list([#(48, 1)]))
  let #(after, outs) =
    answered(
      state: asked,
      rules: given,
      answer: store.AccountItemGone(total: option.Some(2)),
    )
  assert frame_ids(settled(outs:)) == [id_result, id_removed, id_entitlements]
  assert entitlement_lists(settled(outs:)) == [[#(48, 3)]]
  assert after.account_items == []
  assert after.account_entitlements == dict.from_list([#(48, 2)])
  let #(after, outs) =
    answered(
      state: asked,
      rules:,
      answer: store.AccountItemGone(total: option.Some(0)),
    )
  assert frame_ids(settled(outs:)) == [id_result, id_removed]
  assert after.account_entitlements == dict.new()

  // A later login of the character, a stack that changed, or a row the database refused: the
  // connection ends, as for a daily login claim.
  let answers = [
    store.AccountItemNotSaved,
    store.AccountItemSaveRefused(constraint: "item_pkey"),
  ]
  list.each(answers, fn(answer) {
    let #(asked, rules) = asked_for(1)
    let #(_, outs) = answered(state: asked, rules:, answer:)
    assert driver.ends(outs:)
    assert frames(outs:) == [] && settled(outs:) == []
  })
}

pub fn a_new_held_item_in_the_world_is_sent_as_0x975_with_its_true_currency_total_test() -> Nil {
  use <- owned_test.run(60_000)
  // A daily login claim of a day whose reward is held for the account.
  let #(state, rules) = holding(items: [], currencies: [])
  let #(state, _) =
    stepped(
      state: State(..state, daily_login: store.no_daily_login),
      rules:,
      message: character_message.DailyLoginEntered,
    )
  let #(asked, outs) =
    stepped(state:, rules:, message: character_message.DailyLoginRequested)
  let assert [
    Ask(request: store.Items(store.ClaimDailyLogin(daily_login:, ..)), ..),
  ] = friendship_support.asks_of(outs:)
    as "the claim asks the store"
  let held = HeldAccountItem(entry_id: 31, account_item_id: 180)
  let #(after, outs) =
    stepped(
      state: asked,
      rules:,
      message: character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForItems(
            answer: store.DailyLoginClaimed(
              made: [],
              daily_login:,
              held_items: [held],
              account_currencies: [],
            ),
          ),
        ),
      ),
    )
  assert driver.written_ids(outs:) == [id_added, 0x096e, id_result]
  assert added(frames(outs:)) == [listed(entry_id: 31, account_item_id: 180)]
  assert after.account_items == [held]

  // The development command's entry, of a currency item: its total follows.
  let #(state, rules) = holding(items: [], currencies: [])
  let #(asked, outs) =
    stepped(
      state:,
      rules:,
      message: character_message.AccountItemGiven(account_item_id: 2485),
    )
  assert driver.account_items_asked(outs:)
    == store.AddAccountItem(account_id: rules.account_id, account_item_id: 2485)
  let held = HeldAccountItem(entry_id: entry, account_item_id: 2485)
  let #(after, outs) =
    answered(
      state: asked,
      rules:,
      answer: store.AccountItemAdded(held:, account_currencies: [
        HeldAccountCurrency(account_currency_type_id: 14, amount: 0),
      ]),
    )
  assert driver.written_ids(outs:) == [id_added, id_currency_list]
  assert added(frames(outs:))
    == [listed(entry_id: entry, account_item_id: 2485)]
  assert world_entry_support.account_currency_totals(frames: frames(outs:))
    == [[#(14, 0)]]
  assert after.account_items == [held]
}

pub fn a_contract_choice_of_an_account_item_goes_to_the_account_inventory_test() -> Nil {
  use <- owned_test.run(60_000)
  use planted <- fixture_tables.changed(
    table: "RewardTrackRewards",
    id: 69,
    with: [
      #("rewardTrackRewardTypeEnum02", Integer(1)),
      #("rewardChoiceId02", Integer(2486)),
    ],
  )
  let #(full, rules) = loot.a_player_with_full_bags(quests: [])
  let rules = Rules(..rules, tables: planted)
  let state =
    State(..full.character, reward_tracks: [
      store.HeldRewardTrack(reward_track_id: 5, points: 5000, claimed_mask: 0),
    ])
  let #(asked, outs) =
    stepped(
      state:,
      rules:,
      message: character_message.RewardTrackClaimRequested(
        reward_id: 69,
        choice_index: 2,
      ),
    )
  let assert [
    Ask(
      request: store.Items(store.ClaimRewardTrack(
        row:,
        reward: store.TrackAccountItem(account_item_id: 2486),
        credits_after: 2_500_000,
        ..,
      )),
      ..,
    ),
  ] = friendship_support.asks_of(outs:)
    as "the choice asks the store for an entry, with no room in the bags"
  let held = HeldAccountItem(entry_id: 51, account_item_id: 2486)
  let #(after, outs) =
    stepped(
      state: asked,
      rules:,
      message: character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForItems(
            answer: store.RewardTrackClaimed(
              made: [],
              credits: 2_500_000,
              row:,
              held_items: [held],
              account_currencies: [
                HeldAccountCurrency(account_currency_type_id: 14, amount: 0),
              ],
            ),
          ),
        ),
      ),
    )
  assert driver.written_ids(outs:)
    == [id_added, id_currency_list, 0x0919, 0x00dd, 0x07d5]
  assert after.account_items == [held]
}

pub fn account_unlock_prerequisites_are_read_from_what_the_account_holds_test() -> Nil {
  use <- owned_test.run(60_000)
  // Type 190, a pet flair unlocked: comparison 1 asks that it is, comparison 2 that it is not,
  // and any other comparison fails. The server stores no flair's unlock, so none is held. Type
  // 275, a costume look unlocked, is read from the account's looks (`look_prerequisite_test`).
  let subject = prerequisite_support.of_player(prerequisite_support.player())
  assert prerequisite_support.comparisons(
      type_id: 190,
      object_id: 1,
      value: 0,
      subject:,
    )
    == [Fails, Passes, Fails, Fails, Fails, Fails]
  list.each([190, 275], fn(type_id) {
    assert !list.contains(prerequisite_support.unread_types(), type_id)
  })

  // Type 273, the player's count of an entitlement: six comparisons of the count with the
  // value. A check with no copy of the counts, as the unit's side makes, leaves it not read.
  let counting = fn(counts) { prerequisite_support.entitled(subject:, counts:) }
  assert prerequisite_support.comparisons(
      type_id: 273,
      object_id: 48,
      value: 2,
      subject: counting([#(48, 2)]),
    )
    == [Passes, Fails, Fails, Passes, Fails, Passes]
  assert prerequisite_support.comparisons(
      type_id: 273,
      object_id: 75,
      value: 1,
      subject: counting([#(48, 2)]),
    )
    == [Fails, Passes, Fails, Fails, Passes, Passes]
    as "an entitlement the account holds none of counts 0"
  assert prerequisite_support.comparisons(
      type_id: 273,
      object_id: 48,
      value: 2,
      subject:,
    )
    == list.repeat(NotRead(prerequisite_type: 273), 6)

  // The character's checks count what is given plus what is stored.
  fixture_tables.changes(
    edits: [
      #("AccountItem", 726, [#("prerequisiteId", Integer(44_563))]),
      #("Prerequisite", 44_563, [
        #("prerequisiteComparisonId0", Integer(4)),
        #("objectId0", Integer(48)),
        #("value0", Integer(2)),
      ]),
    ],
    body: fn(planted) {
      let held = [HeldAccountItem(entry_id: entry, account_item_id: 726)]
      let #(free, free_rules) = holding(items: held, currencies: [])
      let free_rules =
        Rules(
          ..free_rules,
          tables: planted,
          given_entitlements: dict.from_list([#(48, 1)]),
        )
      let asks = fn(stored) {
        let #(_, outs) =
          stepped(
            state: State(..free, account_entitlements: dict.from_list(stored)),
            rules: free_rules,
            message: take(entry, facts_support.none()),
          )
        friendship_support.asks_of(outs:) != []
      }
      assert !asks([])
      assert asks([#(48, 1)])
    },
  )
}

pub fn an_account_item_line_adds_a_held_item_or_refuses_an_unknown_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding(items: [], currencies: [])
  let on = Rules(..rules, dev_commands: True)
  let said = fn(rules: Rules, text: String) {
    let #(_, outs) =
      stepped(
        state:,
        rules:,
        message: driver.said_by_the_player(chat_channel.Say, 0, text),
      )
    outs
  }
  let runs = fn(outs: List(Out)) {
    list.filter_map(outs, fn(out) {
      case out {
        character_out.RunCommand(command:) -> Ok(command)
        _ -> Error(Nil)
      }
    })
  }
  assert runs(said(on, "!account-item 180"))
    == [dev_command.AddAccountItem(account_item_id: AccountItemId(180))]
  let unknown = said(on, "!account-item 999999")
  assert runs(unknown) == []
  assert driver.system_lines(outs: unknown)
    == ["!account-item 999999 names no AccountItem row"]
  assert runs(said(rules, "!account-item 180")) == []

  let #(_, outs) =
    stepped(
      state:,
      rules: on,
      message: character_message.AccountItemGiven(account_item_id: 180),
    )
  assert driver.account_items_asked(outs:)
    == store.AddAccountItem(account_id: rules.account_id, account_item_id: 180)
}

/// An item taken from the account inventory is soulbound (item flags bit 0), and joins no
/// unbound stack of its Item2: AccountItem 28 is Item2 7964.
pub fn an_item_taken_from_the_account_inventory_is_soulbound_test() -> Nil {
  use <- owned_test.run(60_000)
  let item = HeldAccountItem(entry_id: entry, account_item_id: 28)
  let #(state, rules) = holding(items: [item], currencies: [])
  let held = fn(item_flags) {
    store.HeldItem(
      ..item_builder.held_item(),
      item_guid: 9002,
      item2_id: Item2Id(7964),
      location: 1,
      stack_count: 1,
      words: store.ItemWords(..store.plain_words, item_flags:),
    )
  }
  let placed = fn(items) {
    let #(_, outs) =
      stepped(
        state: State(..state, items:),
        rules:,
        message: take(entry, facts_support.none()),
      )
    let assert store.TakeAccountItem(grant: store.GrantedItem(placed:), ..) =
      driver.account_items_asked(outs:)
      as "an item take asks for the item"
    placed
  }

  let assert [new] = placed([]).make as "one new stack"
  assert new.words.item_flags == 1
  // Beside an unbound stack with room, a stack of its own.
  let beside = placed([held(0)])
  assert beside.grow == []
  let assert [new] = beside.make as "one new stack"
  assert new.words.item_flags == 1
  // Beside a bound stack with room, into that stack.
  let onto = placed([held(1)])
  assert onto.make == []
  let assert [_] = onto.grow as "the bound stack grows"
  Nil
}

/// AccountItem 14 gives Item2 41024, the item of the mount Spell4 66663 (Spell4Base 44433),
/// under Prerequisite 33307, one of whose conditions is that the character does not hold that
/// ability.
pub fn an_account_item_for_a_known_mount_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let item = HeldAccountItem(entry_id: entry, account_item_id: 14)
  let #(state, rules) = holding(items: [item], currencies: [])
  let #(_, outs) =
    stepped(state:, rules:, message: take(entry, facts_support.none()))
  let assert store.TakeAccountItem(..) = driver.account_items_asked(outs:)
    as "a character that does not know the mount takes the item"
  let known =
    State(..state, collected: [
      ability_book.Collected(
        spell4_id: 66_663,
        position: 0,
        base: Spell4BaseId(44_433),
        kind: ability_book.Mount,
        ends_at_unix_ms: None,
      ),
    ])
  let #(_, outs) =
    stepped(state: known, rules:, message: take(entry, facts_support.none()))
  assert results(settled(outs:)) == [result(result_prerequisite)]
}
