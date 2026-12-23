//// The player's sale to the open vendor (`genesis_prime/character/vendor/vendor_sale`): the client's
//// 0x0166 and 0x0167 taken against the held items and credits, and the store's answer to
//// the sale it asked for. Expected values come from these places.
//// - `opcode.0x166` and `0x1403d6a10` (CheckItemSellable): the body is the item's place
////   (location, bag index) and a quantity; the client's own checks give the codes
////   (`GameLib.CodeEnumGenericError`): 24 Vendor_NoQuantity, 19 a quantity over the count
////   (a held count of 0 reads as 1), 11 Vendor_StackSize for more than one of an item that
////   does not stack, 25 Vendor_BagIsNotEmpty for a bag at location 0, 23 for the bank
////   (locations 2 and 3) and for an item the vendor will not buy; the sender sends nothing
////   for a dead player (2 PlayerBusy), for no vendor interaction (16) or for a dead vendor
////   (23), and range checks the vendor with 6.0 between the two edges (17 Vendor_TooFar).
//// - `0x14040d160.sell_cleared`, `0x14040bfb0`: an item sells for max(1, trunc(buy price x
////   GameFormula 1026's 0.15)) in 32-bit floats, or for its own SellToVendor credit amount;
////   `0x14041bcc0.formula`: the vendor pays the base times its sell multiplier, cut to a
////   whole credit, for each item. The bases here are those of `item_price_test`: 14838 10,
////   20791 1, 13176 78, 4753 42, 175, 176 and 177 1 each, and 0 for 1154 and 74201.
//// - `0x1403d6a10`, `item.bags_sellable`: a bag in the bags sells whatever it holds.
//// - `lua.Item.CodeEnumItem2Category` (Junk is 94), `opcode.0x167`, Vendor.lua l.520 to 537:
////   sell junk sells every junk stack that sells, whole.
//// - `GetCurrencyCap.entitlement_14`: the credits cap is GameFormula 1115's dataint0, 500,000.
//// - `opcode.0x919`, `Item.CodeEnumItemUpdateReason` (7 Vendor makes the client show
////   "Sold <item>"), `opcode.0xba.price`: the answer is a 0x919 of kind 0 with the new
////   total, then for each stack a 0x148 (whole) or 0x17F (part) and a 0xBA that adds the
////   entry to the Buyback list, its amount the credits paid and its currency type 1.
//// - `opcode.0xba.random_stats`: the entry's five multipliers (fields 9 to 13) are the float
////   1.0, 0x3f800000, so a fixed-budget stat keeps its value (`entry`, `entry_in`).
//// - Where the server chooses: which 0x106 the server's own checks of a stale client give
////   (16, 2, 59, 62 and 18), and the logs.

import genesis_prime/character/character_frame
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/vendor/vendor
import genesis_prime/character/vendor/vendor_sale.{
  type Taken, Asks, Refused, Sale, SoldItem,
}
import genesis_prime/character/vendor/vendor_trade.{type Effect, Log, Refuse}
import genesis_prime/data/message/buyback_added
import genesis_prime/data/message/buyback_entry
import genesis_prime/data/message/buyback_removed
import genesis_prime/data/message/currency_changed.{CurrencyChanged}
import genesis_prime/data/message/currency_gained.{CurrencyGained}
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed.{ItemCountChanged}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_removed.{ItemRemoved}
import genesis_prime/data/message/vendor_sale as vendor_sale_message
import genesis_prime/data/message/vendor_sell_junk
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogDebug, LogError, LogWarning}
import genesis_prime/platform/store/store.{type HeldItem, HeldItem}
import genesis_prime/shared/creature/creature_combat.{type Hostile, Hostile}
import genesis_prime/shared/item/buyback.{Buyback, BuybackEntry}
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/unit/interaction_player.{Player}
import genesis_prime/shared/unit/player_faction
import genesis_prime/unit/life/player_life.{type Life}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import gleam/string
import qcheck
import support/character_intent_support
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/planted_table.{Integer}
import support/vendor_support
import tools/owned_test
import unit/life/player_life_support

/// The vendors of Dorian Walker with a sell multiplier of `multiplier`.
fn paying(multiplier multiplier: Float) -> vendor.Vendors {
  let assert Ok(vendors) =
    vendor.select(
      vendors: [vendor.VendorRow(74_812, 1.0, multiplier)],
      items: [vendor.ItemRow(74_812, 1, 12_078)],
      tables: character_tables.shared(),
    )
    as "Dorian Walker and Item2 12078 are rows of the client's committed tables"
  vendors
}

fn stack_body(
  location location: Int,
  bag_index bag_index: Int,
  quantity quantity: Int,
) -> BitArray {
  let assert Ok(body) =
    vendor_sale_message.encode(vendor_sale_message.VendorSale(
      place: ItemPlace(location:, bag_index:),
      quantity:,
    ))
    as "a place and a quantity of 32 bits fit the message"
  body
}

fn junk_body() -> BitArray {
  let assert Ok(body) = vendor_sell_junk.encode(vendor_sell_junk.VendorSellJunk)
    as "the message has no field to refuse"
  body
}

/// A stack of Item2 `item2_id` at a place.
fn held(
  guid guid: Int,
  item2_id item2_id: Int,
  location location: Int,
  index index: Int,
  count count: Int,
) -> HeldItem {
  HeldItem(
    item_guid: guid,
    item2_id: Item2Id(item2_id),
    location:,
    bag_index: index,
    stack_count: count,
    words: store.ItemWords(
      random_stats: 0,
      charges: 0,
      item_flags: 0,
      expires_at_unix_ms: None,
      refund: None,
    ),
  )
}

/// A stack of Item2 `item2_id` in the inventory.
fn in_bag(
  guid guid: Int,
  item2_id item2_id: Int,
  index index: Int,
  count count: Int,
) -> HeldItem {
  held(guid:, item2_id:, location: 1, index:, count:)
}

/// Everything a sale reads, at the open window, the walker in reach and the player alive;
/// each test changes what it is about.
type Scene {
  Scene(
    request: vendor_sale.Asked,
    items: List(HeldItem),
    credits: Currencies,
    opened: Option(vendor.Opened),
    life: Life,
    picture: shown.Picture,
    vendors: vendor.Vendors,
    logged: set.Set(String),
    tables: table_store.Tables,
    now_unix_ms: Int,
  )
}

/// A sale of `quantity` of the stack at a place, with nothing held.
fn selling(
  location location: Int,
  index index: Int,
  quantity quantity: Int,
) -> Scene {
  Scene(
    request: character_intent_support.stack_sale(body: stack_body(
      location:,
      bag_index: index,
      quantity:,
    )),
    items: [],
    credits: vendor_support.credits(total: 100),
    opened: vendor_support.walkers_window(),
    life: player_life_support.alive(),
    picture: vendor_support.picture_with_walker(gap: 1.0),
    vendors: vendor_support.stocking(creature_ids: [74_812]),
    logged: set.new(),
    tables: character_tables.shared(),
    now_unix_ms: 0,
  )
}

/// A sale of `quantity` of the stack at inventory slot `index`, which `items` hold.
fn sell(
  items items: List(HeldItem),
  index index: Int,
  quantity quantity: Int,
) -> Scene {
  Scene(..selling(location: 1, index:, quantity:), items:)
}

/// A sale of all junk, which `items` hold.
fn selling_junk(items items: List(HeldItem)) -> Scene {
  Scene(
    ..selling(location: 1, index: 0, quantity: 1),
    request: character_intent_support.junk_sale(body: junk_body()),
    items:,
  )
}

fn taken(scene scene: Scene) -> Result(Taken, vendor_trade.Refusal) {
  vendor_sale.take(
    asked: scene.request,
    items: scene.items,
    currencies: scene.credits,
    opened: scene.opened,
    life: player_life.own(life: scene.life),
    player: Player(
      race_id: id.RaceId(1),
      faction: player_faction.Dominion,
      place: connection_support.entry_place(),
      level: 1,
    ),
    facts: facts_support.at(picture: scene.picture, now_ms: 0),
    tables: scene.tables,
    vendors: scene.vendors,
    now_unix_ms: scene.now_unix_ms,
    logged: scene.logged,
  )
}

/// The sale a message asks the store for, which the rule must have accepted.
fn asked(scene scene: Scene) -> vendor_sale.Sale {
  let assert Ok(Asks(sale:, ..)) = taken(scene:)
    as "the sale passes every check, so the store is asked"
  sale
}

/// The effects of a sale the rule refused.
fn refused(scene scene: Scene) -> List(Effect) {
  let assert Ok(Refused(effects:, ..)) = taken(scene:)
    as "the sale breaks a check, so it is answered and nothing is asked"
  effects
}

/// The level and text of the one log line and the code of the one 0x106 among the effects
/// of a refusal that is logged.
fn logged_code(effects effects: List(Effect)) -> #(step.LogLevel, Int) {
  let #(level, code, _) = logged_text(effects:)
  #(level, code)
}

fn logged_text(effects effects: List(Effect)) -> #(step.LogLevel, Int, String) {
  let assert [Log(level:, text:), Refuse(code:)] = effects
    as "a logged refusal is a log line, then the 0x106"
  #(level, code, text)
}

