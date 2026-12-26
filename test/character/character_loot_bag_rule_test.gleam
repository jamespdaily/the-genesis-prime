//// The character's rule for the client's salvage request (`character_rule.step` on
//// `ItemSalvageRequested`, then the host's draw and the store's answer), over the shared fixture
//// tables (the client's Salvage and SalvageException tables whole). Expected values come from these
//// places.
//// - `0x1403c1460` (SalvageItem, the client's sender of 0x015E): refuses without sending when the
////   location is 300 or more, the bag index is 0xffffffff, or location 0 has an index of 31 or
////   more; the item is the one `0x1403ac780` finds at the place; a held flags byte with bit 4 (0x10,
////   `opcode.0x567`: skips the salvage check) shows item error 72 (0x48); then `CanSalvageItem`.
//// - `0x1403d67d0` (CanSalvageItem), in order: Item2 flags 0x100 gives 0x48; no Salvage row for the
////   item's Item2Type at or below the item's power level (Item2.powerLevel: FillItemInfo 0x1404445d0
////   puts it in the record at +0x160, and SetItemPowerLevelAndBudgetScale 0x14040d060 copies it to
////   the properties at +4, which `0x1403c1460` passes as FindSalvageRows' fourth argument) and no
////   SalvageException row gives 0x48; a level below GameFormula 1034's
////   dataint0 (8) and no exception row with bit 0 gives 0x2a; with an exception row, bit 1 (2) gives
////   0x2a while the level is below the Item2's requiredLevel (1 for a row of 0), and bit 2 (4) gives
////   0x20 unless the player holds Item2 74335 or 74313. The confirm button sends an
////   item that only a Salvage row allows, at level 8 or more; an exception row's bit 0 is what
////   `CanAutoSalvageItem` (0x1403ad020) takes as a right-click salvage.
//// - `tools/table_rows`: Item2 49996 and 49448 (type 449), 37106 (type 450) hold SalvageException
////   flags 1; 80876 flags 3 with requiredLevel 5; 92539 flags 1 with Item2 flags 0x101; 91285, 91286
////   and 92775 flags 5; 13366 flags 1; 447 (type 15, requiredLevel 50) and 14784 (type 202) hold no
////   exception row, and Salvage has rows for type 15, not 202; 447 has power level 52; 1133 (type 1,
////   power level 1, Item2 flags 1) holds no exception row and Salvage has rows for type 1 from level 5.
//// - FillItemInfo 0x1404445d0: the record's required level is the Item2's requiredLevel, or 1 when
////   that is 0 or the Item2's flags hold bit 0.
//// - `0x56A`: the item error frame (`inventory.failed`); the codes 0x48, 0x2a, 0x20 are the client's
////   item error numbers, 27 is Item_InventoryFull and 5 is DbFailure.
//// - `Item.CodeEnumItemUpdateReason`: Salvage is 5, the reason of the removal and the add.
//// Marked guesses: what a bag with no record, a key item and an item a Salvage row alone allows do
//// (the client's tables hold no contents of a bag, and the keys are not modelled), and that a roll
//// is over the sum of the recorded counts.

import character/character_loot_support as loot
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules, Rules}
import genesis_prime/character/item/inventory
import genesis_prime/character/message as character_message
import genesis_prime/data/message/item_action_failed
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/item_salvage_request.{ItemSalvageRequest}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2.{Item2}
import genesis_prime/platform/step/step.{type Now, Now}
import genesis_prime/platform/store/store.{
  type HeldItem, ForItems, ItemMade, ItemsNotSaved, ItemsSaved, SaveRefused,
}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/loot_bag_content.{Row}
import gleam/int
import gleam/list
import gleam/option.{None}
import shared/item/item_charge_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/path_unlock_support
import tools/owned_test

/// Item2 49996: a bag of type 449 (exception flags 1) with a record of two items, 39 of 78 each.
const bag_a = 49_996

/// Item2 49448: a bag of type 449 (exception flags 1) with a record of three items, 27, 17 and 3.
const bag_b = 49_448

/// Item2 37106: a bag of type 450 (exception flags 1) whose record names itself.
const self_bag = 37_106

