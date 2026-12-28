//// A resource conversion (0x00D7) through the character's rule: what it asks the store to
//// save, what it tells the client once saved and what it refuses. Expected values come from
//// these places.
//// - `0x1404ab150`: the amount is rounded down to whole turns of the row's sourceCount and
////   must make at least one; types 0 and 1 count the item in the bags alone, type 3 the
////   account currency, type 4 the character currency; every type needs the surcharge times
////   the turns.
//// - ResourceConversion rows: 18 (1 of Item2 6998 for 20 of faction 260), 44 (30 of Item2
////   42569 for 1 of Item2 50719), 46 (1 of account currency 14 for 50 of faction 1323), 60
////   (Item2 81325 into itself), 85 (200 of currency 11 for 200 of currency 13, with 5 of
////   account currency 9, needing no creature: `ResourceConversion.flags`).
//// - Item2 42569 stacks to 200 and 50719 to 30; CurrencyType 11 to 14 have no cap.
//// - Faction2Relationship 2679: faction 1323 starts at level 5 for an Exile, a standing of 0
////   (`0x1407a2950`); 811 does the same for faction 260.
//// - `Item.CodeEnumItemUpdateReason`: 12 is ResourceConversion. `opcode.0x967`,
////   `opcode.0x919`, `opcode.0x1a5`: the new account currency total, the new currency total
////   and the faction's change.
//// - `GameLib.CodeEnumGenericError`: 2 Item_PlayerBusy, 5 DbFailure, 27 Item_InventoryFull.

import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/character
import genesis_prime/character/character_settings.{Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/item/inventory
import genesis_prime/character/message as character_message
import genesis_prime/character/reputation_standing
import genesis_prime/data/message/client_request
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/reputation_changed
import genesis_prime/data/message/trade_asked
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{
  AccountCurrencySpend, CurrencyChange, HeldAccountCurrency, HeldCurrency,
  ReputationChange, SoldStack,
}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import support/character_rule_driver_support as driver
import support/conversion_support as converters
import support/fixture_tables
import support/guilds_rule_support as guilds
import support/mail_support
import support/path_unlock_support
import support/place_support
import support/planted_table.{Integer}
import support/vendor_support
import tools/owned_test

/// The reason of the item frames of a conversion.
const reason = 12

const opcode_item_added = 0x0111

const opcode_item_removed = 0x0148

const opcode_item_count_changed = 0x017F

const opcode_reputation_changed = 0x01A5

/// An item change the client is told.
type Told {
  Counted(guid: Int, count: Int, reason: Int)
  Removed(guid: Int, reason: Int)
  Added(item2: Int, count: Int, reason: Int)
  Reputation(faction: Int, delta: Int)
}

/// The item and reputation changes among the frames, in order.
fn told(frames frames: List(Frame)) -> List(Told) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      id if id == opcode_item_count_changed -> {
        let assert Ok(message) = item_count_changed.decode(frame.body)
        Ok(Counted(
          guid: message.item_guid,
          count: message.count,
          reason: message.reason,
        ))
      }
      id if id == opcode_item_removed -> {
        let assert Ok(message) = item_removed.decode(frame.body)
        Ok(Removed(guid: message.item_guid, reason: message.reason))
      }
      id if id == opcode_item_added -> {
        let assert Ok(message) = item_added.decode(frame.body)
        Ok(Added(
          item2: message.held_item.item.item_id,
          count: message.held_item.item.stack_count,
          reason: message.held_item.reason,
        ))
      }
      id if id == opcode_reputation_changed -> {
        let assert Ok(message) = reputation_changed.decode(frame.body)
        Ok(Reputation(faction: message.faction_id, delta: message.delta))
      }
      _ -> Error(Nil)
    }
  })
}

/// The frame's delta of a gain of `amount`.
fn gained(faction faction: Int, amount amount: Float) -> Told {
  Reputation(faction:, delta: float32.to_bits(value: amount))
}

fn notes(count count: Int) -> store.HeldItem {
  converters.stack(guid: 1, item2_id: 6998, location: 1, bag_index: 0, count:)
}

fn patterns(location location: Int, count count: Int) -> store.HeldItem {
  converters.stack(guid: 1, item2_id: 42_569, location:, bag_index: 0, count:)
}

/// The stack of Item2 `item2_id` the store made.
fn made(item2_id item2_id: Int, count count: Int) -> store.HeldItem {
  converters.stack(guid: 500, item2_id:, location: 1, bag_index: 1, count:)
}

fn holding(items items: List(store.HeldItem)) -> converters.Held {
  converters.Held(..converters.nothing(), items:)
}