/// The 0xBA entry the client reads for a sale of `quantity` of an item for `paid` credits:
/// the five multipliers are 1.0 (`opcode.0xba.random_stats`) and every other field the
/// client's code gives no use is 0.
fn entry(
  buyback_id buyback_id: Int,
  item_id item_id: Int,
  quantity quantity: Int,
  paid paid: Int,
) -> buyback_entry.BuybackEntry {
  entry_in(
    buyback_id:,
    item_id:,
    quantity:,
    paid:,
    currency_type: currency.credits_type,
  )
}

/// The 0xBA entry for a sale of `quantity` of an item for `paid` of the currency type
/// `currency_type`.
fn entry_in(
  buyback_id buyback_id: Int,
  item_id item_id: Int,
  quantity quantity: Int,
  paid paid: Int,
  currency_type currency_type: Int,
) -> buyback_entry.BuybackEntry {
  buyback_entry.BuybackEntry(
    buyback_id:,
    item_id:,
    quantity:,
    random_stats: 0,
    rune_slots: 0,
    field_6: 0,
    field_7: 0,
    budget_item_id: 0,
    multiplier_1: 0x3f800000,
    multiplier_2: 0x3f800000,
    multiplier_3: 0x3f800000,
    multiplier_4: 0x3f800000,
    multiplier_5: 0x3f800000,
    socketed_rune_item_id_1: 0,
    socketed_rune_item_id_2: 0,
    socketed_rune_item_id_3: 0,
    socketed_rune_item_id_4: 0,
    socketed_rune_item_id_5: 0,
    socketed_rune_item_id_6: 0,
    socketed_rune_item_id_7: 0,
    socketed_rune_item_id_8: 0,
    amount_1: paid,
    amount_2: 0,
    currency_type_1: currency_type,
    currency_type_2: 0,
    field_26: 0,
  )
}

/// Dorian Walker's window, open on the unit `unit_id`.
fn window_on(unit_id unit_id: Int) -> Option(vendor.Opened) {
  let assert Some(vendor.Opened(vendor: walkers, ..)) =
    vendor_support.walkers_window()
    as "the window of the test is open"
  Some(vendor.Opened(unit_id:, vendor: walkers))
}

/// The picture of `vendor_support` with the walker's life and hostility changed.
fn walker_with(
  alive alive: Bool,
  hostile_to hostile_to: Hostile,
) -> shown.Picture {
  let picture = vendor_support.picture_with_walker(gap: 1.0)
  let assert Ok(shown.ShownCreature(..) as creature) =
    dict.get(picture, vendor_support.walker_unit)
    as "the picture holds the walker"
  dict.insert(
    picture,
    vendor_support.walker_unit,
    shown.ShownCreature(..creature, alive:, hostile_to:),
  )
}

/// A 0x919, which must set credits to `total`.
fn assert_total(frame frame: Frame, total total: Int) -> Nil {
  assert_total_of(frame:, kind: 0, total:)
}

/// A 0x919 of this kind (the currency type - 1), which must set that currency to `total`.
fn assert_total_of(
  frame frame: Frame,
  kind kind: Int,
  total total: Int,
) -> Nil {
  assert frame.message_id == currency_changed.message_id
  assert currency_changed.decode(frame.body)
    == Ok(CurrencyChanged(kind:, total:, field_3: 0, field_4: 0))
    as "opcode.0x919: the kind is the currency type - 1, it sets that currency to the new total, and the two 32-bit values are 0"
}

/// A 0x148 that takes the stack away with the reason Vendor.
fn assert_removed(frame frame: Frame, guid guid: Int) -> Nil {
  assert frame.message_id == item_removed.message_id
  assert item_removed.decode(frame.body)
    == Ok(ItemRemoved(item_guid: guid, reason: 7))
    as "Item.CodeEnumItemUpdateReason: Vendor is 7, which shows 'Sold <item>'"
}

/// A 0xBA that adds the entry to the Buyback list.
fn assert_entry(
  frame frame: Frame,
  entry entry: buyback_entry.BuybackEntry,
) -> Nil {
  assert frame.message_id == buyback_added.message_id
  assert buyback_added.decode(frame.body)
    == Ok(buyback_added.BuybackAdded(entry:))
    as "opcode.0xba.price: the entry's amount is the credits paid and its currency type 1"
}

pub fn a_buyback_entry_sends_multipliers_of_one_test() -> Nil {
  use <- owned_test.run(10_000)
  let message =
    vendor_sale.buyback_entry_message(
      tables: character_tables.shared(),
      entry: BuybackEntry(
        buyback_id: 3,
        item2_id: Item2Id(14_838),
        item_guid: 11,
        quantity: 1,
        currency_type_id: currency.credits_type,
        amount: 10,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags: 0,
          expires_at_unix_ms: None,
          refund: None,
        ),
      ),
    )
  // `opcode.0xba.random_stats`: the client builds the properties with 5 multipliers read
  // as 32-bit floats, and 0x3f800000 is the float 1.0 (IEEE 754 single precision).
  assert [
      message.multiplier_1,
      message.multiplier_2,
      message.multiplier_3,
      message.multiplier_4,
      message.multiplier_5,
    ]
    == [0x3f800000, 0x3f800000, 0x3f800000, 0x3f800000, 0x3f800000]
    as "fields 9 to 13 are the five multipliers, 1.0 so a fixed stat keeps its full value"
}

pub fn selling_a_whole_stack_removes_it_pays_the_shown_price_and_adds_a_buyback_entry_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 14838 sells for 10 at the multiplier 1.0 (`item_price_test`); a vendor with the
  // sell multiplier 1.55 pays trunc(10 x 1.55) = 15 for each, so the stack of 7 pays 105.
  let items = [in_bag(guid: 11, item2_id: 14_838, index: 2, count: 7)]
  let scene =
    Scene(
      ..sell(items:, index: 2, quantity: 7),
      vendors: paying(multiplier: 1.55),
      credits: vendor_support.credits(total: 1000),
    )
  let sale = asked(scene:)
  assert sale
    == Sale(
      unit_id: vendor_support.walker_unit,
      first: SoldItem(
        item_guid: 11,
        item2_id: Item2Id(14_838),
        location: 1,
        held_count: 7,
        sold_count: 7,
        paid: 105,
      ),
      rest: [],
      currency_type_id: 1,
      held: 1000,
      after: 1105,
    )
    as "opcode.0x166: the whole stack for the 15 the vendor pays for each, against the 1000 held"
  let #(left, held_credits, buyback, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 3, entries: []),
      answer: store.Sold(amount: 1105, words: [
        store.SoldWord(
          item_guid: 11,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
      ]),
    )
  assert left == [] as "the stack is gone"
  assert currency.credits(currencies: held_credits) == 1105
  assert buyback
    == Buyback(next_id: 4, entries: [
      buyback.BuybackEntry(
        buyback_id: 3,
        item2_id: Item2Id(14_838),
        item_guid: 11,
        quantity: 7,
        currency_type_id: 1,
        amount: 105,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags: 0,
          expires_at_unix_ms: None,
          refund: None,
        ),
      ),
    ])
    as "the sale is the buyback list's entry 3, the next id 4"
  let assert [total, gain, removed, added] = vendor_support.frames(effects:)
    as "a 0x919, a 0xDD, then a 0x148 and a 0xBA for the stack"
  assert_total(frame: total, total: 1105)
  // opcode.0xdd: the 1105 less the 1000 held
  assert_gain(frame: gain, currency_type_id: 1, amount: 105)
  assert_removed(frame: removed, guid: 11)
  assert_entry(
    frame: added,
    entry: entry(buyback_id: 3, item_id: 14_838, quantity: 7, paid: 105),
  )
}

pub fn selling_part_of_a_stack_lowers_its_count_and_pays_for_the_part_sold_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 20791 sells for 1 (`item_price_test`): 2 of the 5 held pay 2.
  let items = [in_bag(guid: 12, item2_id: 20_791, index: 0, count: 5)]
  let scene = sell(items:, index: 0, quantity: 2)
  let sale = asked(scene:)
  assert sale
    == Sale(
      unit_id: vendor_support.walker_unit,
      first: SoldItem(
        item_guid: 12,
        item2_id: Item2Id(20_791),
        location: 1,
        held_count: 5,
        sold_count: 2,
        paid: 2,
      ),
      rest: [],
      currency_type_id: 1,
      held: 100,
      after: 102,
    )
    as "opcode.0x166: a quantity below the stack's count is allowed and pays for the part"
  let #(left, held_credits, buyback, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 1, entries: []),
      answer: store.Sold(amount: 102, words: [
        store.SoldWord(
          item_guid: 12,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
      ]),
    )
  assert left == [in_bag(guid: 12, item2_id: 20_791, index: 0, count: 3)]
    as "the stack keeps the 3 not sold"
  assert currency.credits(currencies: held_credits) == 102
  assert buyback.entries
    == [
      buyback.BuybackEntry(
        buyback_id: 1,
        item2_id: Item2Id(20_791),
        item_guid: 12,
        quantity: 2,
        currency_type_id: 1,
        amount: 2,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags: 0,
          expires_at_unix_ms: None,
          refund: None,
        ),
      ),
    ]
    as "lua.Vendor.buyback_price: the entry holds the 2 items sold and the 2 credits"
  let assert [total, gain, lowered, added] = vendor_support.frames(effects:)
    as "a 0x919, a 0xDD, then a 0x17F and a 0xBA"
  assert_total(frame: total, total: 102)
  // opcode.0xdd: the 102 less the 100 held
  assert_gain(frame: gain, currency_type_id: 1, amount: 2)
  assert lowered.message_id == item_count_changed.message_id
  assert item_count_changed.decode(lowered.body)
    == Ok(ItemCountChanged(item_guid: 12, count: 3, reason: 7))
    as "Item.CodeEnumItemUpdateReason: Vendor is 7; the count is the 3 left"
  assert_entry(
    frame: added,
    entry: entry(buyback_id: 1, item_id: 20_791, quantity: 2, paid: 2),
  )
}

