//// The player's buy from the open vendor (`genesis_prime/character/vendor/vendor_purchase`): the
//// client's 0x00BE taken against the held items and credits, and the store's answer to
//// the buy it asked for. Expected values come from these places.
//// - `opcode.0xbe`: the body is the unique id the window's 0x90B gave the item (its
////   position) and a quantity of lots; the client checks neither the stock nor the cash,
////   so the refusals are the server's, each with the code the vendor addon shows
////   (`GameLib.CodeEnumGenericError`): 5 DbFailure, 14 Vendor_UnknownItem, 16
////   Vendor_NotAVendor, 17 Vendor_TooFar, 20 Vendor_NotEnoughCash, 24 Vendor_NoQuantity,
////   27 Item_InventoryFull, 57 Player_CantDoWhileDead.
//// - `vendor.start_zone_prices`: the window shows 67 credits for Item2 14838, 13 for
////   20791 and 30 for 12044 (`item_price_test`).
//// - The Item2 rows (`fixture_tables`, the client's own): 14838 stacks to 50 and a lot
////   is 1 item (buyFromVendorStackCount 1); 20791 stacks to 99 and a lot is 5 items
////   (Vendor.lua l.437 to 452: price times the stack size times the spinner).
//// - Item2 14838 and 20791 hold maxCharges 1, so what a buy of them makes holds 1 charge
////   (`opcode.0x111.charges`).
//// - The stock is Dorian Walker's, from `vendor_support`: position 1 is Item2 12044, 2 is
////   14838 and 3 is 20791, and unit 40 is his unit in the player's picture.
//// - `opcode.0x7ea`: the vendor-open checks the buy repeats are the 0x7EA's, with the
////   reach of 9.0 between the two edges.
//// - Where the items go is the server's choice (no client code decides it): a stack of the
////   same Item2 in the usable inventory (location 1, bag index below 16 with no bags) below
////   its stack limit is filled first, lowest index first, then the empty slots lowest
////   first, at most the stack limit each.
//// - `opcode.0x919` and `Item.CodeEnumItemUpdateReason`: the answer is a 0x919 of kind 0
////   with the new total, then a 0x111 for each new stack and a 0x17F for each grown stack,
////   each with the reason 7 (Vendor), which makes the client show "Bought <item>"
////   (Vendor.lua OnItemAdded l.733).
//// - `opcode.0xba.price` and `lua.Vendor.buyback_price`: a buy back costs what its entry
////   holds, in the entry's currency, so the 0x919 it ends in has that currency's kind (the
////   type - 1); the entry names no place, so a worn item's entry returns a stack to the bags.

import character/item/item_flags_support
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/vendor/vendor
import genesis_prime/character/vendor/vendor_purchase.{
  type Taken, Asks, Purchase, Refused,
}
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/character/vendor/vendor_trade.{
  type Effect, Log, Refuse, Send,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/buyback_removed
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/currency_changed.{CurrencyChanged}
import genesis_prime/data/message/currency_gained
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed.{ItemCountChanged}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/vendor_buyback
import genesis_prime/data/message/vendor_purchase as vendor_purchase_message
import genesis_prime/data/message/vendor_sale as vendor_sale_message
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{LogDebug, LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store.{
  type HeldItem, type HeldMaterial, AccountId, Bought, HeldItem, HeldMaterial,
  ItemsNotSaved, MaterialChange, NewStack, SaveRefused, StackGrowth,
}
import genesis_prime/shared/item/buyback.{type Buyback, Buyback, BuybackEntry}
import genesis_prime/shared/unit/interaction_player.{Player}
import genesis_prime/shared/unit/player_faction
import genesis_prime/unit/life/player_life.{type Life}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import gleam/string
import shared/item/item_charge_support
import support/character_intent_support
import support/character_support
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/item_builder
import support/planted_table
import support/vendor_support
import tools/owned_test
import unit/life/player_life_support

/// The positions of the stock in `vendor_support.items`.
const position_12044 = 1

const position_14838 = 2

const position_20791 = 3

/// The refund window the server's game number holds (`refund_window_ms`, 2 hours).
const two_hours_ms = 7_200_000

/// A moment in 2023 (Unix milliseconds), where the refund tests buy.
const now = 1_700_000_000_000

fn body(unique_id unique_id: Int, quantity quantity: Int) -> BitArray {
  let assert Ok(body) =
    vendor_purchase_message.encode(vendor_purchase_message.VendorPurchase(
      unique_id:,
      quantity:,
    ))
    as "two 32-bit values fit the message"
  body
}

/// Everything a buy reads, at the open window, the walker in reach and the player alive;
/// each test changes what it is about.
type Scene {
  Scene(
    body: BitArray,
    items: List(HeldItem),
    credits: Currencies,
    opened: Option(vendor.Opened),
    life: Life,
    gap: Float,
    vendors: vendor.Vendors,
    logged: set.Set(String),
    buyback: Buyback,
    materials: List(HeldMaterial),
    tables: table_store.Tables,
    now_unix_ms: Int,
  )
}

fn scene(unique_id unique_id: Int, quantity quantity: Int) -> Scene {
  Scene(
    body: body(unique_id:, quantity:),
    items: [],
    credits: vendor_support.credits(total: 100_000),
    opened: vendor_support.walkers_window(),
    life: player_life_support.alive(),
    gap: 1.0,
    vendors: vendor_support.stocking(creature_ids: [74_812]),
    logged: set.new(),
    buyback: held_back(),
    materials: [],
    tables: character_tables.shared(),
    now_unix_ms: 0,
  )
}

fn taken(scene scene: Scene) -> Result(Taken, vendor_trade.Refusal) {
  vendor_purchase.take(
    buy: character_intent_support.purchase(body: scene.body),
    items: scene.items,
    currencies: scene.credits,
    materials: scene.materials,
    opened: scene.opened,
    life: player_life.own(life: scene.life),
    player: Player(
      race_id: id.RaceId(1),
      faction: player_faction.Dominion,
      place: connection_support.entry_place(),
      level: 1,
    ),
    facts: facts_support.at(
      picture: vendor_support.picture_with_walker(gap: scene.gap),
      now_ms: 0,
    ),
    tables: scene.tables,
    vendors: scene.vendors,
    logged: scene.logged,
    now_unix_ms: scene.now_unix_ms,
    refund_window_ms: two_hours_ms,
  )
}

/// The purchase a buy asks the store for, which it must have accepted.
fn asked(scene scene: Scene) -> vendor_purchase.Purchase {
  let assert Ok(Asks(purchase:, ..)) = taken(scene:)
    as "the buy passes every check, so the store is asked"
  purchase
}

/// The effects of a buy the rule refused.
fn refused(scene scene: Scene) -> List(Effect) {
  let assert Ok(Refused(effects:, ..)) = taken(scene:)
    as "the buy breaks a check, so it is answered and nothing is asked"
  effects
}

/// The level of the one log line and the code of the one 0x106 among the effects of a
/// refusal that is logged.
fn logged_code(effects effects: List(Effect)) -> #(step.LogLevel, Int) {
  let assert [Log(level:, ..), Refuse(code:)] = effects
    as "a logged refusal is a log line, then the 0x106"
  #(level, code)
}

/// The buyback list the buy back tests read, as sales left it: entry 2 is 3 of Item2 14838
/// sold for 40 credits in all (the stock price of 14838 is 67 each, so the entry's credits
/// are not a stock price) and entry 3 is 7 of 20791 sold for 91; entry 1 was bought back
/// and is gone, so the next id is 4.
fn held_back() -> Buyback {
  Buyback(next_id: 4, entries: [
    BuybackEntry(
      buyback_id: 2,
      item2_id: Item2Id(14_838),
      item_guid: 21,
      quantity: 3,
      currency_type_id: 1,
      amount: 40,
      words: store.plain_words,
    ),
    BuybackEntry(
      buyback_id: 3,
      item2_id: Item2Id(20_791),
      item_guid: 22,
      quantity: 7,
      currency_type_id: 1,
      amount: 91,
      words: store.plain_words,
    ),
  ])
}

fn back_body(buyback_id buyback_id: Int) -> BitArray {
  let assert Ok(body) =
    vendor_buyback.encode(vendor_buyback.VendorBuyback(buyback_id:))
    as "a 32-bit id fits the message"
  body
}

/// The scene's body is a buy's; a buy back is the scene with the 0xBB of this id.
fn buying_back(buyback_id buyback_id: Int) -> Scene {
  Scene(..scene(unique_id: 0, quantity: 0), body: back_body(buyback_id:))
}

fn taken_back(scene scene: Scene) -> Result(Taken, vendor_trade.Refusal) {
  vendor_purchase.take_back(
    back: character_intent_support.buy_back(body: scene.body),
    items: scene.items,
    currencies: scene.credits,
    materials: scene.materials,
    opened: scene.opened,
    buyback: scene.buyback,
    life: player_life.own(life: scene.life),
    player: Player(
      race_id: id.RaceId(1),
      faction: player_faction.Dominion,
      place: connection_support.entry_place(),
      level: 1,
    ),
    facts: facts_support.at(
      picture: vendor_support.picture_with_walker(gap: scene.gap),
      now_ms: 0,
    ),
    tables: scene.tables,
    vendors: scene.vendors,
    logged: scene.logged,
    now_unix_ms: scene.now_unix_ms,
  )
}

/// The purchase a buy back asks the store for, which it must have accepted.
fn asked_back(scene scene: Scene) -> vendor_purchase.Purchase {
  let assert Ok(Asks(purchase:, ..)) = taken_back(scene:)
    as "the buy back passes every check, so the store is asked"
  purchase
}

/// The effects and log keys of a buy back the rule refused.
fn refused_back(scene scene: Scene) -> #(List(Effect), set.Set(String)) {
  let assert Ok(Refused(effects:, logged:)) = taken_back(scene:)
    as "the buy back breaks a check, so it is answered and nothing is asked"
  #(effects, logged)
}

pub fn a_buy_at_the_shown_price_asks_the_store_to_take_the_price_and_add_the_items_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 14838 at the 67 the window shows (`item_price_test`), one lot of 1 item, with
  // 100 credits held and an empty inventory.
  let scene =
    Scene(
      ..scene(unique_id: position_14838, quantity: 1),
      credits: vendor_support.credits(total: 100),
    )
  assert asked(scene:)
    == Purchase(
      kind: vendor_purchase.Bought,
      satchel: [],
      unit_id: vendor_support.walker_unit,
      item2_id: Item2Id(14_838),
      reuse_item_guid: None,
      items_bought: 1,
      cost: 67,
      currency_type_id: 1,
      held: 100,
      grow: [],
      make: [
        NewStack(
          location: 1,
          bag_index: 0,
          stack_count: 1,
          words: store.ItemWords(
            ..store.plain_words,
            charges: 1,
            refund: Some(store.Refund(
              until_unix_ms: two_hours_ms,
              unit_price: 67,
              currency_type_id: 1,
            )),
          ),
        ),
      ],
    )
    as "opcode.0xbe: one item for the 67 the window shows, against the 100 held, in the first empty slot"
  assert vendor_purchase.request(
      purchase: asked(scene:),
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
    )
    == store.Items(
      store.BuyFromVendor(
        account_id: AccountId(7),
        character_id: store.character_id(42),
        session_epoch: character_support.epoch(1),
        currency_type_id: 1,
        held: 100,
        cost: 67,
        grow: [],
        make: [
          NewStack(
            location: 1,
            bag_index: 0,
            stack_count: 1,
            words: store.ItemWords(
              ..store.plain_words,
              charges: 1,
              refund: Some(store.Refund(
                until_unix_ms: two_hours_ms,
                unit_price: 67,
                currency_type_id: 1,
              )),
            ),
          ),
        ],
        item2_id: Item2Id(14_838),
        reuse_item_guid: None,
        satchel: [],
      ),
    )
    as "the store is asked to take the price off the total held and add the item, fenced by the login's epoch"
}