fn holding_tokens(amount amount: Int) -> converters.Held {
  converters.Held(..converters.nothing(), account_currencies: [
    HeldAccountCurrency(account_currency_type_id: 14, amount:),
  ])
}

/// The essences of row 85 and the units of its surcharge.
fn holding_essence(essence essence: Int, units units: Int) -> converters.Held {
  converters.Held(
    ..converters.nothing(),
    currencies: [HeldCurrency(currency_type_id: 11, amount: essence)],
    account_currencies: [
      HeldAccountCurrency(account_currency_type_id: 9, amount: units),
    ],
  )
}

/// The window of the creature that converts items into items (rows of type 0, row 44).
fn at_items(
  held held: converters.Held,
) -> #(character.State, character_settings.Rules, Facts) {
  converters.at_the_window(
    held:,
    creature_id: converters.item_to_item_converter,
    kind: converters.convert_item_kind,
  )
}

/// The window of the creature that converts items into reputation (row 18).
fn at_loftite(
  held held: converters.Held,
) -> #(character.State, character_settings.Rules, Facts) {
  converters.at_the_window(
    held:,
    creature_id: converters.item_to_reputation_converter,
    kind: converters.convert_rep_kind,
  )
}

/// The window of the creature that converts account currency into reputation (row 46).
fn at_tokens(
  held held: converters.Held,
) -> #(character.State, character_settings.Rules, Facts) {
  converters.at_the_window(
    held:,
    creature_id: converters.note_to_reputation_converter,
    kind: converters.convert_rep_kind,
  )
}

/// Nothing is asked of the store, and the refusal is logged.
fn refused(
  state state: character.State,
  rules rules: character_settings.Rules,
  message message: character_message.Message,
  case_ case_: String,
) -> Nil {
  let #(after, outs) = driver.steps(state:, rules:, messages: [message])
  assert converters.saves(outs:) == [] as case_
  assert driver.warnings(outs:) != [] as case_
  assert after.items == state.items as case_
}

pub fn a_conversion_the_window_would_not_send_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = holding([patterns(location: 1, count: 30)])

  let #(state, rules) = converters.entered(held:)
  let near =
    converters.facts(creature_id: converters.item_to_item_converter, gap: 1.0)
  refused(
    state:,
    rules:,
    message: converters.convert(conversion_id: 44, amount: 30, facts: near),
    case_: "no window is open",
  )

  let #(state, rules, facts) = at_items(held:)
  list.each(
    [
      #(46, 30, 0, "a row of another group"),
      #(9999, 30, 0, "an id no row holds"),
      #(44, 30, 1, "an item's guid on a conversion of no turn-in vendor"),
      #(44, 29, 0, "under one turn"),
      #(44, 0, 0, "nothing"),
      #(44, 60, 0, "more than is held"),
    ],
    fn(sent) {
      let #(conversion_id, amount, item_guid, case_) = sent
      refused(
        state:,
        rules:,
        message: converters.asked(conversion_id:, amount:, item_guid:, facts:),
        case_:,
      )
    },
  )

  // Worn and banked items are not counted.
  list.each([0, 2], fn(location) {
    let #(state, rules, facts) =
      at_items(held: holding([patterns(location:, count: 30)]))
    refused(
      state:,
      rules:,
      message: converters.convert(conversion_id: 44, amount: 30, facts:),
      case_: "the items are not in the bags",
    )
  })

  let #(state, rules, facts) = at_tokens(held: holding_tokens(amount: 1))
  refused(
    state:,
    rules:,
    message: converters.convert(conversion_id: 46, amount: 2, facts:),
    case_: "more account currency than is held",
  )

  // Row 60 makes its own item: the window of group 44 offers it.
  let #(state, rules, facts) =
    converters.at_the_window(
      held: holding([
        converters.stack(
          guid: 1,
          item2_id: 81_325,
          location: 1,
          bag_index: 0,
          count: 5,
        ),
      ]),
      creature_id: converters.own_item_converter,
      kind: converters.convert_item_kind,
    )
  refused(
    state:,
    rules:,
    message: converters.convert(conversion_id: 60, amount: 1, facts:),
    case_: "a row that makes its own source",
  )
  a_row_of_another_type_is_refused()
  a_target_past_its_cap_is_refused()
  an_offered_stack_is_refused_as_busy()
  // What the refusals stand beside: the same window's own row, with what it takes, is saved.
  let #(state, rules, facts) = at_items(held:)
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 44, amount: 30, facts:),
    ])
  let assert [_] = converters.saves(outs:) as "what the window sends is saved"
  Nil
}