pub fn a_sell_quantity_of_0_is_refused_with_no_quantity_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [in_bag(guid: 12, item2_id: 20_791, index: 0, count: 5)]
  assert vendor_support.codes(
      effects: refused(scene: sell(items:, index: 0, quantity: 0)),
    )
    == [24]
    as "enum 24, Vendor_NoQuantity"
}

pub fn a_sell_quantity_over_the_stack_count_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [in_bag(guid: 12, item2_id: 20_791, index: 0, count: 5)]
  assert asked(scene: sell(items:, index: 0, quantity: 5)).first.sold_count == 5
    as "the whole count may be sold"
  assert vendor_support.codes(
      effects: refused(scene: sell(items:, index: 0, quantity: 6)),
    )
    == [19]
    as "0x1403d6a10: a quantity over the stack's count is enum 19"
  // A held count of 0 reads as 1 (0x1403d6a10).
  let uncounted = [in_bag(guid: 12, item2_id: 20_791, index: 0, count: 0)]
  assert asked(scene: sell(items: uncounted, index: 0, quantity: 1)).first.sold_count
    == 1
    as "a count of 0 reads as 1, so one may be sold"
  assert vendor_support.codes(
      effects: refused(scene: sell(items: uncounted, index: 0, quantity: 2)),
    )
    == [19]
    as "and two may not"
}

pub fn a_sell_of_more_than_one_of_an_item_that_does_not_stack_is_refused_with_stack_size_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 13176's joined flags lack 4 (it does not stack: maxStackCount 1); a held count
  // of 3 stands for a row the client would hold only by a changed count.
  let items = [in_bag(guid: 13, item2_id: 13_176, index: 0, count: 3)]
  assert vendor_support.codes(
      effects: refused(scene: sell(items:, index: 0, quantity: 2)),
    )
    == [11]
    as "0x1403d6a10: more than one of an item that does not stack is enum 11, Vendor_StackSize"
  assert asked(scene: sell(items:, index: 0, quantity: 1)).first.paid == 78
    as "one is sold for the 78 of `item_price_test`"
}

pub fn an_item_with_no_sell_price_is_refused_with_i_wont_buy_that_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 9939's joined flags lack 0x20 (`item_property_test`) and 1154's SellToVendor
  // credit amount is 0 (`item_price_test`).
  list.each([9939, 1154], fn(item2_id) {
    let items = [in_bag(guid: 14, item2_id:, index: 0, count: 1)]
    assert vendor_support.codes(
        effects: refused(scene: sell(items:, index: 0, quantity: 1)),
      )
      == [23]
      as "0x14040d160.sell_cleared and 0x1403d6a10: an item with no sell price is enum 23"
  })
}

pub fn a_stack_in_the_realm_bank_is_not_bought_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [held(guid: 16, item2_id: 175, location: 10, index: 0, count: 1)]
  let scene = Scene(..selling(location: 10, index: 0, quantity: 1), items:)
  assert vendor_support.codes(effects: refused(scene:)) == [23]
    as "a stack in a bank is not for sale: the client refuses the bank's with 23 (0x1403d6a10)"
}

pub fn a_worn_bag_is_refused_with_bag_is_not_empty_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 4753 is a bag of 4 (`item_property_test`): at location 0 it is worn.
  let worn = [held(guid: 15, item2_id: 4753, location: 0, index: 17, count: 1)]
  let scene = Scene(..selling(location: 0, index: 17, quantity: 1), items: worn)
  assert logged_code(effects: refused(scene:)) == #(LogWarning, 25)
    as "0x1403d6a10: a bag whose location word is 0 is enum 25, Vendor_BagIsNotEmpty, whatever it holds"
  // The same bag in the bags passes to the price: its row sells for 42.
  let carried = [in_bag(guid: 15, item2_id: 4753, index: 3, count: 1)]
  assert asked(scene: sell(items: carried, index: 3, quantity: 1)).first.paid
    == 42
    as "item.bags_sellable: a bag in the bags sells; its sell price is 42"
}

pub fn an_item_in_the_bank_is_refused_and_an_empty_place_is_refused_with_bad_item_rec_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x1403d6a10: the bank's locations 2 and 3 are enum 23.
  list.each([2, 3], fn(location) {
    let banked = [
      held(guid: 18, item2_id: 14_838, location:, index: 0, count: 4),
    ]
    let scene =
      Scene(..selling(location:, index: 0, quantity: 1), items: banked)
    assert vendor_support.codes(effects: refused(scene:)) == [23]
      as "0x1403d6a10: a bank location is enum 23"
  })
  // The client sends nothing for a place that holds no item, so 18 is the server's choice.
  let items = [in_bag(guid: 19, item2_id: 14_838, index: 0, count: 4)]
  assert logged_code(
      effects: refused(scene: sell(items:, index: 4, quantity: 1)),
    )
    == #(LogWarning, 18)
    as "enum 18, Vendor_BadItemRec: no stack is held at the place"
}

pub fn an_item_failing_two_checks_gets_the_code_of_the_check_the_client_runs_first_test() -> Nil {
  use <- owned_test.run(10_000)
  let far = vendor_support.picture_with_walker(gap: 9.5)
  // 0x1403d3a60 checks the quantity (24) before 0x1403d6a10, whose checks run in the order
  // count 19, stack size 11, bank 23, bag 25, price 23, and the range (17) last.
  let worn_bag = [
    held(guid: 15, item2_id: 4753, location: 0, index: 17, count: 1),
  ]
  let bag_scene = fn(quantity) {
    Scene(
      ..selling(location: 0, index: 17, quantity:),
      items: worn_bag,
      picture: far,
    )
  }
  assert vendor_support.codes(effects: refused(scene: bag_scene(0))) == [24]
    as "a worn bag sold in a quantity of 0 is refused with 24, the quantity check, not 25"
  assert logged_code(effects: refused(scene: bag_scene(1))) == #(LogWarning, 25)
    as "a worn bag with a vendor beyond the window's 9.0 is refused with 25 first: the range comes last"
  assert vendor_support.codes(effects: refused(scene: bag_scene(2))) == [19]
    as "and a quantity over its count of 1 is refused with 19, before the bag check"
  // 13176 does not stack: two of three is 11, and 6 of 3 is 19 first.
  let unstacking = [in_bag(guid: 13, item2_id: 13_176, index: 0, count: 3)]
  let far_sale = fn(items, quantity) {
    Scene(..sell(items:, index: 0, quantity:), picture: far)
  }
  assert vendor_support.codes(effects: refused(scene: far_sale(unstacking, 6)))
    == [19]
    as "0x1403d6a10: the count check is before the stack-size check"
  assert vendor_support.codes(effects: refused(scene: far_sale(unstacking, 2)))
    == [11]
    as "and the stack-size check is before the range"
  // An item with no price is 23 from the client's price check, before the range's 17.
  let unpriced = [in_bag(guid: 14, item2_id: 9939, index: 0, count: 1)]
  assert vendor_support.codes(effects: refused(scene: far_sale(unpriced, 1)))
    == [23]
    as "0x1403d6a10 ends with the price check, which is before the range"
  // The server's own refusals come after all of the client's checks, the range included.
  let worn_item = [
    held(guid: 16, item2_id: 13_176, location: 0, index: 5, count: 1),
  ]
  let worn_scene =
    Scene(
      ..selling(location: 0, index: 5, quantity: 1),
      items: worn_item,
      picture: far,
    )
  assert logged_code(effects: refused(scene: worn_scene)) == #(LogWarning, 17)
    as "a worn item too far from the vendor is refused with the client's 17, not the server's 23"
  let other_currency = [in_bag(guid: 17, item2_id: 16_053, index: 0, count: 1)]
  assert logged_code(effects: refused(scene: far_sale(other_currency, 1)))
    == #(LogWarning, 17)
    as "an item priced in another currency too far from the vendor is refused with 17, not 23"
}

pub fn a_place_at_a_location_the_client_has_no_check_for_is_refused_and_logged_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x1403d6a10 knows the locations 0 to 3; the server holds items at 0 to 2 only.
  let held_at_5 = [
    held(guid: 20, item2_id: 14_838, location: 5, index: 0, count: 1),
  ]
  let scene =
    Scene(..selling(location: 5, index: 0, quantity: 1), items: held_at_5)
  let assert Ok(Refused(effects:, logged:)) = taken(scene:)
    as "the sale breaks a check"
  let #(level, code, _) = logged_text(effects:)
  assert #(level, code) == #(LogWarning, 23)
    as "a location other than 0 to 3 is enum 23, logged as a gap the first time"
  assert logged_code(effects: refused(scene: Scene(..scene, logged:)))
    == #(LogDebug, 23)
    as "and as a debug line after"
}

pub fn a_sell_with_no_vendor_open_is_refused_with_not_a_vendor_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [in_bag(guid: 12, item2_id: 20_791, index: 0, count: 5)]
  let none = Scene(..sell(items:, index: 0, quantity: 1), opened: None)
  let assert Ok(Refused(effects:, logged:)) = taken(scene: none)
    as "no window is open"
  assert logged_code(effects:) == #(LogWarning, 16)
    as "opcode.0x166: the sender needs a vendor interaction, so this is enum 16, with a warning the first time"
  assert logged_code(effects: refused(scene: Scene(..none, logged:)))
    == #(LogDebug, 16)
    as "a debug line the second time"
}