pub fn a_buy_of_several_lots_gives_stack_count_times_quantity_items_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 20791: a lot is 5 items (buyFromVendorStackCount), 13 credits each; 3 lots is
  // 15 items for 13 x 5 x 3 = 195.
  let purchase = asked(scene: scene(unique_id: position_20791, quantity: 3))
  assert purchase.items_bought == 15
    as "Vendor.lua l.437 to 452: 3 lots of 5 items"
  assert purchase.cost == 195 as "13 credits an item, 15 items"
  assert purchase.make
    == [
      NewStack(
        location: 1,
        bag_index: 0,
        stack_count: 15,
        words: store.ItemWords(
          ..store.plain_words,
          charges: 1,
          refund: Some(store.Refund(
            until_unix_ms: two_hours_ms,
            unit_price: 13,
            currency_type_id: 1,
          )),
        ),
      ),
    ]
    as "20791 stacks to 99, so the 15 items are one stack"
}

/// The words of a stack of Item2 14838 (one charge) that a buy at `at` makes at a unit price
/// of `price` credits: the deadline is the purchase plus the window.
fn bought_words(at at: Int, price price: Int) -> store.ItemWords {
  store.ItemWords(
    ..store.plain_words,
    charges: 1,
    refund: Some(store.Refund(
      until_unix_ms: at + two_hours_ms,
      unit_price: price,
      currency_type_id: 1,
    )),
  )
}

fn new_stack(
  index index: Int,
  count count: Int,
  words words: store.ItemWords,
) -> store.NewStack {
  store.NewStack(location: 1, bag_index: index, stack_count: count, words:)
}

/// A held stack of Item2 14838 in the inventory slot, with the words given.
fn held_with(
  guid guid: Int,
  index index: Int,
  count count: Int,
  words words: store.ItemWords,
) -> HeldItem {
  HeldItem(
    ..vendor_support.in_bag(guid:, item2_id: 14_838, index:, count:),
    words:,
  )
}

pub fn a_bought_stack_is_stamped_with_a_deadline_and_its_unit_price_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each stack one buy makes holds the deadline (the purchase plus the window, a server
  // choice) and the price of one item (`0x140569d30`: entries are per item, so the price of
  // a lot is not the entry's): 120 of Item2 14838 are stacks of 50, 50 and 20 at 67 each.
  list.each([0, now], fn(at) {
    let large =
      asked(
        scene: Scene(
          ..scene(unique_id: position_14838, quantity: 120),
          credits: vendor_support.credits(total: 100_000),
          now_unix_ms: at,
        ),
      )
    let words = bought_words(at:, price: 67)
    assert large.make
      == [
        new_stack(index: 0, count: 50, words:),
        new_stack(index: 1, count: 50, words:),
        new_stack(index: 2, count: 20, words:),
      ]
      as "every stack of the buy carries the same deadline and the 67 of one item"
  })
  // Item2 20791 is bought in lots of 5 at 13 each: 3 lots are 15 items and the entry is 13.
  let lots =
    asked(
      scene: Scene(
        ..scene(unique_id: position_20791, quantity: 3),
        now_unix_ms: now,
      ),
    )
  assert lots.make
    == [
      new_stack(index: 0, count: 15, words: bought_words(at: now, price: 13)),
    ]
    as "the price stamped is of one item, 13, not of a lot or of the buy"
}

pub fn a_buy_never_joins_a_held_stack_and_uses_empty_slots_test() -> Nil {
  use <- owned_test.run(10_000)
  // Jim, 2026-12-13: a vendor buy never joins a held stack, for the stack it makes carries a
  // refund the held one does not, and the client keeps one deadline and one price record for
  // each held item (`0x140569d30.refund`). 14838 stacks to 50: slot 1 holds a full stack, slot 3 holds
  // 48 and slot 0 is empty; 5 are bought.
  let plain = store.ItemWords(..store.plain_words, charges: 1)
  let items = [
    held_with(guid: 11, index: 1, count: 50, words: plain),
    held_with(guid: 12, index: 3, count: 48, words: plain),
  ]
  let purchase =
    asked(
      scene: Scene(
        ..scene(unique_id: position_14838, quantity: 5),
        items:,
        now_unix_ms: now,
      ),
    )
  assert purchase.grow == [] as "the stack with room is not filled"
  assert purchase.make
    == [new_stack(index: 0, count: 5, words: bought_words(at: now, price: 67))]
    as "the five go to the lowest empty slot"
  // A held stack of the same refund does not take it either.
  let same =
    held_with(
      guid: 13,
      index: 0,
      count: 10,
      words: bought_words(at: now, price: 67),
    )
  let again =
    asked(
      scene: Scene(
        ..scene(unique_id: position_14838, quantity: 1),
        items: [same],
        now_unix_ms: now,
      ),
    )
  assert #(again.grow, list.map(again.make, fn(made) { made.bag_index }))
    == #([], [1])
    as "a stack of the same deadline and price is not joined; the next empty slot is used"
}

pub fn a_buy_that_needs_more_slots_than_are_free_answers_27_without_joining_test() -> Nil {
  use <- owned_test.run(10_000)
  let plain = store.ItemWords(..store.plain_words, charges: 1)
  // The 16 usable slots from 0 up to the count given, each holding `count` of 14838.
  let filled = fn(slots, count) {
    int.range(from: 0, to: slots, with: [], run: fn(held, index) {
      [held_with(guid: 100 + index, index:, count:, words: plain), ..held]
    })
    |> list.reverse
  }
  // #(the held stacks, the items bought, whether the buy is answered 27, why)
  let cases = [
    #(filled(16, 50), 1, True, "every slot holds a full stack"),
    #(
      filled(16, 49),
      1,
      True,
      "every slot holds a stack with room for 1: a join would fit, a buy does not",
    ),
    #(filled(15, 10), 51, True, "one empty slot for a buy that needs 2"),
    #(filled(15, 10), 50, False, "one empty slot for a buy that needs 1"),
    #(filled(15, 10), 1, False, "one empty slot for a buy of 1"),
    #(filled(14, 10), 100, False, "two empty slots for a buy that needs 2"),
    #(filled(14, 10), 101, True, "two empty slots for a buy that needs 3"),
  ]
  list.each(cases, fn(row) {
    let #(items, items_bought, full, why) = row
    let scene =
      Scene(
        ..scene(unique_id: position_14838, quantity: items_bought),
        items:,
        credits: vendor_support.credits(total: 1_000_000),
      )
    // [27] for the refusal, [] for a buy that asks the store with no stack growing.
    let assert Ok(decision) = taken(scene:) as { why <> ": the buy is decided" }
    let outcome = case decision {
      Refused(effects:, ..) -> vendor_support.codes(effects:)
      Asks(purchase:, ..) ->
        case purchase.grow {
          [] -> []
          _ -> [-1]
        }
    }
    assert outcome
      == case full {
        True -> [27]
        False -> []
      }
      as why
  })
}

pub fn a_bought_back_given_looted_and_taken_item_still_joins_a_held_stack_test() -> Nil {
  use <- owned_test.run(10_000)
  // Q1's carve-out: only a vendor buy is kept out of a held stack; the other four kinds of
  // purchase carry no refund, and a stack of 10 in slot 1 takes their 3 items.
  let plain = store.ItemWords(..store.plain_words, charges: 1)
  let items = [held_with(guid: 11, index: 1, count: 10, words: plain)]
  let credits = vendor_support.credits(total: 0)
  let joined = [StackGrowth(item_guid: 11, held_count: 10, new_count: 13)]
  let tables = character_tables.shared()
  let given =
    given_as(item2_id: 14_838, count: 3, items:, credits:, now_unix_ms: now)
  let assert Ok(given) = given as "the give fits"
  assert given.grow == joined as "a given item joins the held stack"
  let assert Ok(Asks(purchase: looted, ..)) =
    vendor_purchase.looted(
      item2_id: Item2Id(14_838),
      count: 3,
      items:,
      currencies: credits,
      tables:,
      now_unix_ms: now,
      materials: [],
      logged: set.new(),
    )
    as "the drop fits"
  assert looted.grow == joined as "a looted item joins the held stack"
  let assert Ok(Asks(purchase: taken, ..)) =
    vendor_purchase.taking(
      loot_id: 5,
      item2_id: Item2Id(14_838),
      count: 3,
      items:,
      currencies: credits,
      tables:,
      now_unix_ms: now,
      materials: [],
      logged: set.new(),
    )
    as "the take fits"
  assert taken.grow == joined as "a taken item joins the held stack"
  let back =
    asked_back(
      scene: Scene(
        ..buying_back(buyback_id: 2),
        items:,
        credits: vendor_support.credits(total: 1000),
        now_unix_ms: now,
      ),
    )
  assert back.grow == joined as "a bought-back item joins the held stack"
  // A held stack that carries an open refund is joined only by items of the same refund, so
  // no item gains a refund it was not bought with.
  let refundable = [
    held_with(
      guid: 11,
      index: 1,
      count: 10,
      words: bought_words(at: now, price: 67),
    ),
  ]
  let apart =
    given_as(
      item2_id: 14_838,
      count: 3,
      items: refundable,
      credits:,
      now_unix_ms: now,
    )
  let assert Ok(apart) = apart as "the give fits"
  assert #(apart.grow, list.map(apart.make, fn(made) { made.bag_index }))
    == #([], [0])
    as "a given item does not join a stack inside its refund window"
}

pub fn a_buy_with_a_unit_price_of_zero_stamps_no_refund_test() -> Nil {
  use <- owned_test.run(10_000)
  // An entry of amount 0 is no price (0x1403d8cb0), so a stocked item priced 0 (a vendor whose
  // buy multiplier is 0) makes a stack with no refund.
  let free =
    vendor_support.stocking_at(
      creature_ids: [74_812],
      items: [14_838],
      buy_multiplier: 0.0,
    )
  let assert Ok(walker) =
    vendor.get(vendors: free, creature_id: id.Creature2Id(74_812))
    as "the vendors of the test hold Dorian Walker"
  let purchase =
    asked(
      scene: Scene(
        ..scene(unique_id: 1, quantity: 1),
        opened: Some(vendor.Opened(
          unit_id: vendor_support.walker_unit,
          vendor: walker,
        )),
        vendors: free,
        now_unix_ms: now,
      ),
    )
  let priced =
    asked(
      scene: Scene(
        ..scene(unique_id: position_14838, quantity: 1),
        now_unix_ms: now,
      ),
    )
  assert priced.make
    == [new_stack(index: 0, count: 1, words: bought_words(at: now, price: 67))]
    as "the same buy at the shown price of 67 is stamped"
  assert purchase.cost == 0 as "the stock is priced 0"
  assert purchase.make
    == [
      new_stack(
        index: 0,
        count: 1,
        words: store.ItemWords(..store.plain_words, charges: 1),
      ),
    ]
    as "the stack holds no refund"
}