/// A group's window holds the rows of its first conversion's type alone.
fn a_row_of_another_type_is_refused() -> Nil {
  use tables <- fixture_tables.changed(
    table: "ResourceConversionGroup",
    id: 29,
    with: [#("resourceConversionId01", Integer(18))],
  )
  let #(state, rules) = converters.entered(held: holding([notes(count: 3)]))
  let rules = Rules(..rules, tables:)
  let facts =
    converters.facts(creature_id: converters.item_to_item_converter, gap: 1.0)
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      converters.click(kind: converters.convert_item_kind, facts:),
    ])
  refused(
    state:,
    rules:,
    message: converters.convert(conversion_id: 18, amount: 1, facts:),
    case_: "a row of another type",
  )
}

/// A conversion that would take a currency past its cap is refused whole.
fn a_target_past_its_cap_is_refused() -> Nil {
  use tables <- fixture_tables.changed(table: "CurrencyType", id: 13, with: [
    #("capAmount", Integer(199)),
  ])
  let #(state, rules) =
    converters.entered(held: holding_essence(essence: 200, units: 5))
  let rules = Rules(..rules, tables:)
  refused(
    state:,
    rules:,
    message: converters.convert(
      conversion_id: 85,
      amount: 200,
      facts: converters.facts(
        creature_id: converters.item_to_item_converter,
        gap: 1.0,
      ),
    ),
    case_: "the target's cap",
  )
}

/// A stack offered in the open trade is not taken.
fn an_offered_stack_is_refused_as_busy() -> Nil {
  let #(state, rules) =
    converters.entered(held: holding([patterns(location: 1, count: 30)]))
  let near =
    converters.facts(creature_id: converters.item_to_item_converter, gap: 1.0)
  let partner =
    unit_facts.AnotherPlayer(
      address: Some(map_support.address(number: 2)),
      place: Some(near.place),
      hit_radius: place_support.player_hit_radius,
      faction_id: 167,
    )
  let facts =
    unit_facts.Facts(..near, units: dict.insert(near.units, 102, partner))
  let sends = fn(intent) {
    character_message.Forwarded(seq: 1, intent:, facts:)
  }
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      converters.click(kind: converters.convert_item_kind, facts:),
      sends(
        intent_character.AfterUnit(
          client_request.Trade(trade_asked.TradeInvite(TradeInvite(102))),
        ),
      ),
    ])
  let assert [trades_rule.Inviting(invite:)] = driver.traded(outs)
    as "the service is told of the invite"
  let deliver = fn(delivery) { character_message.TradeDelivered(delivery) }
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      deliver(trades_rule.Registered(invite:)),
      deliver(trades_rule.Resulted(invite, trades_rule.PlayerAcceptedInvite)),
      sends(
        intent_character.AfterUnit(
          client_request.Trade(trade_asked.TradeItemAdd(TradeItemAdd(1))),
        ),
      ),
    ])
  let assert [trades_rule.OfferItem(..)] = driver.traded(outs)
    as "the offer is told"
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 44, amount: 30, facts:),
    ])
  assert converters.saves(outs:) == [] as "nothing is taken"
  assert mail_support.written(outs:)
    == [inventory.failed(guid: 1, code: inventory.player_busy)]
}

pub fn the_amount_is_rounded_down_to_whole_turns_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, facts) =
    at_items(held: holding([patterns(location: 1, count: 100)]))
  // Row 44 takes 30 for 1: 89 is two turns.
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 44, amount: 89, facts:),
    ])
  let assert [store.ConvertResource(taken:, placed: [placed], ..)] =
    converters.saves(outs:)
    as "one save is asked"
  assert taken
    == [SoldStack(item_guid: 1, location: 1, held_count: 100, sold_count: 60)]
  assert placed.item2_id == Item2Id(50_719)
  assert list.map(placed.make, fn(stack) { stack.stack_count }) == [2]
  assert placed.grow == []
}

pub fn each_conversion_type_takes_and_gives_its_own_test() -> Nil {
  use <- owned_test.run(60_000)
  an_item_for_an_item()
  // With no guild, and as a member whose guild has the reputation perk 18 active
  // (Spell4Effects 104215, 0.1).
  list.each([#([], 60.0), #([18], 66.0)], fn(row) {
    an_item_for_reputation(perks: row.0, gain: row.1)
  })
  account_currency_for_reputation()
  a_currency_for_a_currency()
}