pub fn a_sell_by_a_dead_player_is_refused_with_player_busy_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [in_bag(guid: 12, item2_id: 20_791, index: 0, count: 5)]
  let dead =
    Scene(
      ..sell(items:, index: 0, quantity: 1),
      life: player_life_support.dead(),
    )
  assert logged_code(effects: refused(scene: dead)) == #(LogWarning, 2)
    as "opcode.0x166: the sender refuses a dead player with enum 2, PlayerBusy"
}

pub fn a_sell_to_a_vendor_gone_dead_far_or_hostile_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [in_bag(guid: 12, item2_id: 20_791, index: 0, count: 5)]
  let base = sell(items:, index: 0, quantity: 1)
  let level_and_code = fn(scene) { logged_code(effects: refused(scene:)) }
  assert level_and_code(Scene(..base, opened: window_on(unit_id: 41)))
    == #(LogWarning, 59)
    as "opcode.0x7ea: a unit not in the picture is enum 59, Vendor_NoVendor"
  assert level_and_code(
      Scene(..base, vendors: vendor_support.stocking(creature_ids: [])),
    )
    == #(LogWarning, 16)
    as "a creature with no stock is enum 16, Vendor_NotAVendor"
  assert level_and_code(
      Scene(
        ..base,
        picture: walker_with(
          alive: False,
          hostile_to: Hostile(exile: False, dominion: False),
        ),
      ),
    )
    == #(LogWarning, 23)
    as "opcode.0x166: a dead vendor is enum 23 for a sale"
  assert level_and_code(
      Scene(
        ..base,
        picture: walker_with(
          alive: True,
          hostile_to: Hostile(exile: True, dominion: True),
        ),
      ),
    )
    == #(LogWarning, 62)
    as "opcode.0x7ea: a vendor Hostile to the player is enum 62"
  // The sale's range is 6.0 between the two edges (opcode.0x166), though the window opens at
  // 9.0.
  let at = fn(gap) {
    Scene(..base, picture: vendor_support.picture_with_walker(gap:))
  }
  assert asked(scene: at(5.5)).unit_id == vendor_support.walker_unit
    as "a vendor 5.5 away is sold to"
  assert level_and_code(at(6.5)) == #(LogWarning, 17)
    as "opcode.0x166: 6.5 is beyond the sale's 6.0, enum 17, Vendor_TooFar"
  assert level_and_code(at(9.5)) == #(LogWarning, 17)
    as "opcode.0x7ea: 9.5 is beyond the window's reach too"
  let assert Ok(Refused(logged:, ..)) = taken(scene: at(6.5))
  assert logged_code(effects: refused(scene: Scene(..at(6.5), logged:)))
    == #(LogDebug, 17)
    as "each reason is logged once as a warning, then as a debug line"
}

pub fn a_sale_past_the_credit_cap_stops_credits_at_the_cap_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(cap_row) =
    game_formula.get(
      tables: character_tables.shared(),
      id: id.GameFormulaId(1115),
    )
    as "the client's table holds GameFormula 1115"
  assert cap_row.dataint0 == 500_000
    as "GetCurrencyCap.entitlement_14: the credits cap is GameFormula 1115's dataint0"
  // 3 of 14838 pay 3 x 10 = 30 on 499,990: 10 over the cap.
  let items = [in_bag(guid: 11, item2_id: 14_838, index: 0, count: 3)]
  let scene =
    Scene(
      ..sell(items:, index: 0, quantity: 3),
      credits: vendor_support.credits(total: 499_990),
    )
  let sale = asked(scene:)
  assert sale.first.paid == 30 as "the sale pays 30"
  assert sale.held == 499_990
  assert sale.after == 500_000 as "the total stops at the cap"
}

pub fn a_sale_at_the_credit_cap_still_sells_and_its_entry_keeps_the_full_price_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [in_bag(guid: 11, item2_id: 14_838, index: 0, count: 3)]
  let scene =
    Scene(
      ..sell(items:, index: 0, quantity: 3),
      credits: vendor_support.credits(total: 500_000),
    )
  let sale = asked(scene:)
  assert sale.after == 500_000 as "the credits stay at the cap"
  let #(left, held_credits, buyback, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 1, entries: []),
      answer: store.Sold(amount: 500_000, words: [
        store.SoldWord(
          item_guid: 11,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
      ]),
    )
  assert left == [] as "the item still leaves"
  assert currency.credits(currencies: held_credits) == 500_000
  let assert [total, removed, added] = vendor_support.frames(effects:)
  assert_total(frame: total, total: 500_000)
  assert_removed(frame: removed, guid: 11)
  assert_entry(
    frame: added,
    entry: entry(buyback_id: 1, item_id: 14_838, quantity: 3, paid: 30),
  )
  assert buyback.entries
    == [
      buyback.BuybackEntry(
        buyback_id: 1,
        item2_id: Item2Id(14_838),
        item_guid: 11,
        quantity: 3,
        currency_type_id: 1,
        amount: 30,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags: 0,
          expires_at_unix_ms: None,
          refund: None,
        ),
      ),
    ]
    as "lua.Vendor.buyback_price: the entry holds the price the sale paid for the stack, before the cap"
}

/// The bags of the junk tests: the junk that sells is 175 at index 0, 176 at 3 and 177 at 5;
/// 14838 is no junk, 6141 is a junk proxy item that does not sell (`item_property_test`)
/// and 74201 is junk with a sell price of 0; a junk stack in the bank stays.
fn junk_bags() -> List(HeldItem) {
  [
    in_bag(guid: 7, item2_id: 177, index: 5, count: 1),
    in_bag(guid: 1, item2_id: 175, index: 0, count: 1),
    in_bag(guid: 2, item2_id: 6141, index: 2, count: 5),
    in_bag(guid: 3, item2_id: 14_838, index: 1, count: 4),
    in_bag(guid: 4, item2_id: 74_201, index: 4, count: 1),
    in_bag(guid: 5, item2_id: 176, index: 3, count: 1),
    held(guid: 6, item2_id: 175, location: 3, index: 0, count: 1),
  ]
}