pub fn a_buy_over_the_credits_held_is_refused_with_not_enough_cash_test() -> Nil {
  use <- owned_test.run(10_000)
  // 14838 costs 67: 66 held is one short, 67 held is enough.
  let short =
    Scene(
      ..scene(unique_id: position_14838, quantity: 1),
      credits: vendor_support.credits(total: 66),
    )
  assert vendor_support.codes(effects: refused(scene: short)) == [20]
    as "enum 20, Vendor_NotEnoughCash (Vendor.lua l.1490)"
  let exact =
    Scene(
      ..scene(unique_id: position_14838, quantity: 1),
      credits: vendor_support.credits(total: 67),
    )
  assert asked(scene: exact).cost == 67
    as "the credits held may equal the price"
}

pub fn an_id_the_vendor_does_not_sell_is_refused_with_unknown_item_test() -> Nil {
  use <- owned_test.run(10_000)
  // The stock has positions 1 to 3.
  assert vendor_support.codes(
      effects: refused(scene: scene(unique_id: 4, quantity: 1)),
    )
    == [14]
    as "enum 14, Vendor_UnknownItem: position 4 is not in the window"
  assert vendor_support.codes(
      effects: refused(scene: scene(unique_id: 0, quantity: 1)),
    )
    == [14]
    as "no item has the unique id 0"
}

pub fn a_quantity_of_0_is_refused_with_no_quantity_test() -> Nil {
  use <- owned_test.run(10_000)
  assert vendor_support.codes(
      effects: refused(scene: scene(unique_id: position_12044, quantity: 0)),
    )
    == [24]
    as "enum 24, Vendor_NoQuantity"
}

pub fn a_buy_that_does_not_fit_the_inventory_is_refused_with_inventory_full_test() -> Nil {
  use <- owned_test.run(10_000)
  // The 16 usable slots (no bag worn) each hold a full stack of 14838.
  let full =
    list.index_map(list.repeat(Nil, 16), fn(_, index) {
      vendor_support.in_bag(
        guid: 100 + index,
        item2_id: 14_838,
        index:,
        count: 50,
      )
    })
  assert vendor_support.codes(effects: refused(
      scene: Scene(..scene(unique_id: position_14838, quantity: 1), items: full),
    ))
    == [27]
    as "enum 27, Item_InventoryFull: no slot has room, so the store is not asked"
  // A buy never joins a held stack, so a stack with room for 1 more is no place for the item.
  let room = [
    vendor_support.in_bag(guid: 99, item2_id: 14_838, index: 15, count: 49),
    ..list.take(full, 15)
  ]
  assert vendor_support.codes(effects: refused(
      scene: Scene(..scene(unique_id: position_14838, quantity: 1), items: room),
    ))
    == [27]
    as "a stack with room is not filled, so with no empty slot the store is not asked"
  // One empty slot takes one item, as a stack of its own.
  let empty = list.take(full, 15)
  let one =
    asked(
      scene: Scene(
        ..scene(unique_id: position_14838, quantity: 1),
        items: empty,
        now_unix_ms: now,
      ),
    )
  assert #(one.grow, one.make)
    == #([], [
      new_stack(index: 15, count: 1, words: bought_words(at: now, price: 67)),
    ])
    as "the item takes the empty slot"
  assert vendor_support.codes(effects: refused(
      scene: Scene(
        ..scene(unique_id: position_14838, quantity: 51),
        items: empty,
      ),
    ))
    == [27]
    as "51 items are two stacks of the 50 limit, and the one empty slot holds one"
}

pub fn a_buy_with_no_vendor_open_is_refused_with_not_a_vendor_test() -> Nil {
  use <- owned_test.run(10_000)
  // `opcode.0xbe`: the client sends the buy only in a vendor interaction, so a buy with
  // no window open is a modified or stale client.
  let none =
    Scene(..scene(unique_id: position_14838, quantity: 1), opened: None)
  let assert Ok(Refused(effects:, logged:)) = taken(scene: none)
    as "no window is open"
  assert logged_code(effects:) == #(LogWarning, 16)
    as "enum 16, Vendor_NotAVendor, with a warning the first time"
  assert logged_code(effects: refused(scene: Scene(..none, logged:)))
    == #(LogDebug, 16)
    as "a debug line the second time"
}

pub fn a_buy_by_a_dead_player_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let dead =
    Scene(
      ..scene(unique_id: position_14838, quantity: 1),
      life: player_life_support.dead(),
    )
  assert logged_code(effects: refused(scene: dead)) == #(LogWarning, 57)
    as "enum 57, Player_CantDoWhileDead (the client's sender sends nothing for a dead player)"
}

pub fn a_buy_from_a_vendor_now_out_of_reach_is_refused_with_too_far_test() -> Nil {
  use <- owned_test.run(10_000)
  // The edge to edge gap is 9.0 at most (`opcode.0x7ea`); the window stays open, as the
  // client's own window does until the client ends the interaction.
  let at_reach =
    Scene(..scene(unique_id: position_14838, quantity: 1), gap: 8.5)
  assert asked(scene: at_reach).unit_id == vendor_support.walker_unit
    as "a vendor within the reach is bought from"
  let far = Scene(..at_reach, gap: 9.5)
  assert logged_code(effects: refused(scene: far)) == #(LogWarning, 17)
    as "enum 17, Vendor_TooFar"
}

/// The purchase of 5 items of 14838 with a stack of 48 held, which a buy does not join, so the
/// items make a stack of their own in the empty slot; the answer tests answer it.
fn a_full_stack_and_an_empty_slot() -> #(
  vendor_purchase.Purchase,
  List(HeldItem),
) {
  let items = [
    vendor_support.in_bag(guid: 12, item2_id: 14_838, index: 3, count: 48),
  ]
  #(
    asked(
      scene: Scene(
        ..scene(unique_id: position_14838, quantity: 5),
        items:,
        credits: vendor_support.credits(total: 1000),
      ),
    ),
    items,
  )
}

pub fn a_saved_buy_sends_the_new_total_then_the_items_with_reason_vendor_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(purchase, items) = a_full_stack_and_an_empty_slot()
  let bag =
    vendor_support.in_bag(guid: 500, item2_id: 14_838, index: 0, count: 3)
  let made = HeldItem(..bag, words: store.ItemWords(..bag.words, charges: 7))
  let listed = held_back()
  let vendor_purchase.Answered(
    items: held,
    currencies: held_credits,
    buyback:,
    effects:,
    ..,
  ) =
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase:,
      items:,
      currencies: vendor_support.credits(total: 1000),
      buyback: listed,
      materials: [],
      answer: Bought(amount: 665, made: [made]),
      now_unix_ms: 0,
    )
  assert buyback == listed
    as "a buy of the stock leaves the buyback list as it was"
  assert currency.credits(currencies: held_credits) == 665
    as "the credits the store left: 1000 less 5 x 67"
  assert list.sort(held, fn(a, b) { int.compare(a.item_guid, b.item_guid) })
    == [
      vendor_support.in_bag(guid: 12, item2_id: 14_838, index: 3, count: 48),
      made,
    ]
    as "the held stack of 48 is as it was and the new stack is held with the guid the store gave"
  let sent =
    list.filter_map(effects, fn(effect) {
      case effect {
        Send(frame:) -> Ok(frame)
        Log(..) | Refuse(..) -> Error(Nil)
      }
    })
  let assert [total, added] = sent
    as "a 0x919 and a 0x111 for the new stack, with no 0x17F since no stack grew"
  assert total.message_id == currency_changed.message_id
  let assert Ok(CurrencyChanged(kind: 0, total: 665, field_3: 0, field_4: 0)) =
    currency_changed.decode(total.body)
    as "opcode.0x919: kind 0 sets credits to the new total, and the two 32-bit values are 0"
  assert added.message_id == item_added.message_id
  let assert Ok(item_added.ItemAdded(held_item:)) =
    item_added.decode(added.body)
    as "0x111 decodes"
  assert held_item.reason == 7 as "Item.CodeEnumItemUpdateReason: Vendor is 7"
  assert held_item.item.item_guid == 500
  assert held_item.item.item_id == 14_838
  assert held_item.item.location == 1
  assert held_item.item.bag_index == 0
  assert held_item.item.stack_count == 3
  assert held_item.item.charges == 7
    as "opcode.0x111.charges: the new stack's 0x111 carries the charges the store gave it"
}

pub fn a_buy_the_store_did_not_save_sends_db_failure_and_keeps_credits_and_items_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(purchase, items) = a_full_stack_and_an_empty_slot()
  // A buy the store did not save leaves the items and credits as they were and answers
  // enum 5 (Vendor.lua tPurchaseFailEvent); a refusal by a constraint is a bug of the
  // server's, so it is an error line where a changed login is a warning.
  list.each(
    [
      #(ItemsNotSaved, LogWarning, "a later login"),
      #(SaveRefused(constraint: "item_place_key"), LogError, "item_place_key"),
    ],
    fn(case_) {
      let #(answer, level, naming) = case_
      let listed = held_back()
      let vendor_purchase.Answered(
        items: held,
        currencies: held_credits,
        buyback:,
        effects:,
        ..,
      ) =
        vendor_purchase.answered(
          tables: character_tables.shared(),
          purchase:,
          items:,
          currencies: vendor_support.credits(total: 1000),
          buyback: listed,
          materials: [],
          answer:,
          now_unix_ms: 0,
        )
      assert buyback == listed as "the buyback list is as it was"
      assert held == items as "no item changed"
      assert currency.credits(currencies: held_credits) == 1000
        as "no credit was taken"
      let assert [Log(level: logged_at, text:), Refuse(code: 5)] = effects
        as "a log line and a 0x106 of DbFailure"
      assert logged_at == level
      assert string.contains(text, naming)
        as "the log says why the buy was not saved"
    },
  )
}

pub fn a_buy_is_priced_from_the_vendor_now_at_the_unit_not_the_one_the_window_opened_on_test() -> Nil {
  use <- owned_test.run(10_000)
  // The window opened while the unit was a vendor selling 12044, 14838 and 20791 at
  // positions 1 to 3 (67 credits for 14838 at position 2); the unit is now a vendor selling
  // 20791, 12044 and 14838, whose position 2 is 12044 at the 30 the window of that vendor
  // shows (`item_price_test`). The buy repeats the 0x7EA's checks against the unit as it is
  // now (opcode.0x7ea), so it is the stock the checks read that the buy is made from.
  let scene =
    Scene(
      ..scene(unique_id: position_14838, quantity: 1),
      vendors: vendor_support.stocking_items(creature_ids: [74_812], items: [
        20_791,
        12_044,
        14_838,
      ]),
    )
  let purchase = asked(scene:)
  assert purchase.item2_id == Item2Id(12_044)
    as "position 2 of the vendor now at the unit is 12044"
  assert purchase.cost == 30
    as "the price of 12044, not the 67 of the old window's 14838"
}