/// Item2 80876: type 449, requiredLevel 5, exception flags 3 (the level gate).
const gated = 80_876

/// Item2 13366: exception flags 1 and no record.
const without_record = 13_366

/// Item2 92539: exception flags 1, Item2 flags 0x101 (0x100 refuses a salvage).
const flagged_row = 92_539

/// Item2 447: type 15 (a Salvage row), requiredLevel 50, no exception row.
const salvage_row_only = 447

/// Item2 14784: type 202, no exception row and no Salvage row.
const neither = 14_784

/// Item2 1133: type 1, which Salvage rows name from level 5, and a power level of 1; no exception
/// row.
const below_salvage_rows = 1133

/// Items of the records: 49988 (type 462, stack 99), 20587, 49451 (stack 99), 49378, 49424, 29153
/// (stack 1).
const yield_a1 = 49_988

const yield_a2 = 20_587

const yield_b1 = 49_451

const yield_b2 = 49_378

const yield_b3 = 49_424

const yield_single = 29_153

const in_bags = 1

const item_error_unusable = 0x48

const item_error_level = 0x2a

const item_error_key = 0x20

const item_inventory_full = 27

const db_failure = 5

const reason_salvage = 5

const opcode_item_added = 0x0111

const opcode_item_removed = 0x0148

const opcode_item_count_changed = 0x017F

const opcode_item_failed = 0x056A

fn clock() -> Now {
  Now(monotonic_ms: 1000, filetime: 133_900_000_000_000_000 + 10_000_000)
}

/// The records the tests plant: each bag's items and how many recorded openings gave each.
fn records() -> List(loot_bag_content.Row) {
  [
    Row(bag_item2_id: bag_a, item2_id: yield_a1, drops: 39),
    Row(bag_item2_id: bag_a, item2_id: yield_a2, drops: 39),
    Row(bag_item2_id: bag_b, item2_id: yield_b1, drops: 27),
    Row(bag_item2_id: bag_b, item2_id: yield_b2, drops: 17),
    Row(bag_item2_id: bag_b, item2_id: yield_b3, drops: 3),
    Row(bag_item2_id: self_bag, item2_id: self_bag, drops: 87),
    Row(bag_item2_id: self_bag, item2_id: yield_single, drops: 1966),
    Row(bag_item2_id: gated, item2_id: yield_b1, drops: 1),
    Row(bag_item2_id: flagged_row, item2_id: yield_b1, drops: 1),
    Row(bag_item2_id: 91_285, item2_id: yield_b1, drops: 1),
  ]
}

/// A bag of the character, at a place of the bags.
fn bag(
  guid guid: Int,
  item2 item2: Int,
  index index: Int,
  count count: Int,
) -> HeldItem {
  item_charge_support.held(
    guid:,
    item2:,
    location: in_bags,
    bag_index: index,
    count:,
    charges: 0,
  )
}

/// A player of this level who holds `items` besides what it entered with, with the planted records.
fn player(level level: Int, items items: List(HeldItem)) -> #(State, Rules) {
  let #(player, rules) =
    driver.a_player_in(tables: character_tables.shared(), level:, quests: [])
  let assert Ok(contents) =
    loot_bag_content.select(rows: records(), tables: rules.tables)
    as "the planted records name items the fixture holds"
  #(
    State(..player.character, items: list.append(player.character.items, items)),
    Rules(..rules, bag_contents: contents),
  )
}

fn request_for(
  state state: State,
  rules rules: Rules,
  item item: HeldItem,
) -> #(State, List(Out)) {
  request_at(
    state:,
    rules:,
    location: item.location,
    bag_index: item.bag_index,
    guid: item.item_guid,
  )
}

fn request_at(
  state state: State,
  rules rules: Rules,
  location location: Int,
  bag_index bag_index: Int,
  guid guid: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: clock(),
    message: character_message.ItemSalvageRequested(request: ItemSalvageRequest(
      place: ItemPlace(location:, bag_index:),
      item_guid: guid,
    )),
  )
}

fn drawn(
  state state: State,
  rules rules: Rules,
  word word: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: clock(),
    message: character_message.Drawn(entropy: <<word:size(32)>>),
  )
}

fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: clock(),
    message: character_message.Answered(
      outcome: character_ask.Answered(answer: ForItems(answer:)),
    ),
  )
}

/// What the client is told about items, in order.
type Told {
  Removed(guid: Int, reason: Int)
  Counted(guid: Int, count: Int, reason: Int)
  Added(
    guid: Int,
    item2: Int,
    location: Int,
    bag_index: Int,
    count: Int,
    reason: Int,
  )
  Failed(guid: Int, code: Int)
}

fn told(outs outs: List(Out)) -> List(Told) {
  list.filter_map(driver.link_frames(outs:), fn(frame) {
    case frame.message_id {
      id if id == opcode_item_removed -> {
        let assert Ok(message) = item_removed.decode(frame.body)
        Ok(Removed(guid: message.item_guid, reason: message.reason))
      }
      id if id == opcode_item_count_changed -> {
        let assert Ok(message) = item_count_changed.decode(frame.body)
        Ok(Counted(
          guid: message.item_guid,
          count: message.count,
          reason: message.reason,
        ))
      }
      id if id == opcode_item_added -> {
        let assert Ok(message) = item_added.decode(frame.body)
        let item = message.held_item.item
        Ok(Added(
          guid: item.item_guid,
          item2: item.item_id,
          location: item.location,
          bag_index: item.bag_index,
          count: item.stack_count,
          reason: message.held_item.reason,
        ))
      }
      id if id == opcode_item_failed -> {
        let assert Ok(message) = item_action_failed.decode(frame.body)
        Ok(Failed(guid: message.unread_1, code: message.code))
      }
      _ -> Error(Nil)
    }
  })
}

/// Asserts the request changed nothing and told nothing, and says so in one warning.
fn assert_no_effect(
  name name: String,
  before before: State,
  after after: State,
  outs outs: List(Out),
) -> Nil {
  assert after == before as { name <> ": the character is as it was" }
  assert told(outs:) == [] as { name <> ": nothing is told" }
  assert path_unlock_support.asked(outs:) == []
    as { name <> ": the store is not asked" }
  assert list.length(driver.warnings(outs:)) == 1
    as { name <> ": one warning says the request is not acted on" }
}

/// Asserts the request was refused with this item error and changed nothing.
fn assert_refused(
  name name: String,
  before before: State,
  after after: State,
  outs outs: List(Out),
  guid guid: Int,
  code code: Int,
) -> Nil {
  assert told(outs:) == [Failed(guid:, code:)]
    as { name <> ": only the item error is sent" }
  assert path_unlock_support.asked(outs:) == []
    as { name <> ": the store is not asked" }
  assert after == before as { name <> ": the item is kept" }
}

pub fn salvage_request_with_an_item_place_the_client_would_not_send_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's SalvageItem (0x1403c1460) refuses a location of 300 or more, a bag index of
  // 0xffffffff, and a worn index of 31 or more before it looks for an item, so a bag held at
  // such a place is still not opened.
  list.each(
    [
      #("location 300", 300, 0),
      #("location 511", 511, 3),
      #("the largest bag index", in_bags, 4_294_967_295),
      #("worn index 31", 0, 31),
      #("worn index 32", 0, 32),
    ],
    fn(case_) {
      let #(name, location, bag_index) = case_
      let planted =
        item_charge_support.held(
          guid: 9101,
          item2: bag_a,
          location:,
          bag_index:,
          count: 1,
          charges: 0,
        )
      let #(state, rules) = player(level: 3, items: [planted])
      let #(after, outs) =
        request_at(state:, rules:, location:, bag_index:, guid: 9101)
      assert_no_effect(name:, before: state, after:, outs:)
    },
  )
}