pub fn sell_junk_sells_every_sellable_category_94_stack_in_the_bags_test() -> Nil {
  use <- owned_test.run(10_000)
  // 175, 176 and 177 sell for 1 each (`item_price_test`); a vendor with the sell multiplier
  // 2.5 pays trunc(1 x 2.5) = 2 for each.
  let items = junk_bags()
  let scene = Scene(..selling_junk(items:), vendors: paying(multiplier: 2.5))
  let sale = asked(scene:)
  let junk = fn(guid, item2_id) {
    SoldItem(
      item_guid: guid,
      item2_id: Item2Id(item2_id),
      location: 1,
      held_count: 1,
      sold_count: 1,
      paid: 2,
    )
  }
  assert sale
    == Sale(
      unit_id: vendor_support.walker_unit,
      first: junk(1, 175),
      rest: [junk(5, 176), junk(7, 177)],
      currency_type_id: 1,
      held: 100,
      after: 106,
    )
    as "lua.Item.CodeEnumItem2Category.Junk: the three junk stacks that sell, whole, in bag-index order; the proxy, the item of no price, the bank's stack and 14838 stay"
  let #(left, held_credits, buyback, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 1, entries: []),
      answer: store.Sold(amount: 106, words: [
        store.SoldWord(
          item_guid: 1,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
        store.SoldWord(
          item_guid: 5,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
        store.SoldWord(
          item_guid: 7,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
      ]),
    )
  assert list.map(left, fn(item) { item.item_guid }) == [2, 3, 4, 6]
    as "the stacks not sold stay held"
  assert currency.credits(currencies: held_credits) == 106
  assert list.map(buyback.entries, fn(entry) { entry.buyback_id }) == [1, 2, 3]
    as "each stack is an entry, from the next id"
  assert buyback.next_id == 4
  let assert [total, gain, r1, b1, r2, b2, r3, b3] =
    vendor_support.frames(effects:)
    as "one 0x919 and one 0xDD, then a 0x148 and a 0xBA for each stack"
  assert_total(frame: total, total: 106)
  // opcode.0xdd: one line for the whole sale, the 106 less the 100 held
  assert_gain(frame: gain, currency_type_id: 1, amount: 6)
  assert_removed(frame: r1, guid: 1)
  assert_entry(
    frame: b1,
    entry: entry(buyback_id: 1, item_id: 175, quantity: 1, paid: 2),
  )
  assert_removed(frame: r2, guid: 5)
  assert_entry(
    frame: b2,
    entry: entry(buyback_id: 2, item_id: 176, quantity: 1, paid: 2),
  )
  assert_removed(frame: r3, guid: 7)
  assert_entry(
    frame: b3,
    entry: entry(buyback_id: 3, item_id: 177, quantity: 1, paid: 2),
  )
}

pub fn sell_junk_leaves_a_stack_whose_price_is_in_another_currency_test() -> Nil {
  use <- owned_test.run(10_000)
  // Synthetic: no junk row of the client sells for another currency
  // (`item_price_test.every_junk_item2_row_sells_for_credits_test`), so Item2 176, junk
  // that sells for 1 credit, is edited to sell for 7 of currency 2 or 4, then 0 of credits.
  let sold_guids = fn(currency_type_id, amount) {
    use tables <- fixture_tables.changed(table: "Item2", id: 176, with: [
      #("currencyTypeId0SellToVendor", Integer(currency_type_id)),
      #("currencyAmount0SellToVendor", Integer(amount)),
    ])
    let sale = asked(scene: Scene(..selling_junk(items: junk_bags()), tables:))
    [sale.first, ..sale.rest] |> list.map(fn(sold) { sold.item_guid })
  }
  assert sold_guids(1, 1) == [1, 5, 7]
    as "0x1403d6a10: a junk stack that sells for credits is sold, the three of `junk_bags`"
  assert sold_guids(2, 7) == [1, 7]
    as "lua.Item.CodeEnumItem2Category.Junk, Vendor.lua l.520 to 537: sell junk is paid in credits, so a stack priced in currency 2 stays"
  assert sold_guids(4, 7) == [1, 7] as "the same for currency 4"
  assert sold_guids(1, 0) == [1, 7]
    as "0x1403d6a10: a sell price of 0 gives code 23, so a stack of 0 credits stays"
}

pub fn sell_junk_with_nothing_to_sell_sends_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // Vendor.lua l.168 sends 0x167 on every vendor open with auto-sell on: nothing to sell is
  // no sale and no answer.
  let items = [
    in_bag(guid: 3, item2_id: 14_838, index: 1, count: 4),
    in_bag(guid: 2, item2_id: 6141, index: 2, count: 5),
  ]
  assert refused(scene: selling_junk(items:)) == []
    as "no junk stack sells: nothing is sent, logged or asked"
}

pub fn sell_junk_with_no_vendor_open_is_refused_with_not_a_vendor_test() -> Nil {
  use <- owned_test.run(10_000)
  let none = Scene(..selling_junk(items: junk_bags()), opened: None)
  assert logged_code(effects: refused(scene: none)) == #(LogWarning, 16)
    as "opcode.0x167: the sender needs a vendor interaction, so this is enum 16, logged"
}

pub fn a_sale_the_store_did_not_save_answers_db_failure_and_keeps_items_and_credits_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [in_bag(guid: 12, item2_id: 20_791, index: 0, count: 5)]
  let scene = sell(items:, index: 0, quantity: 2)
  let sale = asked(scene:)
  let before = Buyback(next_id: 3, entries: [])
  let answers = [
    #(store.ItemsNotSaved, LogWarning, "20791"),
    #(
      store.SaveRefused(constraint: "currency_amount_check"),
      LogError,
      "currency_amount_check",
    ),
  ]
  list.each(answers, fn(case_) {
    let #(answer, level, mentions) = case_
    let #(left, held_credits, buyback, effects) =
      vendor_sale.answered(
        tables: character_tables.shared(),
        sale:,
        items:,
        currencies: scene.credits,
        buyback: before,
        answer:,
      )
    assert left == items
      as "the store changed nothing, so the connection's items are as they were"
    assert currency.credits(currencies: held_credits) == 100
      as "the credits are as they were"
    assert buyback == before as "no buyback entry was made"
    let assert [Log(level: logged, text:), Refuse(code: 5)] = effects
      as "opcode.0x106: DbFailure 5, after a log line, and no 0x919, 0x148 or 0xBA"
    assert logged == level
    assert string.contains(text, mentions)
      as "the line names the item the sale sold, or the constraint the store refused"
  })
}

pub fn a_table_set_without_the_credit_cap_or_the_sell_fraction_row_fails_the_load_test() -> Nil {
  use <- owned_test.run(60_000)
  assert list.append(vendor_sale.requirements(), currency.requirements())
    |> list.flat_map(fn(requirement) {
      requirement.missing(fixture_tables.shared())
    })
    == []
    as "the client's GameFormula holds rows 1115, 1116 and 1026"
  list.each(
    [
      #(1115, "the server's credit cap"),
      #(1116, "the server's Renown cap"),
      #(1026, "the server's sell price fraction"),
    ],
    fn(row_and_name) {
      let #(row, from_table) = row_and_name
      let assert Ok(rows) =
        fixture_tables.remove(
          rows: fixture_tables.rows(),
          table: "GameFormula",
          id: row,
        )
        as "the client's table holds the row"
      assert fixture_tables.edited(
          rows:,
          entries: [game_formula.entry()],
          requirements: list.append(
            vendor_sale.requirements(),
            currency.requirements(),
          ),
          derivations: [],
        )
        == Error(table_store.RowMissing(
          from_table:,
          column: "GameFormula id",
          to_table: "GameFormula",
          id: row,
        ))
        as "GetCurrencyCap.entitlement_14 and 0x14040bfb0: the cap and the sell fraction are read from GameFormula rows 1115, 1116 and 1026, so a load without one fails"
    },
  )
}

pub fn selling_a_worn_item_removes_it_with_0x148_reason_vendor_and_adds_a_buyback_entry_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 13176 sells for 78 (`item_price_test`); it is worn at location 0, slot 5, beside a
  // stack in the bags. `0x1403d6a10` refuses only a worn bag at location 0, so this sells.
  let worn = held(guid: 16, item2_id: 13_176, location: 0, index: 5, count: 1)
  let bagged = in_bag(guid: 12, item2_id: 20_791, index: 0, count: 5)
  let items = [worn, bagged]
  let scene = sell_at(items:, location: 0, index: 5, quantity: 1)
  let sale = asked(scene:)
  assert sale
    == Sale(
      unit_id: vendor_support.walker_unit,
      first: SoldItem(
        item_guid: 16,
        item2_id: Item2Id(13_176),
        location: 0,
        held_count: 1,
        sold_count: 1,
        paid: 78,
      ),
      rest: [],
      currency_type_id: 1,
      held: 100,
      after: 178,
    )
    as "0x1403d6a10: the worn item is let through, and the store is asked to delete the stack at location 0"
  let #(left, held_credits, buyback, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 1, entries: []),
      answer: store.Sold(amount: 178, words: [
        store.SoldWord(
          item_guid: 16,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
      ]),
    )
  assert left == [bagged]
    as "the worn item leaves the held items; the stack in the bags stays"
  assert currency.credits(currencies: held_credits) == 178
  let assert [total, gain, removed, added] = vendor_support.frames(effects:)
    as "a 0x919, a 0xDD, then a 0x148 and a 0xBA, as for a stack in the bags"
  assert_total(frame: total, total: 178)
  // opcode.0xdd: the 178 less the 100 held
  assert_gain(frame: gain, currency_type_id: 1, amount: 78)
  assert_removed(frame: removed, guid: 16)
  assert_entry(
    frame: added,
    entry: buyback_entry.BuybackEntry(
      ..entry(buyback_id: 1, item_id: 13_176, quantity: 1, paid: 78),
      // 0x14040bd50: a weapon is sent as version 1 with no choice; 13176's quality has no
      // default rune slot, so its rune word stays 0.
      random_stats: 0x0100000000000000,
    ),
  )
  assert buyback.entries
    == [
      buyback.BuybackEntry(
        buyback_id: 1,
        item2_id: Item2Id(13_176),
        item_guid: 16,
        quantity: 1,
        currency_type_id: 1,
        amount: 78,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags: 0,
          expires_at_unix_ms: None,
          refund: None,
        ),
      ),
    ]
    as "opcode.0xba.price: the sale is the buyback list's entry 1"
}

/// A sale of `quantity` of the stack at a place `location`, `index`, which `items` hold.
fn sell_at(
  items items: List(HeldItem),
  location location: Int,
  index index: Int,
  quantity quantity: Int,
) -> Scene {
  Scene(..selling(location:, index:, quantity:), items:)
}

pub fn selling_an_item_priced_in_glory_pays_its_row_amount_in_glory_and_its_entry_names_glory_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 16053 sells for 60 Glory, CurrencyType 7 (`item_price_test`); the player holds 100
  // credits and no Glory, so the one of 16053 asks for a held of 0 and an after of 60.
  let items = [in_bag(guid: 21, item2_id: 16_053, index: 0, count: 1)]
  let scene =
    Scene(
      ..sell(items:, index: 0, quantity: 1),
      vendors: paying(multiplier: 1.55),
    )
  let sale = asked(scene:)
  assert sale
    == Sale(
      unit_id: vendor_support.walker_unit,
      first: SoldItem(
        item_guid: 21,
        item2_id: Item2Id(16_053),
        location: 1,
        held_count: 1,
        sold_count: 1,
        paid: 60,
      ),
      rest: [],
      currency_type_id: 7,
      held: 0,
      after: 60,
    )
    as "0x14041bcc0.formula: a price in Glory is the row's 60 whatever the vendor's sell multiplier 1.55 says, against the 0 Glory held"
  let #(left, held_currencies, buyback, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 1, entries: []),
      answer: store.Sold(amount: 60, words: [
        store.SoldWord(
          item_guid: 21,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
      ]),
    )
  assert left == [] as "the item leaves"
  assert currency.held(currencies: held_currencies, currency_type_id: 7) == 60
    as "the Glory held is the total the store left"
  assert currency.credits(currencies: held_currencies) == 100
    as "the credits are as they were"
  let assert [total, gain, removed, added] = vendor_support.frames(effects:)
    as "a 0x919, a 0xDD, then a 0x148 and a 0xBA"
  assert_total_of(frame: total, kind: 6, total: 60)
  // opcode.0xdd: the 4-bit field is the currency type 7, Glory, and the amount the 60 less the 0 held
  assert_gain(frame: gain, currency_type_id: 7, amount: 60)
  assert_removed(frame: removed, guid: 21)
  assert_entry(
    frame: added,
    entry: entry_in(
      buyback_id: 1,
      item_id: 16_053,
      quantity: 1,
      paid: 60,
      currency_type: 7,
    ),
  )
  assert buyback.entries
    == [
      buyback.BuybackEntry(
        buyback_id: 1,
        item2_id: Item2Id(16_053),
        item_guid: 21,
        quantity: 1,
        currency_type_id: 7,
        amount: 60,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags: 0,
          expires_at_unix_ms: None,
          refund: None,
        ),
      ),
    ]
    as "opcode.0xba.price: the entry names Glory (type 7) and the 60 paid"
}

