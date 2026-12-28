//// The item store's rule (`genesis_prime/character/item_store/item_store`). Expected
//// values come from these places.
//// - The catalog is 0x988, any number of 0x98B, then 0x987; a store with nothing is the
////   store error CatalogUnavailable (`opcode.0x988`, `opcode.0x98b`, `opcode.0x987`,
////   `opcode.0x98a`, `Storefront.open`).
//// - A write that waits over 2 s closes the connection (`send_deadline_ms`), so a part
////   holds at most 16,000 bytes.
//// - The client drops an offer whose end is past or that has no live price
////   (`0x14044e0d0`), and its wait for an end is under 24.8 days (`0x14044da90`).
//// - The window shows the running discount's price, else the list price (`0x1404ed2d0`,
////   `0x14044fa30`); the premium list price is Protobucks and the other OmniBits
////   (`0x14044e0d0.prices`).
//// - A store error changes nothing of the store the client holds (`opcode.0x98a`), so it
////   answers a client that asks too often. The limit, 5 at once and then 1 a second, is the
////   server's own.
//// - A refused purchase ends the window's wait (`Storefront.purchase_wait`); 0x828 is refused.
//// - The numbers of a refusal are `StorefrontLib.CodeEnumStoreError`: 2 InvalidOffer, 3
////   InvalidPrice, 4 GenericFail, 19 CannotUseOffer, 20 MissingEntitlement. 0x989 marks the
////   client's catalog old, so it asks for the new one (`opcode.0x989`).
//// - An offer is bought when each `entitlementIdPurchase` in it is held (`0x140450160`) and
////   one thing in it can still be taken (`Storefront.already_owned`, `0x1404e34b0`). An entry
////   that waits counts as taken: for a row claimable more than once as in the client
////   (`0x1404ed920`), for an unlock and an entitlement by the server's own choice. The most
////   entries, 1,000, and the history's 100 rows are the server's own too.
//// - The window waits for the result and a currency change (`Storefront.purchase_wait`); a new
////   entry is 0x975 and a currency's total 0x966, which also tells an unchanged total, as
////   0x967 does nothing when the client holds it already (`opcode.0x966`, `opcode.0x975`).
//// - AccountItem 28 is claimable more than once, 180 gives an item, 591 an unlock item of set
////   112, 726 one of entitlement 48 (maxCount 3) and 2485 five of currency 14.
//// The offers are made up (test/support/store_catalog_support).

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/costume/costume
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item_store/item_store.{Log, Send}
import genesis_prime/character/item_store/store_catalog.{
  CostRow, GroupRow, OfferRow, Rows,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/account_currency_list
import genesis_prime/data/message/account_item_added
import genesis_prime/data/message/client_request
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_store_asked
import genesis_prime/data/message/store_catalog_begin
import genesis_prime/data/message/store_catalog_end
import genesis_prime/data/message/store_catalog_offers
import genesis_prime/data/message/store_catalog_outdated
import genesis_prime/data/message/store_catalog_request.{StoreCatalogRequest}
import genesis_prime/data/message/store_error
import genesis_prime/data/message/store_error_code
import genesis_prime/data/message/store_history_request.{StoreHistoryRequest}
import genesis_prime/data/message/store_offer.{type StoreOffer}
import genesis_prime/data/message/store_offer_item.{StoreOfferItem}
import genesis_prime/data/message/store_offer_price.{StoreOfferPrice}
import genesis_prime/data/message/store_purchase.{StorePurchase}
import genesis_prime/data/message/store_purchase_for_character.{
  StorePurchaseForCharacter,
}
import genesis_prime/data/message/store_purchase_history
import genesis_prime/data/message/store_purchase_result.{StorePurchaseResult}
import genesis_prime/data/message/store_purchase_row.{StorePurchaseRow}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogError, LogWarning, Now}
import genesis_prime/platform/store/store.{
  HeldAccountCurrency, HeldAccountItem, HeldPurchase,
}
import gleam/bit_array
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/friendship_support
import support/planted_table.{Integer}
import support/store_catalog_support as support
import tools/owned_test