pub fn salvage_request_is_refused_for_an_item_the_client_would_not_send_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 14784 is of type 202: no SalvageException row, no Salvage row (CanSalvageItem's 0x48).
  let plain = bag(guid: 9101, item2: neither, index: 4, count: 3)
  let #(state, rules) = player(level: 12, items: [plain])
  let #(after, outs) = request_for(state:, rules:, item: plain)
  assert_refused(
    name: "an item no row allows",
    before: state,
    after:,
    outs:,
    guid: 9101,
    code: item_error_unusable,
  )
  // Item2 1133 is of type 1, whose lowest Salvage row is level 5, and its power level is 1: no
  // Salvage row is at or below it (the client's FindSalvageRows), so the client refuses with 0x48.
  let low = bag(guid: 9102, item2: below_salvage_rows, index: 5, count: 1)
  let #(state, rules) = player(level: 12, items: [low])
  let #(after, outs) = request_for(state:, rules:, item: low)
  assert_refused(
    name: "an item below its type's lowest Salvage row",
    before: state,
    after:,
    outs:,
    guid: 9102,
    code: item_error_unusable,
  )
  // A place with no item is one the client finds none at (CanSalvageItem's 6, never sent).
  let #(after, outs) =
    request_at(state:, rules:, location: in_bags, bag_index: 20, guid: 9101)
  assert_no_effect(name: "an empty place", before: state, after:, outs:)
}

pub fn salvage_request_below_the_level_gate_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // An exception row with bit 1 refuses below the Item2's requiredLevel (80876: 5).
  let gate = bag(guid: 9101, item2: gated, index: 4, count: 1)
  let #(state, rules) = player(level: 4, items: [gate])
  let #(after, outs) = request_for(state:, rules:, item: gate)
  assert_refused(
    name: "level 4 of a gate of 5",
    before: state,
    after:,
    outs:,
    guid: 9101,
    code: item_error_level,
  )
  let #(state, rules) = player(level: 5, items: [gate])
  let #(_, outs) = request_for(state:, rules:, item: gate)
  assert outs |> list.contains(character_rule.Draw(count: 4))
    as "level 5 meets the gate, and the roll is asked for"
  // The client counts the required level as 1 when the Item2's flags hold bit 0 or the column is 0
  // (FillItemInfo 0x1404445d0), so the gate of an item with that bit never holds a player back.
  let assert Ok(row) = item2.get(tables: rules.tables, id: Item2Id(gated))
  assert item_property.required_level_of(row) == 5
  assert item_property.required_level_of(Item2(..row, flags: 1)) == 1
    as "flags bit 0 sets the required level to 1"
  assert item_property.required_level_of(Item2(..row, required_level: 0)) == 1
  // An exception row without bit 1 has no gate: a bag of flags 1 opens at level 3.
  let open = bag(guid: 9102, item2: bag_a, index: 5, count: 1)
  let #(state, rules) = player(level: 3, items: [open])
  let #(_, outs) = request_for(state:, rules:, item: open)
  assert outs |> list.contains(character_rule.Draw(count: 4))
    as "flags 1 holds no level gate"
  // An item with a Salvage row and no exception row is held to GameFormula 1034's level, 8.
  let by_button = bag(guid: 9103, item2: salvage_row_only, index: 6, count: 1)
  let #(state, rules) = player(level: 7, items: [by_button])
  let #(after, outs) = request_for(state:, rules:, item: by_button)
  assert_refused(
    name: "level 7 on the button's path",
    before: state,
    after:,
    outs:,
    guid: 9103,
    code: item_error_level,
  )
}

pub fn salvage_request_for_a_flagged_item_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 flags 0x100 (CanSalvageItem's first check) refuses an item an exception row allows.
  let by_row = bag(guid: 9101, item2: flagged_row, index: 4, count: 1)
  let #(state, rules) = player(level: 12, items: [by_row])
  let #(after, outs) = request_for(state:, rules:, item: by_row)
  assert_refused(
    name: "Item2 flags 0x100",
    before: state,
    after:,
    outs:,
    guid: 9101,
    code: item_error_unusable,
  )
  // The held flags byte's bit 4 (0x10, SalvageItem 0x1403c1460) refuses a bag that has a record.
  let marked =
    store.HeldItem(
      ..bag(guid: 9102, item2: bag_a, index: 5, count: 1),
      words: store.ItemWords(
        ..bag(guid: 9102, item2: bag_a, index: 5, count: 1).words,
        item_flags: 0x10,
      ),
    )
  let #(state, rules) = player(level: 12, items: [marked])
  let #(after, outs) = request_for(state:, rules:, item: marked)
  assert_refused(
    name: "held flags bit 4",
    before: state,
    after:,
    outs:,
    guid: 9102,
    code: item_error_unusable,
  )
  // Another bit of the byte (soulbound, bit 0) does not refuse it.
  let bound =
    store.HeldItem(
      ..marked,
      words: store.ItemWords(..marked.words, item_flags: 0x01),
    )
  let #(state, rules) = player(level: 12, items: [bound])
  let #(_, outs) = request_for(state:, rules:, item: bound)
  assert outs |> list.contains(character_rule.Draw(count: 4))
    as "a soulbound bag opens"
}