pub fn a_sale_past_a_currency_cap_stops_that_currency_at_its_cap_and_its_entry_keeps_the_full_price_test() -> Nil {
  use <- owned_test.run(10_000)
  // The fixture holds no Item2 row priced in Renown (CurrencyType 2, capped by GameFormula
  // 1116 at 5,000), so Item2 16053 is edited to the 2,500 Renown that Item2 16069 sells for
  // in the client's own table.
  use tables <- fixture_tables.changed(table: "Item2", id: 16_053, with: [
    #("currencyTypeId0SellToVendor", Integer(2)),
    #("currencyAmount0SellToVendor", Integer(2500)),
  ])
  let items = [in_bag(guid: 21, item2_id: 16_053, index: 0, count: 1)]
  let renown =
    currency.with_amount(
      currencies: vendor_support.credits(total: 100),
      currency_type_id: 2,
      total: 4000,
    )
  let scene =
    Scene(..sell(items:, index: 0, quantity: 1), credits: renown, tables:)
  let sale = asked(scene:)
  assert sale.currency_type_id == 2 as "the item sells for Renown"
  assert sale.first.paid == 2500
  assert sale.held == 4000
  assert sale.after == 5000
    as "GetCurrencyCap.entitlement_14: Renown stops at GameFormula 1116's 5,000, not 6,500"
  let #(_, held_currencies, buyback, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 1, entries: []),
      answer: store.Sold(amount: 5000, words: [
        store.SoldWord(
          item_guid: 21,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
      ]),
    )
  assert currency.held(currencies: held_currencies, currency_type_id: 2) == 5000
  assert currency.credits(currencies: held_currencies) == 100
  let assert [total, gain, _, added] = vendor_support.frames(effects:)
  assert_total_of(frame: total, kind: 1, total: 5000)
  // opcode.0xdd: what Renown gained after the cap, the 5,000 less the 4,000 held, not the 2,500 the item pays
  assert_gain(frame: gain, currency_type_id: 2, amount: 1000)
  assert_entry(
    frame: added,
    entry: entry_in(
      buyback_id: 1,
      item_id: 16_053,
      quantity: 1,
      paid: 2500,
      currency_type: 2,
    ),
  )
  assert list.map(buyback.entries, fn(entry) { entry.amount }) == [2500]
    as "lua.Vendor.buyback_price: the entry keeps the 2,500 the sale paid, before the cap"
}

/// A sold item's random-stat word goes to the buyback entry, which the client is sent in the
/// 0xBA's `random_stats` (`opcode.0xba.random_stats`) and a buy back returns the item with.
/// The word is the store's (the stack's saved word), not the rule's: the rule holds the
/// stack's guid and the store answers each sold guid with its word.
pub fn a_buyback_entry_carries_the_sold_items_word_test() -> Nil {
  use <- owned_test.run(10_000)
  let word = 0x0100000000030201
  let items = [
    HeldItem(
      item_guid: 11,
      item2_id: Item2Id(fixture_tables.root("Item2", 48_169)),
      location: 1,
      bag_index: 2,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: word,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    ),
  ]
  let scene = sell(items:, index: 2, quantity: 1)
  let sale = asked(scene:)
  let #(_, _, buyback, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 3, entries: []),
      answer: store.Sold(amount: 100 + sale.first.paid, words: [
        store.SoldWord(
          item_guid: 11,
          words: store.ItemWords(
            random_stats: word,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
      ]),
    )
  let assert [entry] = buyback.entries as "the sale is one entry"
  assert entry.words.random_stats == word
    as "the entry holds the word the store saved with the stack"
  let assert [_, _, _, added] = vendor_support.frames(effects:)
    as "a 0x919, a 0xDD, a 0x148 and a 0xBA for the stack"
  let assert Ok(buyback_added.BuybackAdded(entry: sent)) =
    buyback_added.decode(added.body)
    as "0xBA decodes"
  assert sent.random_stats == word
    as "opcode.0xba.random_stats: the entry is sent with the word the item held"
}

/// A 0xDD, which must show a gain of `amount` of a currency type.
fn assert_gain(
  frame frame: Frame,
  currency_type_id currency_type_id: Int,
  amount amount: Int,
) -> Nil {
  assert frame.message_id == currency_gained.message_id
  assert currency_gained.decode(frame.body)
    == Ok(CurrencyGained(currency_type_id:, amount:, signature_amount: 0))
    as "opcode.0xdd: the currency type, the amount gained and a Signature part of 0"
}

/// Item2 14838 sells for 10 at the multiplier 1.0 (`item_price_test`), so a vendor with the
/// sell multiplier 3.0 pays trunc(10 x 3.0) = 30 for the one item (`0x14041bcc0.formula`).
/// The player held 100, so the sale leaves 130; the 0x919 sets that total and the 0xDD shows
/// the 30 gained (`opcode.0xdd.with_0x919`: the client prints a sale's credits only for it).
pub fn a_sale_sends_the_gain_after_the_total_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [in_bag(guid: 11, item2_id: 14_838, index: 2, count: 1)]
  let scene =
    Scene(
      ..sell(items:, index: 2, quantity: 1),
      vendors: paying(multiplier: 3.0),
    )
  let sale = asked(scene:)
  let #(_, _, _, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 3, entries: []),
      answer: store.Sold(amount: 130, words: [
        store.SoldWord(
          item_guid: 11,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
      ]),
    )
  let assert [total, gain, removed, added] = vendor_support.frames(effects:)
    as "a 0x919, a 0xDD, then the stack's 0x148 and 0xBA"
  assert_total(frame: total, total: 130)
  assert_gain(frame: gain, currency_type_id: 1, amount: 30)
  assert_removed(frame: removed, guid: 11)
  assert_entry(
    frame: added,
    entry: entry(buyback_id: 3, item_id: 14_838, quantity: 1, paid: 30),
  )
}

/// A sold stack's buyback entry keeps the charges the stack held, which the store answers
/// with the stack (`store.SoldWord`), so a buy back can return them: a whole sale of a single
/// item (Item2 48169) holding 40 charges, and a part sale (2 of 5) of a stackable stack
/// (Item2 20791, maxCharges 1) holding 1.
pub fn a_sold_stack_keeps_its_charges_on_the_buyback_entry_test() -> Nil {
  use <- owned_test.run(10_000)
  let cases = [
    #("a whole sale of a single item holding 40", 48_169, 1, 1, 40),
    #("a part sale of a stackable stack holding 1", 20_791, 5, 2, 1),
  ]
  list.each(cases, fn(row) {
    let #(why, item2, held_count, quantity, charges) = row
    let items = [
      HeldItem(
        item_guid: 11,
        item2_id: Item2Id(fixture_tables.root("Item2", item2)),
        location: 1,
        bag_index: 2,
        stack_count: held_count,
        words: store.ItemWords(
          random_stats: 0,
          charges:,
          item_flags: 0,
          expires_at_unix_ms: None,
          refund: None,
        ),
      ),
    ]
    let scene = sell(items:, index: 2, quantity:)
    let sale = asked(scene:)
    let #(_, _, buyback, _) =
      vendor_sale.answered(
        tables: character_tables.shared(),
        sale:,
        items:,
        currencies: scene.credits,
        buyback: Buyback(next_id: 3, entries: []),
        answer: store.Sold(amount: 100 + sale.first.paid, words: [
          store.SoldWord(
            item_guid: 11,
            words: store.ItemWords(
              random_stats: 0,
              charges:,
              item_flags: 0,
              expires_at_unix_ms: None,
              refund: None,
            ),
          ),
        ]),
      )
    let assert [entry] = buyback.entries as "the sale is one entry"
    assert entry.words.charges == charges as why
  })
}

/// A sold stack's buyback entry keeps the flags byte the stack held, which the store answers
/// with the stack (`store.SoldWord`), so a buy back returns a bound item bound: a whole sale
/// of a single item (Item2 48169) holding the soulbound bit, and a part sale (2 of 5) of a
/// stackable stack (Item2 20791) holding none. The client's sell price reads no bind rule
/// (`opcode.0xba.price`), so a bound item sells as any other.
pub fn a_sold_item_keeps_its_flags_on_the_buyback_entry_test() -> Nil {
  use <- owned_test.run(10_000)
  let cases = [
    #("a whole sale of a soulbound single item", 48_169, 1, 1, 1),
    #("a part sale of a stackable stack holding none", 20_791, 5, 2, 0),
  ]
  list.each(cases, fn(row) {
    let #(why, item2, held_count, quantity, item_flags) = row
    let items = [
      HeldItem(
        item_guid: 11,
        item2_id: Item2Id(fixture_tables.root("Item2", item2)),
        location: 1,
        bag_index: 2,
        stack_count: held_count,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags:,
          expires_at_unix_ms: None,
          refund: None,
        ),
      ),
    ]
    let scene = sell(items:, index: 2, quantity:)
    let sale = asked(scene:)
    let #(_, _, buyback, _) =
      vendor_sale.answered(
        tables: character_tables.shared(),
        sale:,
        items:,
        currencies: scene.credits,
        buyback: Buyback(next_id: 3, entries: []),
        answer: store.Sold(amount: 100 + sale.first.paid, words: [
          store.SoldWord(
            item_guid: 11,
            words: store.ItemWords(
              random_stats: 0,
              charges: 0,
              item_flags:,
              expires_at_unix_ms: None,
              refund: None,
            ),
          ),
        ]),
      )
    let assert [entry] = buyback.entries as "the sale is one entry"
    assert entry.words.item_flags == item_flags as why
  })
}