const now = 134_000_000_000_000_000

const at = Now(monotonic_ms: 1000, filetime: now)

const catalog_request =
  item_store_asked.StoreCatalogRequest(StoreCatalogRequest(1))

/// 14 days in FILETIME's units of 100 ns.
const fourteen_days = 12_096_000_000_000

/// 2017-01-01, the start of a discount that does not end.
const discount_start = 131_277_024_000_000_000

fn catalog_of(rows: store_catalog.Rows) -> store_catalog.Catalog {
  let assert Ok(catalog) =
    store_catalog.select(rows:, tables: character_tables.content_tables())
    as "the made-up rows pass the check"
  catalog
}

/// Nobody's purchases: a catalog request is judged on no buyer.
fn nobody() -> item_store.Buyer {
  item_store.Buyer(
    tables: character_tables.shared(),
    realm_id: 1,
    character_id: 1,
    held: [],
    generic_unlocks: set.new(),
    looks: set.new(),
    counts: dict.new(),
  )
}

fn requested(catalog: store_catalog.Catalog) -> List(Frame) {
  let #(_, next) =
    item_store.asked(
      asked: catalog_request,
      catalog:,
      requests: None,
      buyer: nobody(),
      now: at,
    )
  let assert item_store.Answer(effects:) = next
    as "a catalog request is answered at once"
  list.map(effects, fn(effect) {
    let assert Send(frame:) = effect as "a catalog request logs nothing"
    frame
  })
}

fn offer_parts(
  frames: List(Frame),
) -> List(store_catalog_offers.StoreCatalogOffers) {
  bot_frames.decoded(
    frames,
    store_catalog_offers.message_id,
    store_catalog_offers.decode,
  )
}

fn offers_sent(rows: store_catalog.Rows) -> List(StoreOffer) {
  offer_parts(requested(catalog_of(rows)))
  |> list.flat_map(fn(part) { part.groups })
  |> list.flat_map(fn(tile) { tile.offers })
}

pub fn a_catalog_request_is_answered_start_offers_end_test() -> Nil {
  use <- owned_test.run(60_000)
  let frames = requested(catalog_of(support.rows()))
  assert list.map(frames, fn(frame) { frame.message_id })
    == [
      store_catalog_begin.message_id,
      store_catalog_offers.message_id,
      store_catalog_end.message_id,
    ]
  let assert [begin, _, end] = frames
  let assert Ok(begin) = store_catalog_begin.decode(begin.body)
    as "0x988 reads back"
  assert list.map(begin.categories, fn(category) {
      #(category.category_id, category.parent_id, category.displayable)
    })
    == [#(27, 26, 1), #(28, 27, 1)]
  assert begin.coin_packages == []
  assert end.body == <<>>
  let assert [empty] = requested(store_catalog.none())
    as "a store with no offer answers with one message"
  assert empty.message_id == store_error.message_id
  assert store_error.decode(empty.body)
    == Ok(store_error.StoreError(store_error_code.CatalogUnavailable))
}

/// Through the character's rule, which keeps the count from one request to the next.
pub fn a_client_that_asks_without_end_is_sent_five_catalogs_and_then_one_a_second_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let rules =
    character_settings.Rules(..rules, store_catalog: catalog_of(support.rows()))
  let #(_, answers) =
    list.append(list.repeat(0, 100), [999, 1000, 1000])
    |> list.map_fold(from: player.character, with: fn(state, after_ms) {
      let #(state, outs) =
        character_rule.step(
          state:,
          rules:,
          now: world_entry_support.after(ms: after_ms),
          message: character_message.Forwarded(
            seq: 1,
            intent: intent_character.AfterUnit(client_request.ItemStore(
              asked: catalog_request,
            )),
            facts: facts_support.none(),
          ),
        )
      #(
        state,
        list.map(driver.all_frames(outs:), fn(frame) { frame.message_id }),
      )
    })
  let catalog = [
    store_catalog_begin.message_id,
    store_catalog_offers.message_id,
    store_catalog_end.message_id,
  ]
  let refused = [store_error.message_id]
  assert answers
    == list.flatten([
      list.repeat(catalog, 5),
      list.repeat(refused, 95),
      [refused, catalog, refused],
    ])
}