pub fn salvage_request_guid_must_match_the_held_item_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client sends the guid of the item it found at the place, so a guid that is not the held
  // item's is a request it never sends.
  let held = bag(guid: 9101, item2: bag_a, index: 4, count: 1)
  let #(state, rules) = player(level: 3, items: [held])
  let #(after, outs) =
    request_at(state:, rules:, location: in_bags, bag_index: 4, guid: 9102)
  assert_no_effect(name: "another guid", before: state, after:, outs:)
}

pub fn salvage_request_for_a_key_item_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Exception flags 5 hold bit 2: the client refuses with 0x20 unless the player holds the key
  // 74335 or 74313. The keys are not modelled, so the three items are refused with 0x20 and kept
  // (marked guess: the opening of a lockbox).
  list.each([91_285, 91_286, 92_775], fn(item2) {
    let key_item = bag(guid: 9101, item2:, index: 4, count: 1)
    let #(state, rules) = player(level: 50, items: [key_item])
    let #(after, outs) = request_for(state:, rules:, item: key_item)
    assert_refused(
      name: "item " <> int.to_string(item2),
      before: state,
      after:,
      outs:,
      guid: 9101,
      code: item_error_key,
    )
  })
}

pub fn salvage_request_for_a_salvage_row_item_has_no_effect_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 447 is of type 15, which a Salvage row names, and holds no exception row: the client
  // sends it from the confirm button at level 8 or more, and the server gives it no contents.
  let by_button = bag(guid: 9101, item2: salvage_row_only, index: 4, count: 1)
  let #(state, rules) = player(level: 50, items: [by_button])
  let #(after, outs) = request_for(state:, rules:, item: by_button)
  assert_no_effect(name: "a Salvage row alone", before: state, after:, outs:)
}

pub fn bag_without_a_record_is_refused_and_kept_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 13366 has an exception row with bit 0 and no record: refused with 0x48 and kept (marked
  // guess).
  let unrecorded = bag(guid: 9101, item2: without_record, index: 4, count: 2)
  let #(state, rules) = player(level: 12, items: [unrecorded])
  let #(after, outs) = request_for(state:, rules:, item: unrecorded)
  assert_refused(
    name: "a bag with no record",
    before: state,
    after:,
    outs:,
    guid: 9101,
    code: item_error_unusable,
  )
}

pub fn bag_with_a_retail_record_gives_one_recorded_item_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = bag(guid: 9101, item2: bag_a, index: 5, count: 1)
  let #(state, rules) = player(level: 3, items: [held])
  let #(rolling, outs) = request_for(state:, rules:, item: held)
  assert outs == [character_rule.Draw(count: 4)]
    as "the roll is asked for one 32-bit word, and nothing is told or saved yet"
  let #(asked, outs) = drawn(state: rolling, rules:, word: 0)
  assert told(outs:) == [] as "nothing is told before the store saved"
  let assert [store.Items(store.OpenBag(bag: opened, bag_after:, placed:, ..))] =
    path_unlock_support.asked(outs:)
    as "one request asks the store to remove the bag and give the item together"
  assert opened == held
  assert bag_after == 0 as "the only bag of its stack goes"
  assert placed.item2_id.value == yield_a1
  assert placed.grow == []
  let assert [made] = placed.make as "the item is made in a free place"
  assert made.location == in_bags
  assert made.bag_index == 0
    as "the first free place of the bags, not the freed slot 5"
  assert made.stack_count == 1
  // The store saved it: the character holds the yield and not the bag, and is told both.
  let #(done, outs) = answered(state: asked, rules:, answer: ItemMade(9200))
  assert told(outs:)
    == [
      Removed(guid: 9101, reason: reason_salvage),
      Added(
        guid: 9200,
        item2: yield_a1,
        location: in_bags,
        bag_index: 0,
        count: 1,
        reason: reason_salvage,
      ),
    ]
    as "the bag is removed, then the item is added"
  assert list.find(done.items, fn(item) { item.item_guid == 9101 })
    == Error(Nil)
    as "the bag is gone"
  let assert Ok(yielded) =
    list.find(done.items, fn(item) { item.item_guid == 9200 })
  assert yielded.item2_id.value == yield_a1
  assert yielded.stack_count == 1
  // A bag of a stack loses one of it.
  let stack = bag(guid: 9102, item2: bag_a, index: 6, count: 4)
  let #(state, rules) = player(level: 3, items: [stack])
  let #(rolling, _) = request_for(state:, rules:, item: stack)
  let #(_, outs) = drawn(state: rolling, rules:, word: 0)
  let assert [store.Items(store.OpenBag(bag_after:, ..))] =
    path_unlock_support.asked(outs:)
  assert bag_after == 3 as "a stack of 4 keeps 3"
}