/// The ids a 0xBD frame removes and a 0xBA frame adds, in frame order, as `#(id, True)` for
/// an add and `#(id, False)` for a removal; other frames are skipped.
fn list_changes(effects effects: List(Effect)) -> List(#(Int, Bool)) {
  list.filter_map(vendor_support.frames(effects:), fn(frame) {
    case frame.message_id {
      id if id == buyback_added.message_id -> {
        let assert Ok(buyback_added.BuybackAdded(entry:)) =
          buyback_added.decode(frame.body)
          as "a 0xBA decodes"
        Ok(#(entry.buyback_id, True))
      }
      id if id == buyback_removed.message_id -> {
        let assert Ok(buyback_removed.BuybackRemoved(buyback_id:)) =
          buyback_removed.decode(frame.body)
          as "a 0xBD decodes"
        Ok(#(buyback_id, False))
      }
      _ -> Error(Nil)
    }
  })
}

fn entry_ids(buyback buyback: buyback.Buyback) -> List(Int) {
  list.map(buyback.entries, fn(entry) { entry.buyback_id })
}

/// A sale of `stacks` stacks answered with the buyback list held to `cap` entries.
fn sold_within(
  cap cap: Int,
  buyback buyback: buyback.Buyback,
  stacks stacks: Int,
) -> #(buyback.Buyback, List(Effect)) {
  let #(sale, answer) = vendor_support.sale_of_stacks(stacks:)
  let #(_, _, buyback, effects) =
    vendor_sale.answered_within(
      tables: character_tables.shared(),
      cap:,
      sale:,
      items: [],
      currencies: vendor_support.credits(total: 100),
      buyback:,
      answer:,
    )
  #(buyback, effects)
}

pub fn a_sale_past_the_buyback_cap_drops_the_oldest_entries_and_sends_a_0xbd_for_each_test() -> Nil {
  use <- owned_test.run(10_000)
  // A full list of 1154 entries (ids 1 to 1154) and one more stack sold drops entry 1, the
  // oldest. `opcode.0xbd` (0x1403b88d0) removes an entry by id.
  let full = vendor_support.buyback_listing(first_id: 1, count: 1154)
  let #(sale, answer) = vendor_support.sale_of_stacks(stacks: 1)
  let #(_, _, buyback, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items: [],
      currencies: vendor_support.credits(total: 100),
      buyback: full,
      answer:,
    )
  assert list.length(buyback.entries) == 1154
    as "the list stays at the cap the sale reached"
  assert list.take(entry_ids(buyback:), 2) == [2, 3]
    as "the oldest entry, id 1, dropped off the front"
  assert list.last(entry_ids(buyback:)) == Ok(1155)
    as "the sale's own entry is the newest"
  assert buyback.next_id == 1156 as "an id is never given again"
  assert list_changes(effects:) == [#(1, False), #(1155, True)]
    as "opcode.0xbd for the dropped id, then opcode.0xba for the sale's entry"
  // The same rule at lowered caps: (cap, entries held, stacks sold, ids dropped, ids left,
  // the new entries the client is told of). A sale whose own stacks fill the cap leaves only
  // its newest, and the client is never told of the others.
  [
    #(3, 3, 1, [1], [2, 3, 4], [4]),
    #(3, 3, 2, [1, 2], [3, 4, 5], [4, 5]),
    #(3, 2, 1, [], [1, 2, 3], [3]),
    #(2, 2, 3, [1, 2], [4, 5], [4, 5]),
  ]
  |> list.each(fn(row) {
    let #(cap, held, stacks, dropped, left, told) = row
    let #(buyback, effects) =
      sold_within(
        cap:,
        buyback: vendor_support.buyback_listing(first_id: 1, count: held),
        stacks:,
      )
    assert entry_ids(buyback:) == left
      as "the newest entries stay, oldest first, up to the cap"
    assert buyback.next_id == held + stacks + 1
      as "the ids of the stacks sold are taken even when the cap drops them"
    assert list_changes(effects:)
      == list.append(
        list.map(dropped, fn(id) { #(id, False) }),
        list.map(told, fn(id) { #(id, True) }),
      )
      as "a 0xBD for each dropped entry the client holds, before the 0xBA of each entry kept"
  })
}

/// The server's buyback list and the client's list of ids after one more sale: the client
/// applies each 0xBA (appends) and 0xBD (removes the id) the sale sent, in order.
fn after_sale(
  cap cap: Int,
  state state: #(buyback.Buyback, List(Int)),
  stacks stacks: Int,
) -> #(buyback.Buyback, List(Int)) {
  let #(buyback, client) = state
  let #(buyback, effects) = sold_within(cap:, buyback:, stacks:)
  #(
    buyback,
    list.fold(list_changes(effects:), client, fn(client, change) {
      case change {
        #(id, True) -> list.append(client, [id])
        #(id, False) -> {
          // The handler 0x1403b88d0 refuses an id it does not hold (0x80004005).
          assert list.contains(client, id)
            as "opcode.0xbd: the client refuses a 0xBD for an id it does not hold"
          list.filter(client, fn(held) { held != id })
        }
      }
    }),
  )
}

pub fn the_buyback_list_the_client_builds_from_the_sale_frames_equals_the_servers_after_any_run_of_sales_test() -> Nil {
  use <- owned_test.run(10_000)
  qcheck.given(
    qcheck.tuple2(
      qcheck.bounded_int(from: 1, to: 6),
      qcheck.list_from(qcheck.bounded_int(from: 1, to: 4)),
    ),
    fn(drawn) {
      let #(cap, sales) = drawn
      // The client starts with an empty list, as the server does: 0xBA appends
      // (`opcode.0xba.price`) and 0xBD removes the entry of its id (`opcode.0xbd`).
      let #(server, client) =
        list.fold(
          sales,
          #(Buyback(next_id: 1, entries: []), []),
          fn(state, stacks) { after_sale(cap:, state:, stacks:) },
        )
      assert client == entry_ids(buyback: server)
        as "the client's list is the server's, in the same order"
      assert list.length(server.entries) <= cap
        as "the list never holds more than the cap"
    },
  )
}

pub fn the_buyback_cap_is_the_most_entries_one_0xbc_carries_test() -> Nil {
  use <- owned_test.run(10_000)
  // `opcode.0xbc`: a 32-bit count then 908 bits for each entry (the schema's
  // `buyback_entry`): 130,983 bytes for 1154 entries and 131,097 for 1155, against
  // `largest_inner_body` 131,058.
  let wraps = fn(count) {
    encrypted_frame.wrap(
      wrapper: encrypted_frame.GameWrapper,
      inner: character_frame.buyback_list_frame(
        tables: character_tables.shared(),
        entries: vendor_support.buyback_listing(first_id: 1, count:).entries,
      ),
      cipher: connection_support.keyed(),
    )
  }
  let cap = vendor_sale.buyback_cap()
  assert cap == 1154 as "floor((131058 x 8 - 32) / 908)"
  assert result.is_ok(wraps(cap)) as "the largest list the cap allows wraps"
  assert result.is_error(wraps(cap + 1))
    as "one entry more does not fit the wrapper, so the cap is the most that does"
}

// The refund of a stack bought from a vendor (`opcode.0x111.shared_item_fields`,
// `0x14041bcc0.formula`): while it is open the client's sell tab shows the item's refund
// price in place of the Item2 row's, and the server pays that price.

/// The time of the sales below, the Unix milliseconds the rule reads as `now`.
const sold_at = 1_700_000_000_000

/// Words of a stack bought with a refund that ends at `until` and costs `unit_price` credits
/// for each item.
fn refund_words(
  until until: Int,
  unit_price unit_price: Int,
) -> store.ItemWords {
  store.ItemWords(
    ..store.plain_words,
    refund: Some(store.Refund(
      until_unix_ms: until,
      unit_price:,
      currency_type_id: currency.credits_type,
    )),
  )
}

/// A stack of Item2 `item2_id` in inventory slot `index` with the words given.
fn in_bag_with(
  guid guid: Int,
  item2_id item2_id: Int,
  index index: Int,
  count count: Int,
  words words: store.ItemWords,
) -> HeldItem {
  HeldItem(..in_bag(guid:, item2_id:, index:, count:), words:)
}

/// The sale of `quantity` of the stack at slot 0, which `item` is, at `sold_at`.
fn sell_at_time(
  item item: HeldItem,
  quantity quantity: Int,
  multiplier multiplier: Float,
) -> Scene {
  Scene(
    ..sell(items: [item], index: 0, quantity:),
    vendors: paying(multiplier:),
    now_unix_ms: sold_at,
  )
}

pub fn a_stack_inside_its_window_pays_the_refund_price_times_the_sell_multiplier_test() -> Nil {
  use <- owned_test.run(10_000)
  // The refund price of each item is 67 credits (the buy price of Item2 14838); the vendor
  // pays trunc(67 x multiplier) for each, in 32-bit floats, as it does a plain price
  // (`0x14041bcc0.formula`, `item_price.shown`). A durability of 1.0 takes no repair off.
  // #(multiplier, quantity, paid for the sale)
  [#(1.0, 3, 201), #(0.5, 3, 99), #(1.55, 2, 206), #(1.0, 1, 67)]
  |> list.each(fn(row) {
    let #(multiplier, quantity, paid) = row
    let item =
      in_bag_with(
        guid: 11,
        item2_id: 14_838,
        index: 0,
        count: 3,
        words: refund_words(until: sold_at + 1, unit_price: 67),
      )
    let sale = asked(scene: sell_at_time(item:, quantity:, multiplier:))
    assert sale.first.paid == paid
      as "0x14041bcc0: an open refund's entry replaces the row's price, then the multiplier cuts it to a whole credit"
    assert sale.currency_type_id == currency.credits_type
    assert sale.after == 100 + paid
  })
}

pub fn a_stack_after_its_window_pays_the_plain_sell_price_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 14838 sells for 10 (`item_price_test`). The window is open while its end is after
  // the time of the sale (`0x1403d8bc0`), so an end at the time itself is closed. The
  // client's tab keeps the refund price until the server sends 0x567 (gap), the server
  // pays its own rule.
  // #(the end of the window, paid for 2 items)
  [#(sold_at - 1, 20), #(sold_at, 20), #(sold_at + 1, 134)]
  |> list.each(fn(row) {
    let #(until, paid) = row
    let item =
      in_bag_with(
        guid: 11,
        item2_id: 14_838,
        index: 0,
        count: 2,
        words: refund_words(until:, unit_price: 67),
      )
    let sale = asked(scene: sell_at_time(item:, quantity: 2, multiplier: 1.0))
    assert sale.first.paid == paid
      as "a closed window pays the Item2 row's price"
  })
}

pub fn a_stack_with_bit_3_set_pays_the_plain_sell_price_test() -> Nil {
  use <- owned_test.run(10_000)
  // `0x14041bcc0`: the item's own price is read only while bit 3 of its flags is clear.
  let words =
    store.ItemWords(
      ..refund_words(until: sold_at + 60_000, unit_price: 67),
      item_flags: 8,
    )
  let item = in_bag_with(guid: 11, item2_id: 14_838, index: 0, count: 1, words:)
  let sale = asked(scene: sell_at_time(item:, quantity: 1, multiplier: 1.0))
  assert sale.first.paid == 10
    as "bit 3 closes the refund although its end is a minute away"
}

pub fn an_unsellable_item_inside_its_window_is_still_sold_back_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 12078 has every SellToVendor column 0 and flags 16384 (`table_rows Item2 12078`):
  // the row has no price, so CheckItemSellable 0x1403d6a10 refuses it with 23 only when the
  // item holds no open refund; with one it returns 0 before it reads the row's price.
  let held = fn(words) {
    in_bag_with(guid: 11, item2_id: 12_078, index: 0, count: 1, words:)
  }
  let open = held(refund_words(until: sold_at + 1, unit_price: 40))
  let sale =
    asked(scene: sell_at_time(item: open, quantity: 1, multiplier: 1.0))
  assert sale.first.paid == 40
    as "0x1403d6a10: an open refund is sold back at its own price"
  let closed = held(refund_words(until: sold_at, unit_price: 40))
  assert vendor_support.codes(
      effects: refused(scene: sell_at_time(
        item: closed,
        quantity: 1,
        multiplier: 1.0,
      )),
    )
    == [23]
    as "without an open refund the row's missing price answers 23"
}

pub fn a_junk_stack_inside_its_window_pays_the_refund_price_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 175 is junk (category 94) and sells for 1; Sell Junk takes every junk stack, and
  // one with an open refund is paid its refund price (`0x14041bcc0`), a plain one its row.
  let items = [
    in_bag_with(
      guid: 1,
      item2_id: 175,
      index: 0,
      count: 4,
      words: refund_words(until: sold_at + 1, unit_price: 9),
    ),
    in_bag(guid: 2, item2_id: 176, index: 1, count: 1),
  ]
  let scene = Scene(..selling_junk(items:), now_unix_ms: sold_at)
  let sale = asked(scene:)
  assert [sale.first, ..sale.rest]
    == [
      SoldItem(
        item_guid: 1,
        item2_id: Item2Id(175),
        location: 1,
        held_count: 4,
        sold_count: 4,
        paid: 36,
      ),
      SoldItem(
        item_guid: 2,
        item2_id: Item2Id(176),
        location: 1,
        held_count: 1,
        sold_count: 1,
        paid: 1,
      ),
    ]
    as "the refunded junk pays 4 x 9, the plain junk its 1"
}

pub fn a_partial_sale_of_a_refundable_stack_pays_per_item_and_keeps_the_rest_refundable_test() -> Nil {
  use <- owned_test.run(10_000)
  // The refund price is the cost of one item (`opcode.0x111.shared_item_fields`: the
  // entries are per item), so 2 of 5 pay 2 x 67 and the 3 left keep their window.
  let words = refund_words(until: sold_at + 5000, unit_price: 67)
  let items = [
    in_bag_with(guid: 12, item2_id: 14_838, index: 0, count: 5, words:),
  ]
  let scene =
    Scene(
      ..sell(items:, index: 0, quantity: 2),
      now_unix_ms: sold_at,
      credits: vendor_support.credits(total: 100),
    )
  let sale = asked(scene:)
  assert sale.first.paid == 134 as "2 of the 5 pay the refund price each"
  let #(left, _, _, _) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 1, entries: []),
      answer: store.Sold(amount: 234, words: [
        store.SoldWord(item_guid: 12, words:),
      ]),
    )
  assert left
    == [in_bag_with(guid: 12, item2_id: 14_838, index: 0, count: 3, words:)]
    as "the 3 left keep the stack's refund"
}