/// Type 0, row 44.
fn an_item_for_an_item() -> Nil {
  let #(state, rules, facts) =
    at_items(held: holding([patterns(location: 1, count: 100)]))
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 44, amount: 30, facts:),
    ])
  let assert [
    store.ConvertResource(
      taken: [_],
      satchel: [],
      placed: [_],
      currencies: [],
      account_currencies: [],
      reputations: [],
      ..,
    ),
  ] = converters.saves(outs:)
    as "items for items"
  let #(after, outs) =
    path_unlock_support.answered_and_applied(
      state:,
      rules:,
      answer: store.StacksMade(made: [made(item2_id: 50_719, count: 1)]),
    )
  assert list.map(after.items, fn(item) { #(item.item2_id, item.stack_count) })
    == [#(Item2Id(42_569), 70), #(Item2Id(50_719), 1)]
  assert told(frames: mail_support.written(outs:))
    == [
      Counted(guid: 1, count: 70, reason:),
      Added(item2: 50_719, count: 1, reason:),
    ]
}

/// Type 1, row 18.
fn an_item_for_reputation(perks perks: List(Int), gain gain: Float) -> Nil {
  let #(state, rules, facts) = at_loftite(held: holding([notes(count: 3)]))
  let until_ms =
    step.unix_milliseconds(now: world_entry_support.now()) + 86_400_000
  let state =
    character.State(..state, guild: guilds.view_with_perks(perks:, until_ms:))
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 18, amount: 3, facts:),
    ])
  let assert [
    store.ConvertResource(
      taken:,
      satchel: [],
      placed: [],
      currencies: [],
      account_currencies: [],
      reputations:,
      ..,
    ),
  ] = converters.saves(outs:)
    as "items for reputation"
  assert taken
    == [SoldStack(item_guid: 1, location: 1, held_count: 3, sold_count: 3)]
  assert reputations
    == [ReputationChange(faction2_id: 260, held: None, after: gain)]
  let #(after, outs) =
    path_unlock_support.answered_and_applied(
      state:,
      rules:,
      answer: store.StacksMade(made: []),
    )
  assert after.items == []
  assert reputation_standing.held(standings: after.standings, faction2_id: 260)
    == Ok(gain)
  assert told(frames: mail_support.written(outs:))
    == [Removed(guid: 1, reason:), gained(faction: 260, amount: gain)]
}

/// Type 3, row 46.
fn account_currency_for_reputation() -> Nil {
  let #(state, rules, facts) = at_tokens(held: holding_tokens(amount: 3))
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 46, amount: 2, facts:),
    ])
  let assert [
    store.ConvertResource(
      taken: [],
      satchel: [],
      placed: [],
      currencies: [],
      account_currencies:,
      reputations:,
      ..,
    ),
  ] = converters.saves(outs:)
    as "account currency for reputation"
  assert account_currencies
    == [AccountCurrencySpend(account_currency_type_id: 14, held: 3, after: 1)]
  assert reputations
    == [ReputationChange(faction2_id: 1323, held: None, after: 100.0)]
  let #(after, outs) =
    path_unlock_support.answered_and_applied(
      state:,
      rules:,
      answer: store.StacksMade(made: []),
    )
  assert after.account_currencies
    == account_currency.from_held([
      HeldAccountCurrency(account_currency_type_id: 14, amount: 1),
    ])
  assert list.contains(
    mail_support.written(outs:),
    account_currency.total_frame(account_currency_type_id: 14, total: 1),
  )
  assert told(frames: mail_support.written(outs:))
    == [gained(faction: 1323, amount: 100.0)]
}

/// Type 4, row 85.
fn a_currency_for_a_currency() -> Nil {
  let #(state, rules) =
    converters.entered(held: holding_essence(essence: 200, units: 5))
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(
        conversion_id: 85,
        amount: 200,
        facts: converters.facts(
          creature_id: converters.item_to_item_converter,
          gap: 1.0,
        ),
      ),
    ])
  let assert [
    store.ConvertResource(
      taken: [],
      satchel: [],
      placed: [],
      currencies:,
      reputations: [],
      ..,
    ),
  ] = converters.saves(outs:)
    as "a currency for a currency"
  assert list.sort(currencies, fn(one, two) {
      int.compare(one.currency_type_id, two.currency_type_id)
    })
    == [
      CurrencyChange(currency_type_id: 11, held: 200, after: 0),
      CurrencyChange(currency_type_id: 13, held: 0, after: 200),
    ]
}