pub fn a_buy_back_takes_the_entry_price_and_returns_its_items_test() -> Nil {
  use <- owned_test.run(10_000)
  // Entry 2 is 3 of Item2 14838 for the 40 credits the sale paid; the credits held are 100,
  // the inventory holds a stack of 48 (limit 50) and an empty slot is at index 0.
  // `opcode.0xbb`: the client sends 0xBB under the conditions of 0xBE and the server takes
  // the entry's price (`lua.Vendor.buyback_price`: what the sale paid), not the stock price.
  let items = [
    vendor_support.in_bag(guid: 12, item2_id: 14_838, index: 3, count: 48),
  ]
  let scene =
    Scene(
      ..buying_back(buyback_id: 2),
      items:,
      credits: vendor_support.credits(total: 100),
    )
  let purchase = asked_back(scene:)
  assert purchase
    == Purchase(
      kind: vendor_purchase.BoughtBack(buyback_id: 2, item_guid: 21),
      satchel: [],
      unit_id: vendor_support.walker_unit,
      item2_id: Item2Id(14_838),
      reuse_item_guid: None,
      items_bought: 3,
      cost: 40,
      currency_type_id: 1,
      held: 100,
      grow: [StackGrowth(item_guid: 12, held_count: 48, new_count: 50)],
      make: [
        NewStack(
          location: 1,
          bag_index: 0,
          stack_count: 1,
          words: store.plain_words,
        ),
      ],
    )
    as "the entry's 3 items for the entry's 40 credits, not the 3 x 67 of the stock, into the held stack's room then the first empty slot"
  assert vendor_purchase.request(
      purchase:,
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
    )
    == store.Items(
      store.BuyFromVendor(
        account_id: AccountId(7),
        character_id: store.character_id(42),
        session_epoch: character_support.epoch(1),
        currency_type_id: 1,
        held: 100,
        cost: 40,
        grow: [StackGrowth(item_guid: 12, held_count: 48, new_count: 50)],
        make: [
          NewStack(
            location: 1,
            bag_index: 0,
            stack_count: 1,
            words: store.plain_words,
          ),
        ],
        item2_id: Item2Id(14_838),
        reuse_item_guid: None,
        satchel: [],
      ),
    )
    as "the store is asked as for a buy: the entry's price off the total, the items added"
  // The store's answer: the new total, the grown stack's 0x17F, the new stack's 0x111, both
  // with the reason 16 (Item.CodeEnumItemUpdateReason Buyback), then the 0xBD naming the entry.
  let made =
    vendor_support.in_bag(guid: 500, item2_id: 14_838, index: 0, count: 1)
  let vendor_purchase.Answered(
    items: held,
    currencies: held_credits,
    buyback:,
    effects:,
    ..,
  ) =
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase:,
      items:,
      currencies: vendor_support.credits(total: 100),
      buyback: scene.buyback,
      materials: [],
      answer: Bought(amount: 60, made: [made]),
      now_unix_ms: 0,
    )
  assert currency.credits(currencies: held_credits) == 60
    as "the credits the store left: 100 less the entry's 40"
  assert list.sort(held, fn(a, b) { int.compare(a.item_guid, b.item_guid) })
    == [
      vendor_support.in_bag(guid: 12, item2_id: 14_838, index: 3, count: 50),
      made,
    ]
    as "the items are held as the answer says"
  assert buyback
    == Buyback(next_id: 4, entries: [
      BuybackEntry(
        buyback_id: 3,
        item2_id: Item2Id(20_791),
        item_guid: 22,
        quantity: 7,
        currency_type_id: 1,
        amount: 91,
        words: store.plain_words,
      ),
    ])
    as "entry 2 leaves the list and nothing else changes, not even the next id"
  let assert [total, grown, added, removed] = vendor_support.frames(effects:)
    as "a 0x919, a 0x17F for the grown stack, a 0x111 for the new one, then a 0xBD"
  assert total.message_id == currency_changed.message_id
  assert currency_changed.decode(total.body)
    == Ok(CurrencyChanged(kind: 0, total: 60, field_3: 0, field_4: 0))
    as "opcode.0x919: kind 0 sets credits to the new total"
  assert grown.message_id == item_count_changed.message_id
  assert item_count_changed.decode(grown.body)
    == Ok(ItemCountChanged(item_guid: 12, count: 50, reason: 16))
    as "Item.CodeEnumItemUpdateReason: Buyback is 16"
  assert added.message_id == item_added.message_id
  let assert Ok(item_added.ItemAdded(held_item:)) =
    item_added.decode(added.body)
    as "0x111 decodes"
  assert held_item.reason == 16
    as "Item.CodeEnumItemUpdateReason: Buyback is 16"
  assert held_item.item.item_guid == 500
  assert held_item.item.stack_count == 1
  assert removed.message_id == buyback_removed.message_id
  assert buyback_removed.decode(removed.body)
    == Ok(buyback_removed.BuybackRemoved(buyback_id: 2))
    as "opcode.0xbd: the id of the entry bought back"
  // A buy back the store did not save leaves the list as it was.
  let vendor_purchase.Answered(
    items: held,
    currencies: held_credits,
    buyback:,
    effects:,
    ..,
  ) =
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase:,
      items:,
      currencies: vendor_support.credits(total: 100),
      buyback: scene.buyback,
      materials: [],
      answer: ItemsNotSaved,
      now_unix_ms: 0,
    )
  assert buyback == scene.buyback as "the entry stays on the list"
  assert held == items as "no item changed"
  assert currency.credits(currencies: held_credits) == 100
    as "no credit was taken"
  let assert [Log(level: LogWarning, text:), Refuse(code: 5)] = effects
    as "a log line and a 0x106 of DbFailure, and no 0xBD"
  assert string.contains(text, "buy back of entry 2")
    as "the log names the entry"
}

pub fn a_buy_back_works_at_a_vendor_other_than_the_one_sold_to_test() -> Nil {
  use <- owned_test.run(10_000)
  // `opcode.0xbb`: the list is the player's, not a vendor's, and an entry names no vendor.
  // The vendor at the unit now sells only 20791 and 12044, neither the entry's Item2 14838.
  let other =
    Scene(
      ..buying_back(buyback_id: 2),
      vendors: vendor_support.stocking_items(creature_ids: [74_812], items: [
        20_791,
        12_044,
      ]),
    )
  let purchase = asked_back(scene: other)
  assert purchase.item2_id == Item2Id(14_838)
    as "the entry's Item2 is returned though this vendor does not stock it"
  assert purchase.cost == 40
    as "the entry's price, whatever this vendor sells at"
  assert purchase.kind
    == vendor_purchase.BoughtBack(buyback_id: 2, item_guid: 21)
}

/// One case of the bought item's charges: the row bought and the maxCharges the test gives
/// it, how many are bought, the row's stack size changed to `max_stack` (`None` leaves it),
/// the stacks the buyer holds, the charges of the stacks made and the number of stacks grown.
type ChargeCase {
  ChargeCase(
    why: String,
    item2_id: Int,
    quantity: Int,
    max_charges: Int,
    max_stack: Option(Int),
    held: List(HeldItem),
    made: List(Int),
    grown: Int,
  )
}

/// The position of an item in Dorian Walker's stock.
fn stock_position(item2_id: Int) -> Int {
  case item2_id {
    12_044 -> position_12044
    14_838 -> position_14838
    _ -> position_20791
  }
}

/// What a bought item is made with (`opcode.0x111.charges`: the client refuses to use a
/// charged item that holds none): the row's maxCharges, 0 for a row with none. The stock is
/// Dorian Walker's: position 1 is 12044, 2 is 14838 (stacks to 50, maxCharges 1) and 3 is
/// 20791 (stacks to 99, 5 to a lot, maxCharges 1). A row is changed where the client's own
/// rows hold no such case; each case lists the charges of the stacks made and the stacks
/// grown.
pub fn a_bought_item_is_made_with_its_rows_charges_test() -> Nil {
  use <- owned_test.run(10_000)
  let cases = [
    ChargeCase(
      why: "a single row of 99 charges",
      item2_id: 14_838,
      quantity: 1,
      max_charges: 99,
      max_stack: Some(1),
      held: [],
      made: [99],
      grown: 0,
    ),
    ChargeCase(
      why: "7 of a stackable row of 1 charge, 3 to a stack, into no stack",
      item2_id: 14_838,
      quantity: 7,
      max_charges: 1,
      max_stack: Some(3),
      held: [],
      made: [1, 1, 1],
      grown: 0,
    ),
    ChargeCase(
      why: "a lot of a stackable row of 1 charge",
      item2_id: 20_791,
      quantity: 1,
      max_charges: 1,
      max_stack: None,
      held: [],
      made: [1],
      grown: 0,
    ),
    ChargeCase(
      why: "a lot with a stack held: a buy never joins it, so the lot is a stack of its own with its row's charges",
      item2_id: 20_791,
      quantity: 1,
      max_charges: 1,
      max_stack: None,
      held: [
        vendor_support.in_bag(guid: 30, item2_id: 20_791, index: 0, count: 5),
      ],
      made: [1],
      grown: 0,
    ),
    ChargeCase(
      why: "a row with no charges",
      item2_id: 14_838,
      quantity: 1,
      max_charges: 0,
      max_stack: None,
      held: [],
      made: [0],
      grown: 0,
    ),
  ]
  list.each(cases, fn(case_) {
    use tables <- item_charge_support.tables_with(
      item2_id: case_.item2_id,
      max_charges: case_.max_charges,
      flags: None,
      max_stack_count: case_.max_stack,
    )
    let purchase =
      asked(
        scene: Scene(
          ..scene(
            unique_id: stock_position(case_.item2_id),
            quantity: case_.quantity,
          ),
          items: list.map(case_.held, fn(item) {
            HeldItem(
              ..item,
              words: store.ItemWords(..item.words, charges: case_.max_charges),
            )
          }),
          tables:,
        ),
      )
    assert list.map(purchase.make, fn(stack) { stack.words.charges })
      == case_.made
      as case_.why
    assert list.length(purchase.grow) == case_.grown as case_.why
  })
}

/// A buy back returns the stack with the charges it was sold with (the entry in memory holds
/// them), not its row's: 14838 as a single row of 99 charges sold holding 40 comes back
/// holding 40, and 20791 (a stackable row of 1 charge) sold holding 1 comes back with 1.
pub fn a_bought_back_item_returns_with_the_charges_it_was_sold_with_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- item_charge_support.tables_with(
    item2_id: 14_838,
    max_charges: 99,
    flags: None,
    max_stack_count: Some(1),
  )
  let entry = fn(id, item2_id, quantity, charges) {
    BuybackEntry(
      buyback_id: id,
      item2_id: Item2Id(item2_id),
      item_guid: id,
      quantity:,
      currency_type_id: 1,
      amount: 10,
      words: store.ItemWords(..store.plain_words, charges:),
    )
  }
  let buyback =
    Buyback(next_id: 3, entries: [
      entry(1, 14_838, 1, 40),
      entry(2, 20_791, 5, 1),
    ])
  let back = fn(buyback_id) {
    asked_back(scene: Scene(..buying_back(buyback_id:), buyback:, tables:))
  }
  assert list.map(back(1).make, fn(stack) { stack.words.charges }) == [40]
    as "the single item holds the 40 it was sold with, not its row's 99"
  assert list.map(back(2).make, fn(stack) { stack.words.charges }) == [1]
    as "the stackable stack holds the 1 it was sold with"
}

/// An item a purchase makes is unbound (`character_item.item_flags` is made 0): a bind-on-equip
/// row bought binds only when it is worn (`0x1403c17d0.equip_confirm`), and a lot bought with a
/// stack held is a stack of its own, since a buy never joins one. The stock is Dorian Walker's,
/// as for the charges.
pub fn items_a_purchase_makes_are_unbound_test() -> Nil {
  use <- owned_test.run(10_000)
  let cases = [
    #("one of a bind-on-equip row", [], [0], 0),
    #(
      "a lot of a bind-on-equip row with a stack held",
      [vendor_support.in_bag(guid: 30, item2_id: 14_838, index: 0, count: 5)],
      [0],
      0,
    ),
  ]
  list.each(cases, fn(case_) {
    let #(why, held, made, grown) = case_
    use tables <- item_flags_support.with_bind_flags(
      item2_id: 14_838,
      bind_flags: item_flags_support.bind_on_equip,
      flags: None,
    )
    let purchase =
      asked(
        scene: Scene(
          ..scene(unique_id: stock_position(14_838), quantity: 1),
          items: held,
          tables:,
        ),
      )
    assert list.map(purchase.make, fn(stack) { stack.words.item_flags }) == made
      as why
    assert list.length(purchase.grow) == grown as why
  })
}