pub fn bag_roll_follows_the_recorded_drop_chance_test() -> Nil {
  use <- owned_test.run(60_000)
  // Bag B's record: 49451 in 27 openings, 49378 in 17, 49424 in 3, the weights laid end to end over
  // their sum, 47 (a marked guess: the recorded chances add to under 100 percent).
  let held = bag(guid: 9101, item2: bag_b, index: 5, count: 1)
  let #(state, rules) = player(level: 3, items: [held])
  let #(rolling, _) = request_for(state:, rules:, item: held)
  list.each(
    [
      #("the lowest word", 0, yield_b1),
      #(
        "the last point of the first item",
        loot.first_word_at(point: 26, total: 47),
        yield_b1,
      ),
      #(
        "the first point of the second",
        loot.first_word_at(point: 27, total: 47),
        yield_b2,
      ),
      #(
        "the last point of the second",
        loot.first_word_at(point: 43, total: 47),
        yield_b2,
      ),
      #(
        "the first point of the third",
        loot.first_word_at(point: 44, total: 47),
        yield_b3,
      ),
      #("the highest word", 4_294_967_295, yield_b3),
    ],
    fn(case_) {
      let #(name, word, expected) = case_
      let #(_, outs) = drawn(state: rolling, rules:, word:)
      let assert [store.Items(store.OpenBag(placed:, ..))] =
        path_unlock_support.asked(outs:)
        as { name <> ": the store is asked" }
      assert placed.item2_id.value == expected
        as { name <> ": the item rolled" }
    },
  )
}

pub fn bag_that_yields_itself_is_placed_like_any_item_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 37106 names itself in its record (87 of 2053 openings). A stack of 5 loses one and the
  // roll's yield joins the stack again: the stack ends at 5, told as 4 and then 5.
  let stack = bag(guid: 9102, item2: self_bag, index: 6, count: 5)
  let #(state, rules) = player(level: 3, items: [stack])
  let #(rolling, _) = request_for(state:, rules:, item: stack)
  let #(asked, outs) = drawn(state: rolling, rules:, word: 0)
  let assert [store.Items(store.OpenBag(bag_after:, placed:, ..))] =
    path_unlock_support.asked(outs:)
  assert bag_after == 5 as "the stack ends where it was"
  assert placed.grow == []
    as "the growth of the bag's own stack is in bag_after"
  assert placed.make == []
  let #(done, outs) = answered(state: asked, rules:, answer: ItemsSaved)
  assert told(outs:)
    == [
      Counted(guid: 9102, count: 4, reason: reason_salvage),
      Counted(guid: 9102, count: 5, reason: reason_salvage),
    ]
    as "one is removed and one is placed"
  let assert Ok(held) =
    list.find(done.items, fn(item) { item.item_guid == 9102 })
  assert held.stack_count == 5
  // The last bag of a stack goes, and the same item is made in a place (the bag's slot is free).
  let single = bag(guid: 9103, item2: self_bag, index: 7, count: 1)
  let #(state, rules) = player(level: 3, items: [single])
  let #(rolling, _) = request_for(state:, rules:, item: single)
  let #(asked, outs) = drawn(state: rolling, rules:, word: 0)
  let assert [store.Items(store.OpenBag(bag_after:, placed:, ..))] =
    path_unlock_support.asked(outs:)
  assert bag_after == 0
  assert list.length(placed.make) == 1
  let #(done, outs) = answered(state: asked, rules:, answer: ItemMade(9300))
  assert told(outs:)
    == [
      Removed(guid: 9103, reason: reason_salvage),
      Added(
        guid: 9300,
        item2: self_bag,
        location: in_bags,
        bag_index: 0,
        count: 1,
        reason: reason_salvage,
      ),
    ]
  assert list.any(done.items, fn(item) { item.item_guid == 9300 })
}