pub fn every_tile_is_sent_once_in_parts_of_at_most_16000_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  let ids =
    int.range(from: 1, to: 41, with: [], run: fn(all, id) { [id, ..all] })
    |> list.reverse
  let tile = fn(id) {
    GroupRow(..support.group(id:), description: case id {
      // One tile near the limit: 7,700 characters are 15,400 bytes.
      20 -> string.repeat("b", 7700)
      _ -> string.repeat("a", 1000)
    })
  }
  let frames =
    requested(
      catalog_of(Rows(
        categories: support.rows().categories,
        groups: list.map(ids, tile),
        offers: list.map(ids, fn(id) { support.offer(id:, group: id) }),
      )),
    )
  assert list.all(frames, fn(frame) {
    bit_array.byte_size(frame.body) <= 16_000
  })
  let parts = offer_parts(frames)
  assert list.length(parts) > 1
  assert list.flat_map(parts, fn(part) {
      list.map(part.groups, fn(sent) { sent.group_id })
    })
    == ids
}

pub fn every_offer_and_price_ends_14_days_after_the_answer_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows =
    Rows(..support.rows(), offers: [
      support.offer(id: 10, group: 1),
      support.offer(id: 11, group: 1),
    ])
  let offers = offers_sent(rows)
  assert list.length(offers) == 2
  let ends =
    list.flat_map(offers, fn(offer) {
      [offer.end_time, ..list.map(offer.prices, fn(price) { price.end_time })]
    })
  assert ends == list.repeat(now + fourteen_days, 6)
}

pub fn an_offer_carries_the_prices_the_window_shows_test() -> Nil {
  use <- owned_test.run(60_000)
  let end = now + fourteen_days
  let bits = float32.to_bits
  let plain = fn(currency, price) {
    StoreOfferPrice(currency, bits(price), 0, bits(0.0), 0, end)
  }
  let offer = support.offer(id: 10, group: 1)
  let discounted =
    OfferRow(
      ..offer,
      omnibits: support.not_sold,
      protobucks: CostRow(Some(900), Some(1200), Some(25.0)),
    )
  [
    #("both currencies", offer, 30.0, 2.0, [plain(6, 2.0), plain(11, 30.0)]),
    #(
      "OmniBits only",
      OfferRow(..offer, protobucks: support.not_sold),
      0.0,
      2.0,
      [plain(6, 2.0)],
    ),
    #(
      "Protobucks only",
      OfferRow(..offer, omnibits: support.not_sold),
      30.0,
      0.0,
      [plain(11, 30.0)],
    ),
    #("discounted", discounted, 1200.0, 0.0, [
      StoreOfferPrice(11, bits(900.0), 2, bits(25.0), discount_start, end),
    ]),
  ]
  |> list.each(fn(row) {
    let #(name, given, premium, alternative, prices) = row
    let assert [sent] = offers_sent(Rows(..support.rows(), offers: [given]))
      as name
    assert sent.premium_list_price == bits(premium) as name
    assert sent.alternative_list_price == bits(alternative) as name
    assert sent.prices == prices as name
    assert sent.items == [StoreOfferItem(support.item_thing, 1)] as name
    assert #(sent.offer_id, sent.field_6, sent.required_tier) == #(10, 4, 0)
      as name
  })
}