/// A buy back returns the stack with the flags byte it was sold with (the entry in memory
/// holds it): a bound item sold and bought back stays bound, and an unbound one stays unbound.
pub fn a_bought_back_item_returns_with_the_flags_it_was_sold_with_test() -> Nil {
  use <- owned_test.run(10_000)
  let entry = fn(id, item_flags) {
    BuybackEntry(
      buyback_id: id,
      item2_id: Item2Id(14_838),
      item_guid: id,
      quantity: 1,
      currency_type_id: 1,
      amount: 10,
      words: store.ItemWords(..store.plain_words, item_flags:),
    )
  }
  let buyback = Buyback(next_id: 3, entries: [entry(1, 1), entry(2, 0)])
  let back = fn(buyback_id) {
    asked_back(scene: Scene(..buying_back(buyback_id:), buyback:))
  }
  assert list.map(back(1).make, fn(stack) { stack.words.item_flags }) == [1]
    as "the soulbound item comes back soulbound"
  assert list.map(back(2).make, fn(stack) { stack.words.item_flags }) == [0]
    as "the unbound item comes back unbound"
}

pub fn a_buy_back_of_an_id_not_in_the_list_is_refused_with_unknown_item_test() -> Nil {
  use <- owned_test.run(10_000)
  // The list holds ids 2 and 3; id 1 was bought back, 4 was never given, 0 is none.
  let #(effects, logged) = refused_back(scene: buying_back(buyback_id: 4))
  assert logged_code(effects:) == #(LogWarning, 14)
    as "enum 14, Vendor_UnknownItem, with a warning the first time"
  assert vendor_support.frames(effects:) == []
    as "no 0xBD: nothing left the list"
  let again = refused_back(scene: Scene(..buying_back(buyback_id: 4), logged:))
  assert logged_code(effects: again.0) == #(LogDebug, 14)
    as "a debug line the second time"
  assert vendor_support.codes(
      effects: refused_back(scene: buying_back(buyback_id: 1)).0,
    )
    == [14]
    as "an entry already bought back is no longer on the list"
  assert vendor_support.codes(
      effects: refused_back(scene: buying_back(buyback_id: 0)).0,
    )
    == [14]
    as "no entry has the id 0"
  let empty =
    Scene(
      ..buying_back(buyback_id: 2),
      buyback: Buyback(next_id: 1, entries: []),
    )
  assert vendor_support.codes(effects: refused_back(scene: empty).0) == [14]
    as "an empty list holds no id"
  // A list of 2 entries held to 2 by a sale of one stack: entry 1 dropped off the front
  // (`opcode.0xbd`), so the client no longer lists it and cannot ask for it.
  let #(sale, answer) = vendor_support.sale_of_stacks(stacks: 1)
  let #(_, _, dropped, _) =
    vendor_sale.answered_within(
      tables: character_tables.shared(),
      cap: 2,
      sale:,
      items: [],
      currencies: vendor_support.credits(total: 100),
      buyback: vendor_support.buyback_listing(first_id: 1, count: 2),
      answer:,
    )
  assert vendor_support.codes(
      effects: refused_back(
        scene: Scene(..buying_back(buyback_id: 1), buyback: dropped),
      ).0,
    )
    == [14]
    as "an entry the cap dropped off the list is refused as any unknown id is"
}

pub fn a_buy_back_over_the_credits_held_or_the_room_left_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // Entry 2 costs 40: 39 held is one short, 40 held is enough.
  let short =
    Scene(
      ..buying_back(buyback_id: 2),
      credits: vendor_support.credits(total: 39),
    )
  assert vendor_support.codes(effects: refused_back(scene: short).0) == [20]
    as "enum 20, Vendor_NotEnoughCash, against the entry's price"
  let exact =
    Scene(
      ..buying_back(buyback_id: 2),
      credits: vendor_support.credits(total: 40),
    )
  assert asked_back(scene: exact).cost == 40
    as "the credits held may equal the entry's price"
  // The 16 usable slots each hold a full stack of 14838: the 3 items have no place.
  let full =
    list.index_map(list.repeat(Nil, 16), fn(_, index) {
      vendor_support.in_bag(
        guid: 100 + index,
        item2_id: 14_838,
        index:,
        count: 50,
      )
    })
  assert vendor_support.codes(
      effects: refused_back(
        scene: Scene(..buying_back(buyback_id: 2), items: full),
      ).0,
    )
    == [27]
    as "enum 27, Item_InventoryFull: the store is not asked and the list is not changed"
}

/// The buyback list of the sales in other places and currencies: entry 5 is 1 of Item2 16053
/// sold for 60 Glory (CurrencyType 7), entry 6 is 1 of 13176 sold for 78 credits from its
/// worn place.
fn sold_elsewhere() -> Buyback {
  Buyback(next_id: 7, entries: [
    BuybackEntry(
      buyback_id: 5,
      item2_id: Item2Id(16_053),
      item_guid: 41,
      quantity: 1,
      currency_type_id: 7,
      amount: 60,
      words: store.plain_words,
    ),
    BuybackEntry(
      buyback_id: 6,
      item2_id: Item2Id(13_176),
      item_guid: 42,
      quantity: 1,
      currency_type_id: 1,
      amount: 78,
      words: store.plain_words,
    ),
  ])
}

/// The credits and the 80 Glory a player holds for the entries sold in Glory.
fn credits_and_glory() -> Currencies {
  currency.with_amount(
    currencies: vendor_support.credits(total: 100),
    currency_type_id: 7,
    total: 80,
  )
}

pub fn a_buy_back_of_an_entry_sold_for_glory_takes_glory_and_sends_its_total_test() -> Nil {
  use <- owned_test.run(10_000)
  // `opcode.0xba.price`: an entry carries the currency type and the amount its sale paid, and
  // `lua.Vendor.buyback_price` is what the client shows for it. The player holds 100 credits
  // and 80 Glory; entry 5 costs 60 Glory.
  let scene =
    Scene(
      ..buying_back(buyback_id: 5),
      credits: credits_and_glory(),
      buyback: sold_elsewhere(),
    )
  let purchase = asked_back(scene:)
  assert purchase
    == Purchase(
      kind: vendor_purchase.BoughtBack(buyback_id: 5, item_guid: 41),
      satchel: [],
      unit_id: vendor_support.walker_unit,
      item2_id: Item2Id(16_053),
      reuse_item_guid: Some(41),
      items_bought: 1,
      cost: 60,
      currency_type_id: 7,
      held: 80,
      grow: [],
      make: [
        NewStack(
          location: 1,
          bag_index: 0,
          stack_count: 1,
          words: store.plain_words,
        ),
      ],
    )
    as "the entry's 60 Glory against the 80 Glory held, not the credits"
  assert vendor_purchase.request(
      purchase:,
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
    )
    == store.Items(
      store.BuyFromVendor(
        account_id: AccountId(7),
        character_id: store.character_id(42),
        session_epoch: character_support.epoch(1),
        currency_type_id: 7,
        held: 80,
        cost: 60,
        grow: [],
        make: [
          NewStack(
            location: 1,
            bag_index: 0,
            stack_count: 1,
            words: store.plain_words,
          ),
        ],
        item2_id: Item2Id(16_053),
        reuse_item_guid: Some(41),
        satchel: [],
      ),
    )
    as "the store is asked to take the 60 off the 80 Glory held"
  let made =
    vendor_support.in_bag(guid: 500, item2_id: 16_053, index: 0, count: 1)
  let vendor_purchase.Answered(
    currencies: held_currencies,
    buyback:,
    effects:,
    ..,
  ) =
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase:,
      items: [],
      currencies: credits_and_glory(),
      buyback: sold_elsewhere(),
      materials: [],
      answer: Bought(amount: 20, made: [made]),
      now_unix_ms: 0,
    )
  assert currency.held(currencies: held_currencies, currency_type_id: 7) == 20
    as "the Glory the store left: 80 less the entry's 60"
  assert currency.credits(currencies: held_currencies) == 100
    as "the credits are as they were"
  assert list.map(buyback.entries, fn(entry) { entry.buyback_id }) == [6]
    as "entry 5 leaves the list"
  let assert [total, _, removed] = vendor_support.frames(effects:)
    as "a 0x919, a 0x111 for the new stack, then a 0xBD"
  assert total.message_id == currency_changed.message_id
  assert currency_changed.decode(total.body)
    == Ok(CurrencyChanged(kind: 6, total: 20, field_3: 0, field_4: 0))
    as "opcode.0x919: the kind is the currency type 7 - 1, and the total is Glory's"
  assert buyback_removed.decode(removed.body)
    == Ok(buyback_removed.BuybackRemoved(buyback_id: 5))
    as "opcode.0xbd: the id of the entry bought back"
}

pub fn a_buy_back_over_the_amount_held_of_its_currency_is_refused_with_not_enough_cash_test() -> Nil {
  use <- owned_test.run(10_000)
  // Entry 5 costs 60 Glory. 100,000 credits are held, which the entry does not ask for, and
  // 59 Glory is one short; 60 is enough; no Glory row is 0 held.
  let with_glory = fn(glory) {
    Scene(
      ..buying_back(buyback_id: 5),
      credits: currency.with_amount(
        currencies: vendor_support.credits(total: 100_000),
        currency_type_id: 7,
        total: glory,
      ),
      buyback: sold_elsewhere(),
    )
  }
  assert vendor_support.codes(effects: refused_back(scene: with_glory(59)).0)
    == [20]
    as "enum 20, Vendor_NotEnoughCash: the credits held do not pay for an entry in Glory"
  assert asked_back(scene: with_glory(60)).cost == 60
    as "the Glory held may equal the entry's price"
  let none_held =
    Scene(
      ..buying_back(buyback_id: 5),
      credits: vendor_support.credits(total: 100_000),
      buyback: sold_elsewhere(),
    )
  assert vendor_support.codes(effects: refused_back(scene: none_held).0) == [20]
    as "a currency with no held row is 0 held"
}

pub fn a_bought_back_worn_item_returns_to_the_bags_test() -> Nil {
  use <- owned_test.run(10_000)
  // The entry names no place (`opcode.0xba.price`), so item 13176 sold from its worn place
  // (location 0) comes back as a new stack in the first empty inventory slot, here index 1
  // beside a stack at index 0. Wearing it again is left to the player.
  let items = [
    vendor_support.in_bag(guid: 12, item2_id: 20_791, index: 0, count: 5),
  ]
  let scene =
    Scene(
      ..buying_back(buyback_id: 6),
      items:,
      credits: vendor_support.credits(total: 100),
      buyback: sold_elsewhere(),
    )
  let purchase = asked_back(scene:)
  assert purchase.item2_id == Item2Id(13_176)
  assert purchase.cost == 78
  assert purchase.grow == []
  assert purchase.make
    == [
      NewStack(
        location: 1,
        bag_index: 1,
        stack_count: 1,
        words: store.plain_words,
      ),
    ]
    as "a new stack in the bags: the entry holds no worn place"
  let made =
    vendor_support.in_bag(guid: 500, item2_id: 13_176, index: 1, count: 1)
  let vendor_purchase.Answered(
    items: held,
    currencies: held_credits,
    effects:,
    ..,
  ) =
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase:,
      items:,
      currencies: vendor_support.credits(total: 100),
      buyback: scene.buyback,
      materials: [],
      answer: Bought(amount: 22, made: [made]),
      now_unix_ms: 0,
    )
  assert list.contains(held, made) as "the item is held again, in the bags"
  assert currency.credits(currencies: held_credits) == 22
  let assert [_, added, _] = vendor_support.frames(effects:)
    as "a 0x919, a 0x111 and a 0xBD"
  let assert Ok(item_added.ItemAdded(held_item:)) =
    item_added.decode(added.body)
    as "0x111 decodes"
  assert held_item.reason == 16
    as "Item.CodeEnumItemUpdateReason: Buyback is 16"
  assert held_item.item.location == 1
  assert held_item.item.bag_index == 1
}