/// Items that fill every slot of the bags but the one at `kept`, each a full stack of an item no
/// bag yields.
fn fillers(
  state state: State,
  rules rules: Rules,
  kept kept: Int,
) -> List(HeldItem) {
  let assert Ok(size) = inventory.size(items: state.items, tables: rules.tables)
    as "the bags' size is read"
  int.range(from: 0, to: size, with: [], run: fn(indexes, index) {
    [index, ..indexes]
  })
  |> list.reverse
  |> list.filter(fn(index) { index != kept })
  |> list.map(fn(index) {
    item_charge_support.held(
      guid: 8000 + index,
      item2: neither,
      location: in_bags,
      bag_index: index,
      count: 250,
      charges: 0,
    )
  })
}

pub fn bag_open_uses_the_slot_the_bag_frees_when_the_bags_are_full_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(base, rules) = player(level: 3, items: [])
  let held = bag(guid: 9101, item2: bag_a, index: 5, count: 1)
  let full =
    State(
      ..base,
      items: list.append(base.items, [
        held,
        ..fillers(state: base, rules:, kept: 5)
      ]),
    )
  let #(rolling, _) = request_for(state: full, rules:, item: held)
  let #(asked, outs) = drawn(state: rolling, rules:, word: 0)
  let assert [store.Items(store.OpenBag(placed:, ..))] =
    path_unlock_support.asked(outs:)
    as "a bag that is the last of its stack frees a slot, so the yield fits"
  let assert [made] = placed.make
  assert made.location == in_bags
  assert made.bag_index == 5 as "the yield goes into the bag's own slot"
  let #(done, outs) = answered(state: asked, rules:, answer: ItemMade(9200))
  assert told(outs:)
    == [
      Removed(guid: 9101, reason: reason_salvage),
      Added(
        guid: 9200,
        item2: yield_a1,
        location: in_bags,
        bag_index: 5,
        count: 1,
        reason: reason_salvage,
      ),
    ]
  assert list.any(done.items, fn(item) { item.item_guid == 9200 })
  // A bag of a stack frees no slot: a yield that needs one is refused with Item_InventoryFull
  // and nothing changes.
  let stack = bag(guid: 9102, item2: bag_a, index: 5, count: 2)
  let crowded =
    State(
      ..base,
      items: list.append(base.items, [
        stack,
        ..fillers(state: base, rules:, kept: 5)
      ]),
    )
  let #(rolling, _) = request_for(state: crowded, rules:, item: stack)
  let #(after, outs) = drawn(state: rolling, rules:, word: 0)
  assert told(outs:) == [Failed(guid: 9102, code: item_inventory_full)]
    as "the bags have no place for the yield"
  assert path_unlock_support.asked(outs:) == [] as "the store is not asked"
  assert State(..after, rolling: None) == State(..crowded, rolling: None)
    as "the bag is kept"
}