pub fn the_sold_stack_goes_to_the_buyback_with_its_words_and_the_price_paid_test() -> Nil {
  use <- owned_test.run(10_000)
  // The entry holds the credits paid, the refund price, and the stack's words with the
  // refund: a bought-back item keeps its refund (Jim's answer, 2026-12-13).
  let words = refund_words(until: sold_at + 5000, unit_price: 67)
  let items = [
    in_bag_with(guid: 12, item2_id: 14_838, index: 0, count: 2, words:),
  ]
  let scene = Scene(..sell(items:, index: 0, quantity: 2), now_unix_ms: sold_at)
  let sale = asked(scene:)
  let #(_, _, buyback, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items:,
      currencies: scene.credits,
      buyback: Buyback(next_id: 3, entries: []),
      answer: store.Sold(amount: 100 + sale.first.paid, words: [
        store.SoldWord(item_guid: 12, words:),
      ]),
    )
  assert buyback.entries
    == [
      BuybackEntry(
        buyback_id: 3,
        item2_id: Item2Id(14_838),
        item_guid: 12,
        quantity: 2,
        currency_type_id: currency.credits_type,
        amount: 134,
        words:,
      ),
    ]
    as "the entry's amount is the 2 x 67 paid and its words keep the refund"
  let assert [_, _, _, added] = vendor_support.frames(effects:)
    as "a 0x919, a 0xDD, a 0x148 and a 0xBA"
  assert_entry(
    frame: added,
    entry: entry(buyback_id: 3, item_id: 14_838, quantity: 2, paid: 134),
  )
}

pub fn a_sold_armor_is_offered_for_buyback_with_the_words_it_had_in_the_bag_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 1139: armor with one rune slot (`0x14040efb0`) and no stored word.
  let armor = in_bag(guid: 11, item2_id: 1139, index: 2, count: 1)
  let in_the_bag =
    item_frame.held_item_frame(
      tables: character_tables.shared(),
      item: armor,
      now_unix_ms: 0,
      reason: 0,
    )
  let assert Ok(bag) = item_added.decode(in_the_bag.body) as "0x111 decodes"
  let scene = sell(items: [armor], index: 2, quantity: 1)
  let sale = asked(scene:)
  let #(_, _, _, effects) =
    vendor_sale.answered(
      tables: character_tables.shared(),
      sale:,
      items: [armor],
      currencies: scene.credits,
      buyback: Buyback(next_id: 3, entries: []),
      answer: store.Sold(amount: 100 + sale.first.paid, words: [
        store.SoldWord(item_guid: 11, words: armor.words),
      ]),
    )
  let assert [_, _, _, added] = vendor_support.frames(effects:)
    as "a 0x919, a 0xDD, a 0x148 and a 0xBA for the stack"
  let assert Ok(buyback_added.BuybackAdded(entry: offered)) =
    buyback_added.decode(added.body)
    as "0xBA decodes"
  assert offered.random_stats == 0x0100000000000000
    as "opcode.0xba.random_stats: the armor is offered as version 1"
  assert list.contains([128, 256, 384, 512, 640, 768], offered.rune_slots)
    as "opcode.0x111.rune_words: its slot is offered typed with an element"
  assert #(offered.random_stats, offered.rune_slots)
    == #(bag.held_item.item.random_stats, bag.held_item.item.rune_slots)
    as "the entry shows the item the bag held"
}