// ---- random stats ----

/// The bytes that give Item2 48169's three entries the fractions 0.0, 0.5 and 0.99 (the
/// 32-bit numbers 0x00000000, 0x80000000 and 0xFD70A3D7 over 2^32), which pick rows 1, 4 and 5
/// of the item's group (`random_stat_test`): the word 0x0100000000050401.
const bracer_entropy = <<
  0x00000000:size(32),
  0x80000000:size(32),
  0xFD70A3D7:size(32),
>>

/// The frame of a 0x111 among the effects, decoded.
fn added_item(effects effects: List(Effect)) -> item_added.ItemAdded {
  let assert [added] =
    list.filter(vendor_support.frames(effects:), fn(frame) {
      frame.message_id == item_added.message_id
    })
    as "one 0x111"
  let assert Ok(item) = item_added.decode(added.body) as "0x111 decodes"
  item
}

/// A buy back returns the item with the word it was sold with: the entry's word is the new
/// stack's, no entropy is asked for, and the 0x111 carries it (`opcode.0xba.random_stats`).
pub fn buying_back_an_item_keeps_its_word_and_draws_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let word = 0x0100000000030201
  let item2_id = fixture_tables.root("Item2", 48_169)
  let scene =
    Scene(
      ..buying_back(buyback_id: 9),
      buyback: Buyback(next_id: 10, entries: [
        BuybackEntry(
          buyback_id: 9,
          item2_id: Item2Id(item2_id),
          item_guid: 31,
          quantity: 1,
          currency_type_id: 1,
          amount: 40,
          words: store.ItemWords(..store.plain_words, random_stats: word),
        ),
      ]),
    )
  let purchase = asked_back(scene:)
  assert purchase.make
    == [
      NewStack(
        location: 1,
        bag_index: 0,
        stack_count: 1,
        words: store.ItemWords(..store.plain_words, random_stats: word),
      ),
    ]
    as "the stack is placed with the word the item was sold with"
  assert vendor_purchase.entropy_needed(
      purchase:,
      tables: character_tables.shared(),
    )
    == 0
    as "a buy back draws no entropy"
  assert vendor_purchase.rolled(
      purchase:,
      tables: character_tables.shared(),
      entropy: <<>>,
    )
    == purchase
    as "and no roll replaces the word"
  let made =
    HeldItem(
      ..vendor_support.in_bag(guid: 500, item2_id:, index: 0, count: 1),
      words: store.ItemWords(..store.plain_words, random_stats: word),
    )
  let vendor_purchase.Answered(effects:, ..) =
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase:,
      items: [],
      currencies: vendor_support.credits(total: 100),
      buyback: scene.buyback,
      materials: [],
      answer: Bought(amount: 60, made: [made]),
      now_unix_ms: 0,
    )
  assert added_item(effects:).held_item.item.random_stats == word
    as "opcode.0x111: the item is sent with its word"
}

/// A bought item with random stat entries is made with a roll: Item2 48169 has three kind-2
/// entries, 4 bytes of entropy each, and the bytes of `random_stat_test`'s pick give the word
/// 0x0100000000050401, which the 0x111 carries (`opcode.0x111.shared_item_random_stats`), with
/// the list `list_a` empty.
pub fn buying_a_random_stat_item_rolls_it_and_sends_the_word_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let item2_id = fixture_tables.root("Item2", 48_169)
  let scene =
    Scene(
      ..scene(unique_id: 1, quantity: 1),
      vendors: vendor_support.stocking_items(creature_ids: [74_812], items: [
        item2_id,
      ]),
    )
  let purchase = asked(scene:)
  assert vendor_purchase.entropy_needed(purchase:, tables:) == 12
    as "ItemStat 432 has three kind-2 entries, 4 bytes each, for the one stack made"
  let rolled =
    vendor_purchase.rolled(purchase:, tables:, entropy: bracer_entropy)
  assert rolled.make
    == [
      NewStack(
        location: 1,
        bag_index: 0,
        stack_count: 1,
        words: store.ItemWords(
          ..store.plain_words,
          random_stats: 0x0100000000050401,
          refund: Some(store.Refund(
            until_unix_ms: two_hours_ms,
            unit_price: 45_000,
            currency_type_id: 1,
          )),
        ),
      ),
    ]
    as "the stack is made with the rolled word"
  let made =
    HeldItem(
      ..vendor_support.in_bag(guid: 500, item2_id:, index: 0, count: 1),
      words: store.ItemWords(
        ..store.plain_words,
        random_stats: 0x0100000000050401,
      ),
    )
  let vendor_purchase.Answered(effects:, ..) =
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase: rolled,
      items: [],
      currencies: vendor_support.credits(total: 100_000),
      buyback: held_back(),
      materials: [],
      answer: Bought(amount: 0, made: [made]),
      now_unix_ms: 0,
    )
  let sent = added_item(effects:).held_item.item
  assert sent.random_stats == 0x0100000000050401
    as "the 0x111 is sent with the word"
  assert sent.stat_multipliers == [] as "the item's list is empty"
}

/// An item with no random stat entry is made with no roll: Item2 1375's ItemStat 4 has one
/// kind-1 entry and no kind-2 entry, so no byte is drawn and the word is 0.
pub fn buying_an_item_without_random_stats_draws_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let item2_id = fixture_tables.root("Item2", 1375)
  let scene =
    Scene(
      ..scene(unique_id: 1, quantity: 1),
      vendors: vendor_support.stocking_items(creature_ids: [74_812], items: [
        item2_id,
      ]),
    )
  let purchase = asked(scene:)
  assert vendor_purchase.entropy_needed(purchase:, tables:) == 0
    as "no kind-2 entry, no byte"
  let rolled = vendor_purchase.rolled(purchase:, tables:, entropy: <<>>)
  assert rolled == purchase as "nothing is rolled"
  let made =
    HeldItem(
      ..vendor_support.in_bag(guid: 500, item2_id:, index: 0, count: 1),
      words: store.ItemWords(..store.plain_words, random_stats: 0),
    )
  let vendor_purchase.Answered(effects:, ..) =
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase: rolled,
      items: [],
      currencies: vendor_support.credits(total: 100_000),
      buyback: held_back(),
      materials: [],
      answer: Bought(amount: 0, made: [made]),
      now_unix_ms: 0,
    )
  assert added_item(effects:).held_item.item.random_stats == 0x0100000000000000
    as "0x14040bd50: nothing was rolled, and armor is sent as version 1 with no choice"
}

/// A buy and a buy back take credits, so the total drops: the 0x919 sets it and no 0xDD
/// follows (`opcode.0xdd`: a spend is no gain, and the client's amount check refuses 0 or
/// less).
pub fn a_buy_sends_no_gain_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(purchase, items) = a_full_stack_and_an_empty_slot()
  let made =
    vendor_support.in_bag(guid: 500, item2_id: 14_838, index: 0, count: 3)
  let vendor_purchase.Answered(effects: bought, ..) =
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase:,
      items:,
      currencies: vendor_support.credits(total: 1000),
      buyback: held_back(),
      materials: [],
      answer: Bought(amount: 665, made: [made]),
      now_unix_ms: 0,
    )
  assert list.map(vendor_support.frames(effects: bought), fn(frame) {
      frame.message_id
    })
    |> list.contains(currency_changed.message_id)
    as "a buy sets the new total with a 0x919"
  assert !list.any(vendor_support.frames(effects: bought), fn(frame) {
    frame.message_id == currency_gained.message_id
  })
    as "opcode.0xdd: a buy is a spend, so no gain line"
  let back = buying_back(buyback_id: 2)
  let back_purchase =
    asked_back(
      scene: Scene(..back, credits: vendor_support.credits(total: 100)),
    )
  let vendor_purchase.Answered(effects: bought_back, ..) =
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase: back_purchase,
      items: [],
      currencies: vendor_support.credits(total: 100),
      buyback: back.buyback,
      materials: [],
      answer: Bought(amount: 60, made: [
        vendor_support.in_bag(guid: 501, item2_id: 14_838, index: 0, count: 1),
      ]),
      now_unix_ms: 0,
    )
  assert list.map(vendor_support.frames(effects: bought_back), fn(frame) {
      frame.message_id
    })
    |> list.contains(currency_changed.message_id)
    as "a buy back sets the new total with a 0x919"
  assert !list.any(vendor_support.frames(effects: bought_back), fn(frame) {
    frame.message_id == currency_gained.message_id
  })
    as "opcode.0xdd: a buy back is a spend, so no gain line"
}

// ---- items a development command gives ----
//
// Expected values: the Item2 rows (`fixture_tables`, the client's own): 90021 has maxStackCount
// 1 and maxCharges 5, 14838 stacks to 50 with maxCharges 1, 37649 has maxStackCount 1,
// maxCharges 1 and expirationTimeMinutes 30. The reason is `Item.CodeEnumItemUpdateReason` 4
// (Cheat), which the client shows as one loot-channel notice (`opcode.0x111.reason_cheat`).
// Where the items go is the buy's choice (see above). The texts of the system lines are the
// design's choices for the development commands.

/// The stack a given item is made as: a stack of `count` at `bag_index` with `charges` and
/// `expires_at_unix_ms`.
fn made_stack(
  bag_index bag_index: Int,
  count count: Int,
  charges charges: Int,
  expires_at_unix_ms expires_at_unix_ms: Option(Int),
) -> store.NewStack {
  NewStack(
    location: 1,
    bag_index:,
    stack_count: count,
    words: store.ItemWords(..store.plain_words, charges:, expires_at_unix_ms:),
  )
}

/// The rule's answer to a command that gives `count` of `item2_id`: the purchase it asks the
/// store for, or the text of the one system line that refuses it.
fn given_as(
  item2_id item2_id: Int,
  count count: Int,
  items items: List(HeldItem),
  credits credits: Currencies,
  now_unix_ms now_unix_ms: Int,
) -> Result(vendor_purchase.Purchase, List(Int)) {
  let assert Ok(taken) =
    vendor_purchase.given(
      item2_id: Item2Id(item2_id),
      count:,
      items:,
      currencies: credits,
      tables: character_tables.shared(),
      now_unix_ms:,
      materials: [],
      logged: set.new(),
    )
    as "the Item2 rows are in the tables"
  case taken {
    Asks(purchase:, ..) -> Ok(purchase)
    Refused(effects:, ..) -> {
      let assert [Send(frame:)] = effects
        as "a refusal of given items is one system line and no 0x106"
      let assert Ok(line) = chat_line.decode(frame.body)
      Error(line.text)
    }
  }
}

/// The purchase the rule asks the store for: `count` of the Item2 for no credits.
fn given_purchase(
  make make: List(store.NewStack),
  grow grow: List(store.StackGrowth),
  item2_id item2_id: Int,
  count count: Int,
  held held: Int,
) -> vendor_purchase.Purchase {
  Purchase(
    kind: vendor_purchase.Given,
    satchel: [],
    unit_id: 0,
    item2_id: Item2Id(item2_id),
    reuse_item_guid: None,
    items_bought: count,
    cost: 0,
    currency_type_id: 1,
    held:,
    grow:,
    make:,
  )
}