pub fn bag_yield_stacks_onto_a_held_stack_test() -> Nil {
  use <- owned_test.run(60_000)
  // The character holds 49988 (stack 99) at (1, 3): the yield joins it.
  let held_stack = bag(guid: 9150, item2: yield_a1, index: 3, count: 10)
  let held = bag(guid: 9101, item2: bag_a, index: 5, count: 1)
  let #(state, rules) = player(level: 3, items: [held_stack, held])
  let #(rolling, _) = request_for(state:, rules:, item: held)
  let #(asked, outs) = drawn(state: rolling, rules:, word: 0)
  let assert [store.Items(store.OpenBag(placed:, ..))] =
    path_unlock_support.asked(outs:)
  assert placed.make == [] as "no new stack is made"
  assert placed.grow
    == [store.StackGrowth(item_guid: 9150, held_count: 10, new_count: 11)]
  let #(done, outs) = answered(state: asked, rules:, answer: ItemsSaved)
  assert told(outs:)
    == [
      Removed(guid: 9101, reason: reason_salvage),
      Counted(guid: 9150, count: 11, reason: reason_salvage),
    ]
    as "the bag is removed and the held stack grows"
  let assert Ok(grown) =
    list.find(done.items, fn(item) { item.item_guid == 9150 })
  assert grown.stack_count == 11
}

pub fn bag_open_frames_carry_the_salvage_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  // A stack of bags lowered (0x017F), and the yield made (0x0111): both carry Salvage, 5.
  let stack = bag(guid: 9102, item2: bag_a, index: 6, count: 4)
  let #(state, rules) = player(level: 3, items: [stack])
  let #(rolling, _) = request_for(state:, rules:, item: stack)
  let #(asked, _) = drawn(state: rolling, rules:, word: 0)
  let #(_, outs) = answered(state: asked, rules:, answer: ItemMade(9200))
  assert told(outs:)
    == [
      Counted(guid: 9102, count: 3, reason: reason_salvage),
      Added(
        guid: 9200,
        item2: yield_a1,
        location: in_bags,
        bag_index: 0,
        count: 1,
        reason: reason_salvage,
      ),
    ]
    as "the lowered stack and the added item both carry reason 5"
  // The last bag removed (0x0148) and a held stack grown (0x017F): the same reason.
  let held_stack = bag(guid: 9150, item2: yield_a1, index: 3, count: 10)
  let held = bag(guid: 9101, item2: bag_a, index: 5, count: 1)
  let #(state, rules) = player(level: 3, items: [held_stack, held])
  let #(rolling, _) = request_for(state:, rules:, item: held)
  let #(asked, _) = drawn(state: rolling, rules:, word: 0)
  let #(_, outs) = answered(state: asked, rules:, answer: ItemsSaved)
  assert list.all(told(outs:), fn(change) {
    case change {
      Removed(reason:, ..) | Counted(reason:, ..) | Added(reason:, ..) ->
        reason == reason_salvage
      Failed(..) -> False
    }
  })
    as "every frame carries reason 5"
  assert told(outs:) != []
}

pub fn bag_open_is_answered_only_after_the_store_saved_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = bag(guid: 9101, item2: bag_a, index: 5, count: 1)
  let #(state, rules) = player(level: 3, items: [held])
  let #(rolling, outs) = request_for(state:, rules:, item: held)
  assert told(outs:) == [] as "the request tells nothing"
  let #(asked, outs) = drawn(state: rolling, rules:, word: 0)
  assert told(outs:) == [] as "the roll tells nothing"
  assert list.length(path_unlock_support.asked(outs:)) == 1
    as "the store is asked first"
  // A save the store did not make keeps the bag and tells DbFailure, as a failed satchel move does.
  list.each(
    [
      #("not saved", ItemsNotSaved),
      #("refused", SaveRefused(constraint: "character_item_one_per_slot")),
    ],
    fn(case_) {
      let #(name, answer) = case_
      let #(after, outs) = answered(state: asked, rules:, answer:)
      assert told(outs:) == [Failed(guid: 9101, code: db_failure)]
        as { name <> ": only the item error is sent" }
      assert list.find(after.items, fn(item) { item.item_guid == 9101 })
        == Ok(held)
        as { name <> ": the bag is kept" }
    },
  )
  // An answer no opening asked for ends the connection.
  let #(_, outs) =
    answered(state: asked, rules:, answer: store.CurrencySet(amount: 0))
  assert list.any(outs, fn(out) {
    case out {
      character_rule.Ends(..) -> True
      _ -> False
    }
  })
    as "an answer of another request ends the connection"
}