/// 0x82A is judged by the tests below; 0x828, a gift or another character of the account, is
/// still refused.
pub fn a_purchase_for_another_character_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let asked =
    item_store_asked.StorePurchaseForCharacter(StorePurchaseForCharacter(
      10,
      6,
      0,
      1,
      27,
      1,
      7,
      1,
      0,
      0,
      0,
      "Made Up",
    ))
  let assert #(None, item_store.Answer([Log(..), Send(frame:)])) =
    item_store.asked(
      asked:,
      catalog: catalog_of(support.rows()),
      requests: None,
      buyer: nobody(),
      now: at,
    )
    as "a purchase logs one line and is answered"
  assert frame.message_id == store_purchase_result.message_id
  assert store_purchase_result.decode(frame.body)
    == Ok(StorePurchaseResult(0, store_error_code.GenericFail))
}

/// AccountItem rows: one claimable more than once, a game item, an unlock item of set 112, one
/// of entitlement 48, and five of currency 14.
const multi_thing = 28

const item_thing = 180

const unlock_thing = 591

const slot_thing = 726

const coin_thing = 2485

const omnibits = 6

const protobucks = 11

/// A player in the world with `held` entries and these totals, over a catalog of `offers` in
/// the made-up tile.
fn shopper(
  offers offers: List(store_catalog.OfferRow),
  held held: List(store.HeldAccountItem),
  totals totals: List(store.HeldAccountCurrency),
) -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  let state =
    State(
      ..player.character,
      account_items: held,
      account_currencies: account_currency.from_held(held: totals),
    )
  let catalog = catalog_of(Rows(..support.rows(), offers:))
  #(state, Rules(..rules, store_catalog: catalog))
}

/// The made-up offer 10 of these things, each with its count, at 2 OmniBits or 30 Protobucks.
fn offer_of(things: List(#(Int, Int))) -> store_catalog.OfferRow {
  OfferRow(
    ..support.offer(id: 10, group: 1),
    account_item_ids: list.map(things, fn(thing) { thing.0 }),
    counts: list.map(things, fn(thing) { thing.1 }),
  )
}

/// The client's purchase of offer 10 for 2 OmniBits, by the player itself.
fn purchase(state: State, rules: Rules) -> store_purchase.StorePurchase {
  StorePurchase(
    offer_id: 10,
    account_currency_type_id: omnibits,
    price: float32.to_bits(2.0),
    language_number: 1,
    category_id: 27,
    realm_id: rules.realm_id,
    character_id: store.character_id_number(state.character_id),
    quantity: 1,
  )
}

fn bought(
  state: State,
  rules: Rules,
  message: store_purchase.StorePurchase,
) -> #(State, List(Out)) {
  asked_of(state, rules, item_store_asked.StorePurchase(message))
}

fn asked_of(
  state: State,
  rules: Rules,
  asked: item_store_asked.ItemStoreAsked,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.after(ms: 1000),
    message: character_message.Forwarded(
      seq: 1,
      intent: intent_character.AfterUnit(client_request.ItemStore(asked:)),
      facts: facts_support.none(),
    ),
  )
}

fn answered(
  state: State,
  rules: Rules,
  outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.after(ms: 1000),
    message: character_message.Answered(outcome:),
  )
}

fn store_says(answer: store.AccountItemsAnswer) -> character_ask.Outcome {
  character_ask.Answered(answer: store.ForAccountItems(answer:))
}

/// The AccountItem ids a purchase that passed asks the store to add.
fn asked_things(outs: List(Out)) -> List(Int) {
  let assert store.BuyOffer(account_item_ids:, ..) =
    driver.account_items_asked(outs)
    as "the purchase asks the store"
  account_item_ids
}

/// The frames of a refused purchase: 0x98C, no, with the number, and 0x989 after it when the
/// client's catalog is old. A refusal asks nothing and logs one line.
fn refused(
  outs: List(Out),
  error: store_error_code.StoreErrorCode,
  outdated outdated: Bool,
  name name: String,
) -> Nil {
  assert friendship_support.asks_of(outs:) == [] as name
  assert list.length(driver.warnings(outs:)) == 1 as name
  let assert [result, ..rest] = driver.settled_frames(outs:) as name
  assert result.message_id == store_purchase_result.message_id as name
  assert store_purchase_result.decode(result.body)
    == Ok(StorePurchaseResult(0, error))
    as name
  assert list.map(rest, fn(frame) { frame.message_id })
    == case outdated {
      True -> [store_catalog_outdated.message_id]
      False -> []
    }
    as name
}