pub fn a_given_item_is_a_purchase_of_no_cost_that_places_like_a_buy_test() -> Nil {
  use <- owned_test.run(10_000)
  let no_credits = currency.from_held(held: [])
  let none = None
  list.each(
    [
      #(
        "90021 into an empty bag is one stack at the first slot with the row's 5 charges, and a character with no credits row holds 0",
        given_as(
          item2_id: 90_021,
          count: 1,
          items: [],
          credits: no_credits,
          now_unix_ms: 0,
        ),
        Ok(given_purchase(
          make: [
            made_stack(
              bag_index: 0,
              count: 1,
              charges: 5,
              expires_at_unix_ms: none,
            ),
          ],
          grow: [],
          item2_id: 90_021,
          count: 1,
          held: 0,
        )),
      ),
      #(
        "90021 does not stack (maxStackCount 1): three items are three stacks, lowest slots first",
        given_as(
          item2_id: 90_021,
          count: 3,
          items: [],
          credits: no_credits,
          now_unix_ms: 0,
        ),
        Ok(given_purchase(
          make: [
            made_stack(
              bag_index: 0,
              count: 1,
              charges: 5,
              expires_at_unix_ms: none,
            ),
            made_stack(
              bag_index: 1,
              count: 1,
              charges: 5,
              expires_at_unix_ms: none,
            ),
            made_stack(
              bag_index: 2,
              count: 1,
              charges: 5,
              expires_at_unix_ms: none,
            ),
          ],
          grow: [],
          item2_id: 90_021,
          count: 3,
          held: 0,
        )),
      ),
      #(
        "14838 stacks to 50: 5 items grow the held 48 by 2 and make a stack of 3",
        given_as(
          item2_id: 14_838,
          count: 5,
          items: [
            vendor_support.in_bag(
              guid: 12,
              item2_id: 14_838,
              index: 3,
              count: 48,
            ),
          ],
          credits: no_credits,
          now_unix_ms: 0,
        ),
        Ok(given_purchase(
          make: [
            made_stack(
              bag_index: 0,
              count: 3,
              charges: 1,
              expires_at_unix_ms: none,
            ),
          ],
          grow: [StackGrowth(item_guid: 12, held_count: 48, new_count: 50)],
          item2_id: 14_838,
          count: 5,
          held: 0,
        )),
      ),
      #(
        "a full bag has no place for one more item",
        given_as(
          item2_id: 90_021,
          count: 1,
          items: vendor_support.full_bag(item2_id: 14_838),
          credits: no_credits,
          now_unix_ms: 0,
        ),
        Error(bit_stream.utf16_units("bag full: no room for 1 x Item2 90021")),
      ),
      #(
        "37649 runs out its expirationTimeMinutes of 30 after it is made",
        given_as(
          item2_id: 37_649,
          count: 1,
          items: [],
          credits: no_credits,
          now_unix_ms: 1_000_000,
        ),
        Ok(given_purchase(
          make: [
            made_stack(
              bag_index: 0,
              count: 1,
              charges: 1,
              expires_at_unix_ms: Some(1_000_000 + 30 * 60_000),
            ),
          ],
          grow: [],
          item2_id: 37_649,
          count: 1,
          held: 0,
        )),
      ),
      #(
        "a count of 10^26 does not fit the bag, however large",
        given_as(
          item2_id: 90_021,
          count: 100_000_000_000_000_000_000_000_000,
          items: [],
          credits: no_credits,
          now_unix_ms: 0,
        ),
        Error(bit_stream.utf16_units(
          "bag full: no room for 100000000000000000000000000 x Item2 90021",
        )),
      ),
      #(
        "the purchase holds the credits the character has, at a cost of 0 in currency type 1",
        given_as(
          item2_id: 90_021,
          count: 1,
          items: [],
          credits: vendor_support.credits(total: 700),
          now_unix_ms: 0,
        ),
        Ok(given_purchase(
          make: [
            made_stack(
              bag_index: 0,
              count: 1,
              charges: 5,
              expires_at_unix_ms: none,
            ),
          ],
          grow: [],
          item2_id: 90_021,
          count: 1,
          held: 700,
        )),
      ),
    ],
    fn(row) {
      assert row.1 == row.2 as row.0
    },
  )
}

pub fn a_given_items_answer_sends_the_stack_frames_with_reason_4_then_one_system_line_and_no_credit_frame_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [
    vendor_support.in_bag(guid: 12, item2_id: 14_838, index: 3, count: 48),
  ]
  let assert Ok(purchase) =
    given_as(
      item2_id: 14_838,
      count: 5,
      items:,
      credits: vendor_support.credits(total: 700),
      now_unix_ms: 0,
    )
    as "the items fit"
  let bag =
    vendor_support.in_bag(guid: 500, item2_id: 14_838, index: 0, count: 3)
  let made = HeldItem(..bag, words: store.ItemWords(..bag.words, charges: 1))
  let answered = fn(answer) {
    vendor_purchase.answered(
      tables: character_tables.shared(),
      purchase:,
      items:,
      currencies: vendor_support.credits(total: 700),
      buyback: held_back(),
      materials: [],
      answer:,
      now_unix_ms: 0,
    )
  }
  // The store made the stack and the credits row is as it was.
  let vendor_purchase.Answered(
    items: held,
    currencies: held_credits,
    buyback:,
    effects:,
    ..,
  ) = answered(Bought(amount: 700, made: [made]))
  assert buyback == held_back()
    as "a given item leaves the buyback list as it was"
  assert currency.credits(currencies: held_credits) == 700
    as "no credit was taken"
  assert list.sort(held, fn(a, b) { int.compare(a.item_guid, b.item_guid) })
    == [
      vendor_support.in_bag(guid: 12, item2_id: 14_838, index: 3, count: 50),
      made,
    ]
    as "the grown stack holds 50 and the new stack has the guid the store gave"
  let assert [grown, added, told] = vendor_support.frames(effects:)
    as "a 0x17F for the grown stack, a 0x111 for the new one and one system line: no 0x919"
  assert item_count_changed.decode(grown.body)
    == Ok(ItemCountChanged(item_guid: 12, count: 50, reason: 4))
    as "Item.CodeEnumItemUpdateReason: Cheat is 4"
  assert added.message_id == item_added.message_id
  assert added_item(effects:).held_item.reason == 4
    as "Item.CodeEnumItemUpdateReason: Cheat is 4"
  let assert Ok(line) = chat_line.decode(told.body)
  assert line.text == bit_stream.utf16_units("gave 5 x Item2 14838")
  assert list.length(effects) == 3 as "no log and no 0x106 for a saved gift"
  // A store that saved nothing: the log and one line, never the vendor's 0x106.
  list.each(
    [
      #(ItemsNotSaved, LogWarning, "a later login"),
      #(SaveRefused(constraint: "item_place_key"), LogError, "item_place_key"),
    ],
    fn(row) {
      let vendor_purchase.Answered(
        items: held,
        currencies: held_credits,
        effects:,
        ..,
      ) = answered(row.0)
      assert held == items as "no item changed"
      assert currency.credits(currencies: held_credits) == 700
      let assert [Log(level:, text:), Send(frame:)] = effects
        as "a log line and one system line, and no 0x106"
      assert level == row.1
      assert string.contains(text, row.2)
      assert string.contains(text, "the gift of 5 of Item2 14838")
        as "the log names the gift, not a purchase"
      let assert Ok(line) = chat_line.decode(frame.body)
      assert line.text == bit_stream.utf16_units("not given: 5 x Item2 14838")
    },
  )
}

/// An item whose Item2 row holds flags 0x4000 is deprecated (`item_property.is_deprecated`): a
/// buy or a buy back of one is answered 14 Vendor_UnknownItem and a drop of one is lost, and
/// nothing is asked of the store. The stock holds 14838 as the load built it, and the tables
/// the buy reads then flag it, so the buy meets the item the load would have left out.
pub fn buying_stand_in_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.changed(table: "Item2", id: 14_838, with: [
    #("flags", planted_table.Integer(0x4000)),
  ])
  assert refused(
      scene: Scene(..scene(unique_id: position_14838, quantity: 1), tables:),
    )
    == [Refuse(code: 14)]
    as "the buy of the deprecated item is answered 14 and the store is not asked"
  let #(effects, _) =
    refused_back(scene: Scene(..buying_back(buyback_id: 2), tables:))
  assert effects == [Refuse(code: 14)]
    as "the buy back of one the player sold is answered 14 too"
  let assert Ok(vendor_purchase.Refused(effects: lost, ..)) =
    vendor_purchase.looted(
      item2_id: Item2Id(14_838),
      count: 1,
      items: [],
      currencies: vendor_support.credits(total: 0),
      tables:,
      now_unix_ms: 0,
      materials: [],
      logged: set.new(),
    )
    as "a drop of the deprecated item is refused, nothing is asked of the store"
  let assert [Log(level: LogInfo, text:)] = lost
    as "the lost drop is logged, as one for a full bag is"
  assert string.contains(text, "was lost: it is a deprecated item")
  assert asked(scene: scene(unique_id: position_20791, quantity: 1)).item2_id
    == Item2Id(20_791)
    as "an item whose row has no such flag is still bought"
}

/// Material 11 is TradeskillMaterial row 11, whose `item2IdStatRevolution` is Item2 14781
/// (`TradeskillMaterial.tsv`), the item the satchel tests use.
const omniplasm = 14_781

const omniplasm_material = 11