pub fn an_essence_exchange_takes_the_surcharge_and_needs_no_window_test() -> Nil {
  use <- owned_test.run(60_000)
  // No creature is near: the rows of flag bit 0 are of the Primal Matrix window.
  let facts =
    converters.facts(creature_id: converters.item_to_item_converter, gap: 500.0)
  let exchange = converters.convert(conversion_id: 85, amount: 450, facts:)
  let #(state, rules) =
    converters.entered(held: holding_essence(essence: 500, units: 20))
  let #(asked, outs) = driver.steps(state:, rules:, messages: [exchange])
  let assert [store.ConvertResource(account_currencies:, currencies:, ..)] =
    converters.saves(outs:)
    as "two turns are saved"
  // Two turns: 400 of the essence, and 5 units of the surcharge for each.
  assert account_currencies
    == [AccountCurrencySpend(account_currency_type_id: 9, held: 20, after: 10)]
  assert list.length(currencies) == 2
  let #(after, outs) =
    path_unlock_support.answered_and_applied(
      state: asked,
      rules:,
      answer: store.StacksMade(made: []),
    )
  assert currency.held(currencies: after.currencies, currency_type_id: 11)
    == 100
  assert currency.held(currencies: after.currencies, currency_type_id: 13)
    == 400
  let sent = mail_support.written(outs:)
  assert list.all(
    list.flatten([
      currency.total_frames(currency_type_id: 11, before: 500, total: 100),
      currency.total_frames(currency_type_id: 13, before: 0, total: 400),
      [account_currency.total_frame(account_currency_type_id: 9, total: 10)],
    ]),
    list.contains(sent, _),
  )
  // The surcharge is for every turn.
  let #(state, rules) =
    converters.entered(held: holding_essence(essence: 500, units: 9))
  refused(state:, rules:, message: exchange, case_: "too few units")
  // Two turns take 400 of the essence.
  let #(state, rules) =
    converters.entered(held: holding_essence(essence: 399, units: 10))
  refused(state:, rules:, message: exchange, case_: "too little of the essence")
  // The client reads the amount in whole turns as a signed number and sends none under 1, so
  // the most it sends of row 85 is the last multiple of 200 under 2^31.
  let #(state, rules) =
    converters.entered(held: holding_essence(
      essence: 3_000_000_000,
      units: 100_000_000,
    ))
  refused(
    state:,
    rules:,
    message: converters.convert(
      conversion_id: 85,
      amount: 2_147_483_800,
      facts:,
    ),
    case_: "more than the client sends",
  )
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 85, amount: 2_147_483_799, facts:),
    ])
  let assert [_] = converters.saves(outs:) as "the most the client sends"
  Nil
}

pub fn full_bags_take_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // 16 bag slots are usable: the patterns in the first, armor in each other one.
  let full = fn(count) {
    let armor = list.drop(vendor_support.full_bag(item2_id: 13_154), 1)
    holding([patterns(location: 1, count:), ..armor])
  }
  let #(state, rules, facts) = at_items(held: full(100))
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 44, amount: 30, facts:),
    ])
  assert converters.saves(outs:) == [] as "nothing is taken"
  assert after.items == state.items
  assert mail_support.written(outs:)
    == [inventory.failed(guid: 1, code: inventory.inventory_full)]
  // A stack taken whole frees its slot for what is made.
  let #(state, rules, facts) = at_items(held: full(30))
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 44, amount: 30, facts:),
    ])
  let assert [store.ConvertResource(placed: [placed], ..)] =
    converters.saves(outs:)
    as "the freed slot takes it"
  assert list.map(placed.make, fn(stack) { stack.bag_index }) == [0]
}

pub fn a_refused_save_changes_nothing_and_says_so_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, facts) =
    at_items(held: holding([patterns(location: 1, count: 100)]))
  let #(asked, _) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 44, amount: 30, facts:),
    ])
  list.each(
    [
      store.ItemsNotSaved,
      store.SaveRefused(constraint: "character_item_stack_count_check"),
    ],
    fn(answer) {
      let #(after, outs) =
        path_unlock_support.answered_and_applied(state: asked, rules:, answer:)
      assert after.items == state.items
      assert mail_support.written(outs:)
        == [inventory.failed(guid: 1, code: inventory.db_failure)]
      assert driver.warnings(outs:) != []
    },
  )
  // A currency is no item to name: the refusal is logged alone.
  let #(state, rules, facts) = at_tokens(held: holding_tokens(amount: 3))
  let #(asked, _) =
    driver.steps(state:, rules:, messages: [
      converters.convert(conversion_id: 46, amount: 2, facts:),
    ])
  let #(after, outs) =
    path_unlock_support.answered_and_applied(
      state: asked,
      rules:,
      answer: store.ItemsNotSaved,
    )
  assert after.account_currencies == state.account_currencies
  assert after.standings == state.standings
  assert mail_support.written(outs:) == []
  assert driver.warnings(outs:) != []
}