/// An entry of the account's inventory for each AccountItem id.
fn entries(account_item_ids: List(Int)) -> List(store.HeldAccountItem) {
  list.index_map(account_item_ids, fn(account_item_id, at) {
    HeldAccountItem(entry_id: at + 1, account_item_id:)
  })
}

pub fn a_purchase_is_judged_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let plain = offer_of([#(item_thing, 1)])
  let #(state, rules) = shopper(offers: [plain], held: [], totals: [])
  let good = purchase(state, rules)
  let premium =
    StorePurchase(
      ..good,
      account_currency_type_id: protobucks,
      price: float32.to_bits(30.0),
    )

  // What passes asks the store for one purchase, and nothing is told before the answer.
  let #(_, outs) = bought(state, rules, good)
  assert driver.account_items_asked(outs)
    == store.BuyOffer(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      offer_id: 10,
      offer_name: "Made-up offer",
      account_currency_type_id: omnibits,
      price: 2,
      account_item_ids: [item_thing],
    )
  assert driver.all_frames(outs:) == []
  let #(_, outs) = bought(state, rules, premium)
  let assert store.BuyOffer(account_currency_type_id: 11, price: 30, ..) =
    driver.account_items_asked(outs)

  // Each check the rule makes, and the first that fails names the number.
  let offer_gone = StorePurchase(..good, offer_id: 99, quantity: 2)
  let no_price = StorePurchase(..good, account_currency_type_id: 7)
  let old_price =
    StorePurchase(..good, price: float32.to_bits(1.0), quantity: 2)
  let two = StorePurchase(..good, quantity: 2)
  let other_realm = StorePurchase(..good, realm_id: good.realm_id + 1)
  let other_character =
    StorePurchase(..good, character_id: good.character_id + 1)
  [
    #("not listed", offer_gone, store_error_code.InvalidOffer, True),
    #("no price", no_price, store_error_code.InvalidPrice, True),
    #("another price", old_price, store_error_code.InvalidPrice, True),
    #("two of it", two, store_error_code.GenericFail, False),
    #("another realm", other_realm, store_error_code.GenericFail, False),
    #("another one", other_character, store_error_code.GenericFail, False),
  ]
  |> list.each(fn(row) {
    let #(name, message, error, outdated) = row
    let #(_, outs) = bought(state, rules, message)
    refused(outs, error, outdated:, name:)
  })

  // A discounted offer is bought at its discounted price, and not at its list price.
  let discounted =
    OfferRow(..plain, omnibits: CostRow(Some(900), Some(1200), Some(25.0)))
  let #(state, rules) = shopper(offers: [discounted], held: [], totals: [])
  let at = fn(price) {
    bought(state, rules, StorePurchase(..good, price: float32.to_bits(price))).1
  }
  let assert store.BuyOffer(price: 900, ..) =
    driver.account_items_asked(at(900.0))
  refused(
    at(1200.0),
    store_error_code.InvalidPrice,
    outdated: True,
    name: "list",
  )

  // The inventory holds at most 1,000 entries after the purchase.
  let room = fn(count) {
    let #(state, rules) =
      shopper(
        offers: [plain],
        held: entries(list.repeat(multi_thing, count)),
        totals: [],
      )
    bought(state, rules, good).1
  }
  assert asked_things(room(999)) == [item_thing]
  refused(
    room(1000),
    store_error_code.GenericFail,
    outdated: False,
    name: "full",
  )

  // An entitlement the offer's thing asks for must be held, and is judged before what can
  // still be taken.
  use planted <- fixture_tables.changed(
    table: "AccountItem",
    id: multi_thing,
    with: [#("entitlementIdPurchase", Integer(48))],
  )
  let #(state, rules) =
    shopper(
      offers: [offer_of([#(multi_thing, 1)])],
      held: [HeldAccountItem(1, multi_thing)],
      totals: [],
    )
  let rules = Rules(..rules, tables: planted)
  let #(_, outs) = bought(state, rules, good)
  refused(
    outs,
    store_error_code.MissingEntitlement,
    outdated: False,
    name: "no entitlement",
  )
  let owner = State(..state, account_entitlements: dict.from_list([#(48, 1)]))
  let #(_, outs) = bought(owner, rules, good)
  refused(
    outs,
    store_error_code.CannotUseOffer,
    outdated: False,
    name: "nothing left",
  )
  let #(_, outs) = bought(State(..owner, account_items: []), rules, good)
  assert asked_things(outs) == [multi_thing]
}

pub fn an_offer_with_nothing_left_to_take_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // The things of the offer, the entries held, the stored count of entitlement 48, the unlocks
  // held, and whether it is sold.
  let slot = [#(slot_thing, 1)]
  let unlock = [#(unlock_thing, 1)]
  let multi = [#(multi_thing, 1)]
  [
    #("one below its most", slot, [], 2, [], True),
    #("at its most", slot, [], 3, [], False),
    #("one below with one waiting", slot, [slot_thing], 1, [], True),
    #("at its most with waiting", slot, [slot_thing, slot_thing], 1, [], False),
    #("unlock not held", unlock, [], 0, [], True),
    #("unlock held", unlock, [], 0, [112], False),
    #("unlock waiting", unlock, [unlock_thing], 0, [], False),
    #("claimed more than once", multi, [], 0, [], True),
    #("claimed more than once, held", multi, [multi_thing], 0, [], False),
    #("the same thing twice", [#(unlock_thing, 2)], [], 0, [], True),
    #(
      "one usable and one held",
      [#(item_thing, 1), #(multi_thing, 1)],
      [multi_thing],
      0,
      [],
      True,
    ),
    #(
      "held things only",
      [#(multi_thing, 1), #(unlock_thing, 1)],
      [multi_thing],
      0,
      [112],
      False,
    ),
  ]
  |> list.each(fn(row) {
    let #(name, things, held, stored, unlocks, sold) = row
    let #(state, rules) =
      shopper(offers: [offer_of(things)], held: entries(held), totals: [])
    let state =
      State(
        ..state,
        account_entitlements: dict.from_list([#(48, stored)]),
        generic_unlocks: set.from_list(unlocks),
      )
    let #(_, outs) = bought(state, rules, purchase(state, rules))
    case sold {
      True -> {
        let each =
          list.flat_map(things, fn(thing) { list.repeat(thing.0, thing.1) })
        assert asked_things(outs) == each as name
      }
      False ->
        refused(outs, store_error_code.CannotUseOffer, outdated: False, name:)
    }
  })

  // What the server gives every account counts toward the most.
  let #(state, rules) = shopper(offers: [offer_of(slot)], held: [], totals: [])
  let given = Rules(..rules, given_entitlements: dict.from_list([#(48, 3)]))
  let #(_, outs) = bought(state, given, purchase(state, given))
  refused(outs, store_error_code.CannotUseOffer, outdated: False, name: "given")

  // A costume item whose row asks that its look is not unlocked yet (type 275, comparison 2, as
  // 281 rows do) cannot be taken once it is: a changed row for one.
  fixture_tables.changes(
    edits: [
      #("AccountItem", item_thing, [#("prerequisiteId", Integer(40_550))]),
      #("Prerequisite", 40_550, [
        #("prerequisiteTypeId0", Integer(275)),
        #("prerequisiteTypeId1", Integer(0)),
        #("prerequisiteTypeId2", Integer(0)),
        #("objectId0", Integer(77_686)),
      ]),
    ],
    body: fn(planted) {
      let #(state, rules) =
        shopper(offers: [offer_of([#(item_thing, 1)])], held: [], totals: [])
      let rules = Rules(..rules, tables: planted)
      let bought_with = fn(looks) {
        let wardrobe =
          costume.Wardrobe(..state.wardrobe, looks: set.from_list(looks))
        let state = State(..state, wardrobe:)
        bought(state, rules, purchase(state, rules)).1
      }
      assert asked_things(bought_with([77_687])) == [item_thing]
        as "another look is unlocked"
      refused(
        bought_with([77_686]),
        store_error_code.CannotUseOffer,
        outdated: False,
        name: "its look is unlocked",
      )
    },
  )

  // Fortune Coins (currency 5) while the account holds entitlement 49.
  use planted <- fixture_tables.changed(
    table: "AccountItem",
    id: coin_thing,
    with: [#("accountCurrencyEnum", Integer(5))],
  )
  let #(state, rules) =
    shopper(offers: [offer_of([#(coin_thing, 1)])], held: [], totals: [])
  let rules = Rules(..rules, tables: planted)
  let #(_, outs) = bought(state, rules, purchase(state, rules))
  assert asked_things(outs) == [coin_thing]
  let stopped = State(..state, account_entitlements: dict.from_list([#(49, 1)]))
  let #(_, outs) = bought(stopped, rules, purchase(stopped, rules))
  refused(outs, store_error_code.CannotUseOffer, outdated: False, name: "coins")
}

fn result_of(
  frames: List(Frame),
) -> List(store_purchase_result.StorePurchaseResult) {
  bot_frames.decoded(
    frames,
    store_purchase_result.message_id,
    store_purchase_result.decode,
  )
}

pub fn a_bought_offer_is_told_items_then_balance_then_result_test() -> Nil {
  use <- owned_test.run(60_000)
  let added = account_item_added.message_id
  let totals = account_currency_list.message_id
  let result = store_purchase_result.message_id
  // The offer's things, the totals the store answers after the purchase, and what is told.
  [
    #("one thing", [#(item_thing, 1)], [], [added, totals, result], [
      [#(6, 8)],
    ]),
    #(
      "ten of one thing",
      [#(item_thing, 10)],
      [],
      list.append(list.repeat(added, 10), [totals, result]),
      [[#(6, 8)]],
    ),
    #(
      "a currency in the offer",
      [#(item_thing, 1), #(coin_thing, 1)],
      [HeldAccountCurrency(14, 3)],
      [added, added, totals, totals, result],
      [[#(14, 3)], [#(6, 8)]],
    ),
  ]
  |> list.each(fn(row) {
    let #(name, things, also, ids, told) = row
    let held = [HeldAccountItem(7, multi_thing)]
    let #(state, rules) =
      shopper(offers: [offer_of(things)], held:, totals: [
        HeldAccountCurrency(6, 10),
      ])
    let #(asking, outs) = bought(state, rules, purchase(state, rules))
    let new =
      list.index_map(asked_things(outs), fn(id, at) {
        HeldAccountItem(entry_id: 41 + at, account_item_id: id)
      })
    let #(after, outs) =
      answered(
        asking,
        rules,
        store_says(
          store.OfferBought(entries: new, account_currencies: [
            HeldAccountCurrency(6, 8),
            ..also
          ]),
        ),
      )
    let frames = driver.settled_frames(outs:)
    assert list.map(frames, fn(frame) { frame.message_id }) == ids as name
    assert list.map(
        world_entry_support.account_item_additions(frames:),
        fn(message) { #(message.entry.entry_id, message.entry.account_item_id) },
      )
      == list.map(new, fn(one) { #(one.entry_id, one.account_item_id) })
      as name
    assert world_entry_support.account_currency_totals(frames) == told as name
    assert result_of(frames)
      == [StorePurchaseResult(1, store_error_code.CatalogUnavailable)]
      as name
    assert after.account_items == list.append(held, new) as name
    assert account_currency.held(
        account_currencies: after.account_currencies,
        account_currency_type_id: 6,
      )
      == 8
      as name
  })
}

pub fn a_purchase_too_dear_corrects_the_shown_balance_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) =
    shopper(offers: [offer_of([#(item_thing, 1)])], held: [], totals: [
      HeldAccountCurrency(6, 10),
    ])
  let #(asking, _) = bought(state, rules, purchase(state, rules))
  let #(after, outs) =
    answered(
      asking,
      rules,
      store_says(
        store.OfferTooDear(account_currencies: [HeldAccountCurrency(6, 1)]),
      ),
    )
  let frames = driver.settled_frames(outs:)
  assert list.map(frames, fn(frame) { frame.message_id })
    == [account_currency_list.message_id, store_purchase_result.message_id]
  assert world_entry_support.account_currency_totals(frames) == [[#(6, 1)]]
  assert result_of(frames)
    == [StorePurchaseResult(0, store_error_code.GenericFail)]
  assert after.account_items == []
  assert account_currency.held(
      account_currencies: after.account_currencies,
      account_currency_type_id: 6,
    )
    == 1
}

pub fn a_purchase_not_held_or_not_answered_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) =
    shopper(offers: [offer_of([#(item_thing, 1)])], held: [], totals: [])
  let #(buying, outs) = bought(state, rules, purchase(state, rules))
  assert friendship_support.asks_of(outs:) != []
  let #(reading, outs) =
    asked_of(
      state,
      rules,
      item_store_asked.StoreHistoryRequest(StoreHistoryRequest),
    )
  assert driver.account_items_asked(outs)
    == store.ListPurchases(account_id: rules.account_id)
  [
    #(
      "a later login",
      buying,
      store_says(store.AccountItemNotSaved),
      LogWarning,
    ),
    #(
      "a broken constraint",
      buying,
      store_says(store.AccountItemSaveRefused("account_item_is_positive")),
      LogError,
    ),
    #("no answer to a purchase", buying, character_ask.NoAnswerInTime, LogError),
    #(
      "no answer to a history read",
      reading,
      character_ask.NoAnswerInTime,
      LogError,
    ),
  ]
  |> list.each(fn(row) {
    let #(name, asking, outcome, level) = row
    let #(_, outs) = answered(asking, rules, outcome)
    assert list.filter_map(outs, fn(out) {
        case out {
          character_out.Ends(level:, ..) -> Ok(level)
          _ -> Error(Nil)
        }
      })
      == [level]
      as name
    assert driver.all_frames(outs:) == [] as name
  })
}

pub fn the_purchase_history_is_told_newest_first_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) =
    shopper(offers: [offer_of([#(item_thing, 1)])], held: [], totals: [])
  let #(reading, _) =
    asked_of(
      state,
      rules,
      item_store_asked.StoreHistoryRequest(StoreHistoryRequest),
    )
  let row = fn(id, name, price, time) {
    StorePurchaseRow(
      purchase_id: id,
      purchased_at: time,
      account_currency_type_id: 6,
      real_currency: 0,
      price: float32.to_bits(price),
      offer_name: name,
      refunded: 0,
      refunded_at: 0,
      quantity: 1,
    )
  }
  [
    #(
      "two rows",
      [
        HeldPurchase(5, "Made-up offer", 6, 115, 200),
        HeldPurchase(2, "Another made-up one", 6, 1, 100),
      ],
      [
        row(5, "Made-up offer", 115.0, 200),
        row(2, "Another made-up one", 1.0, 100),
      ],
    ),
    #("none", [], []),
  ]
  |> list.each(fn(case_) {
    let #(name, held, told) = case_
    let #(_, outs) =
      answered(
        reading,
        rules,
        store_says(store.PurchasesListed(purchases: held)),
      )
    let assert [history] = driver.settled_frames(outs:) as name
    assert history.message_id == store_purchase_history.message_id as name
    assert store_purchase_history.decode(history.body)
      == Ok(store_purchase_history.StorePurchaseHistory(told))
      as name
  })
}