/// A purchase of each kind that changes material 11 from 3 to 5, the shape a drop or a gift of 2
/// omniplasm leaves; a buy and a buy back change none (`routed` sends them to the bags whole).
fn purchases_of_each_kind() -> List(
  #(vendor_purchase.Kind, vendor_purchase.Purchase),
) {
  let base =
    given_purchase(make: [], grow: [], item2_id: omniplasm, count: 2, held: 0)
  let change = [
    MaterialChange(material_id: omniplasm_material, held: 3, after: 5),
  ]
  list.map(
    [
      #(vendor_purchase.Looted, change),
      #(vendor_purchase.Taking(loot_id: 7), change),
      #(vendor_purchase.Given, change),
      #(vendor_purchase.Bought, []),
      #(vendor_purchase.BoughtBack(buyback_id: 2, item_guid: 21), []),
    ],
    fn(row) { #(row.0, Purchase(..base, kind: row.0, satchel: row.1)) },
  )
}

fn three_omniplasm() -> List(HeldMaterial) {
  [HeldMaterial(material_id: omniplasm_material, count: 3)]
}

fn answer_to(
  purchase purchase: vendor_purchase.Purchase,
  materials materials: List(HeldMaterial),
  answer answer: store.ItemsAnswer,
) -> vendor_purchase.Answered {
  vendor_purchase.answered(
    tables: character_tables.shared(),
    purchase:,
    items: [],
    currencies: vendor_support.credits(total: 0),
    buyback: held_back(),
    materials:,
    answer:,
    now_unix_ms: 0,
  )
}

pub fn a_saved_purchase_answer_carries_the_satchel_after_its_changes_test() -> Nil {
  use <- owned_test.run(10_000)
  // The satchel the answer returns is what `supply_satchel.after` makes of the held counts and
  // the purchase's changes: 3 held and 2 more are 5; a purchase with no change leaves the 3.
  list.each(purchases_of_each_kind(), fn(row) {
    let #(kind, purchase) = row
    let answered =
      answer_to(
        purchase:,
        materials: three_omniplasm(),
        answer: Bought(amount: 0, made: []),
      )
    let expected = case purchase.satchel {
      [] -> three_omniplasm()
      _ -> [HeldMaterial(material_id: omniplasm_material, count: 5)]
    }
    assert answered.satchel == expected
      as { "the satchel after a saved " <> string.inspect(kind) }
  })
}

pub fn an_answer_that_saved_nothing_leaves_the_satchel_as_it_was_test() -> Nil {
  use <- owned_test.run(10_000)
  // The changes a purchase carried are not applied when the store saved nothing, whatever its kind.
  list.each(
    [ItemsNotSaved, SaveRefused(constraint: "item_place_key")],
    fn(answer) {
      list.each(purchases_of_each_kind(), fn(row) {
        let #(kind, purchase) = row
        let answered =
          answer_to(purchase:, materials: three_omniplasm(), answer:)
        assert answered.satchel == three_omniplasm()
          as { string.inspect(answer) <> " of a " <> string.inspect(kind) }
      })
    },
  )
}

pub fn a_saved_take_names_its_drop_and_no_other_purchase_does_test() -> Nil {
  use <- owned_test.run(10_000)
  // Only a take the store saved takes its drop out of the holder; the same take not saved keeps
  // the drop held (a full bag keeps the item, Jim's decision of 2026-12-11).
  list.each(purchases_of_each_kind(), fn(row) {
    let #(kind, purchase) = row
    let saved =
      answer_to(purchase:, materials: [], answer: Bought(amount: 0, made: []))
    assert saved.took
      == case kind {
        vendor_purchase.Taking(loot_id:) -> Ok(loot_id)
        _ -> Error(Nil)
      }
      as { "the drop a saved " <> string.inspect(kind) <> " took" }
    let unsaved = answer_to(purchase:, materials: [], answer: ItemsNotSaved)
    assert unsaved.took == Error(Nil)
      as { "no drop left the holder for a " <> string.inspect(kind) }
  })
}

pub fn a_bought_or_bought_back_material_goes_to_the_bags_whole_whatever_the_satchel_holds_test() -> Nil {
  use <- owned_test.run(10_000)
  // `routed` is the one place that sends a bought or bought back item to the bags whole: the
  // satchel the rule holds is handed to both and neither takes any of it.
  let stocked =
    vendor_support.stocking_items(creature_ids: [74_812], items: [omniplasm])
  let entry =
    BuybackEntry(
      buyback_id: 4,
      item2_id: Item2Id(omniplasm),
      item_guid: 51,
      quantity: 5,
      currency_type_id: 1,
      amount: 50,
      words: store.plain_words,
    )
  list.each(
    [
      #("none held", []),
      #("249 held", [
        HeldMaterial(material_id: omniplasm_material, count: 249),
      ]),
    ],
    fn(row) {
      let #(why, materials) = row
      let buy =
        asked(
          scene: Scene(
            ..scene(unique_id: 1, quantity: 3),
            vendors: stocked,
            materials:,
          ),
        )
      let back =
        asked_back(
          scene: Scene(
            ..buying_back(buyback_id: 4),
            buyback: Buyback(next_id: 5, entries: [entry]),
            materials:,
          ),
        )
      list.each([#("a buy", buy), #("a buy back", back)], fn(bought) {
        let #(what, purchase) = bought
        let made =
          list.fold(purchase.make, 0, fn(sum, stack) { sum + stack.stack_count })
        assert purchase.satchel == []
          as { what <> " changes no satchel count, " <> why }
        assert purchase.grow == [] && made == purchase.items_bought
          as {
            what
            <> " puts all "
            <> int.to_string(purchase.items_bought)
            <> " in the bags, "
            <> why
          }
      })
    },
  )
}

pub fn a_bought_back_armor_asks_the_store_for_the_item_id_it_was_sold_with_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 1139 does not stack and was sold as the item 31. `opcode.0x111.guid`: the client
  // takes a 0x111 with an id a 0x148 removed; an item's elements come from its id.
  let buyback =
    Buyback(next_id: 2, entries: [
      BuybackEntry(
        buyback_id: 1,
        item2_id: Item2Id(1139),
        item_guid: 31,
        quantity: 1,
        currency_type_id: 1,
        amount: 40,
        words: store.plain_words,
      ),
    ])
  let purchase =
    asked_back(scene: Scene(..buying_back(buyback_id: 1), buyback:))
  assert purchase.reuse_item_guid == Some(31)
    as "the armor is bought back as the item it was"
  let assert store.Items(store.BuyFromVendor(reuse_item_guid:, ..)) =
    vendor_purchase.request(
      purchase:,
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
    )
    as "a buy back is saved as a purchase"
  assert reuse_item_guid == Some(31) as "the store is asked for that id"
}

/// The scene of a buy of `quantity` of position 1 from a walker selling `item2_id`, holding
/// `items`.
fn buying_of(
  item2_id item2_id: Int,
  quantity quantity: Int,
  items items: List(HeldItem),
) -> Scene {
  Scene(
    ..scene(unique_id: 1, quantity:),
    items:,
    vendors: vendor_support.stocking_items(creature_ids: [74_812], items: [
      item2_id,
    ]),
  )
}

/// A stack of `count` of Item2 `item2_id` at a place.
fn holding(
  item2_id item2_id: Int,
  location location: Int,
  count count: Int,
) -> HeldItem {
  item_builder.made(
    item_guid: 90,
    item2_id: Item2Id(item2_id),
    stack: NewStack(
      location:,
      bag_index: 0,
      stack_count: count,
      words: store.plain_words,
    ),
  )
}

/// Item2 2900 (bindFlags bit 0, stacks to 1) and 20785 (bindFlags bit 0, stacks to 10, a lot
/// of 1) are unique: the client holds at most one full stack of them, counted over what is
/// worn, in the bags and in the bank (`0x140672150`, `Item2.bindFlags`). A buy or buy back
/// that would pass it answers 30 (Item_Unique). A drop taken from loot is not a buy, so it is
/// not held to it here.
pub fn a_buy_of_a_unique_item_already_held_is_refused_30_test() -> Nil {
  use <- owned_test.run(60_000)
  [0, 1, 2]
  |> list.each(fn(location) {
    let effects =
      refused(
        scene: buying_of(item2_id: 2900, quantity: 1, items: [
          holding(item2_id: 2900, location:, count: 1),
        ]),
      )
    assert list.contains(effects, Refuse(30))
      as { "one is held at location " <> int.to_string(location) }
  })
  assert asked(scene: buying_of(item2_id: 2900, quantity: 1, items: [])).items_bought
    == 1
    as "none held: the buy is asked"
  let held = [holding(item2_id: 20_785, location: 1, count: 8)]
  assert list.contains(
    refused(scene: buying_of(item2_id: 20_785, quantity: 3, items: held)),
    Refuse(30),
  )
    as "8 held and 3 bought is over the 10 the client holds"
  assert asked(scene: buying_of(item2_id: 20_785, quantity: 2, items: held)).items_bought
    == 2
    as "8 held and 2 bought is the 10 the client holds"
  let buyback =
    Buyback(next_id: 2, entries: [
      BuybackEntry(
        buyback_id: 1,
        item2_id: Item2Id(2900),
        item_guid: 91,
        quantity: 1,
        currency_type_id: 1,
        amount: 1,
        words: store.plain_words,
      ),
    ])
  let back = fn(items) { Scene(..buying_back(buyback_id: 1), buyback:, items:) }
  let assert Ok(Refused(effects:, ..)) =
    taken_back(scene: back([holding(item2_id: 2900, location: 1, count: 1)]))
    as "sold, bought again, then bought back: the second is refused"
  assert list.contains(effects, Refuse(30))
  let assert Ok(Asks(..)) = taken_back(scene: back([]))
    as "with none held the sold one is bought back"
  let assert Ok(Asks(..)) =
    vendor_purchase.looted(
      item2_id: Item2Id(2900),
      count: 1,
      materials: [],
      items: [holding(item2_id: 2900, location: 1, count: 1)],
      currencies: vendor_support.credits(total: 0),
      tables: character_tables.shared(),
      now_unix_ms: 0,
      logged: set.new(),
    )
    as "a loot take is not refused"
  Nil
}

/// Item2 18010 has tradeskill additive 30 and a computed buy price of 7 (`0x14040bee0` over
/// its row), Item2 14838 none and a price of 67. The client multiplies a credit price by the
/// vendor's buy multiplier, except for an additive, which it multiplies by the player's
/// tradeskill bonus factor instead, 1.0 here, as talents are not built (`0x14041bf80`).
pub fn an_additive_is_priced_without_the_vendors_multiplier_test() -> Nil {
  use <- owned_test.run(60_000)
  let vendors =
    vendor_support.stocking_at(
      creature_ids: [74_812],
      items: [18_010, 14_838],
      buy_multiplier: 2.0,
    )
  let buy = fn(position) {
    asked(scene: Scene(..scene(unique_id: position, quantity: 1), vendors:))
  }
  assert buy(1).cost == 7 as "the additive's price is not multiplied"
  assert buy(2).cost == 134 as "another item's price is"
}

/// Item2 20587's row asks 1,250 of currency type 2 and no credits (`0x14040d160`): the buy
/// takes that currency, unscaled by the vendor's multiplier (`0x14041bf80` scales credits
/// alone), the refund it stamps names it, and a sale inside the window pays it back.
pub fn a_vendor_item_priced_in_another_currency_charges_that_currency_test() -> Nil {
  use <- owned_test.run(60_000)
  let vendors =
    vendor_support.stocking_at(
      creature_ids: [74_812],
      items: [20_587],
      buy_multiplier: 2.0,
    )
  let credits =
    currency.with_amount(
      currencies: vendor_support.credits(total: 100),
      currency_type_id: 2,
      total: 5000,
    )
  let buy =
    Scene(
      ..scene(unique_id: 1, quantity: 1),
      vendors:,
      credits:,
      now_unix_ms: now,
    )
  let purchase = asked(scene: buy)
  assert purchase.currency_type_id == 2
  assert purchase.cost == 1250 as "unscaled"
  assert purchase.held == 5000
  let assert [stack] = purchase.make as "one stack is made"
  assert stack.words.refund
    == Some(store.Refund(
      until_unix_ms: now + two_hours_ms,
      unit_price: 1250,
      currency_type_id: 2,
    ))
    as "the refund names the currency paid"
  let item = item_builder.made(item_guid: 92, item2_id: Item2Id(20_587), stack:)
  let assert Ok(vendor_sale.Asks(sale:, ..)) =
    vendor_sale.take(
      asked: character_intent_support.stack_sale(body: sale_body(
        bag_index: stack.bag_index,
      )),
      items: [item],
      currencies: credits,
      opened: vendor_support.walkers_window(),
      life: player_life.own(life: player_life_support.alive()),
      player: Player(
        race_id: id.RaceId(1),
        faction: player_faction.Dominion,
        place: connection_support.entry_place(),
        level: 1,
      ),
      facts: facts_support.at(
        picture: vendor_support.picture_with_walker(gap: 1.0),
        now_ms: 0,
      ),
      tables: character_tables.shared(),
      vendors:,
      now_unix_ms: now,
      logged: set.new(),
    )
    as "the sale passes every check"
  assert sale.currency_type_id == 2 && sale.first.paid == 1250
    as "the refund price, in the currency the refund names"
}

/// 0x166 for the whole stack of one item at an inventory slot.
fn sale_body(bag_index bag_index: Int) -> BitArray {
  let assert Ok(body) =
    vendor_sale_message.encode(vendor_sale_message.VendorSale(
      place: ItemPlace(location: 1, bag_index:),
      quantity: 1,
    ))
    as "a place and a quantity of 32 bits fit the message"
  body
}
