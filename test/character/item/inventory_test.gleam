//// The player's item moves (`genesis_prime/character/item/inventory`): the client's 0x182,
//// taken against the held items, and the store's answer to the move it asked
//// for. Expected values come from these places.
//// - `opcode.0x182`, 0x1403ad100, 0x1403aecd0 and 0x1403b11b0: the checks the
////   client runs on a move and the GenericError code each gives, which the
////   server answers a move it refuses with (0x56A). The codes are the client's
////   `GameLib.CodeEnumGenericError`: 1 Params, 2 PlayerBusy, 5 DbFailure, 31
////   Item_NotValidforSlot, 32 Item_Locked, 37 Item_BagToSmall, 57
////   Player_CantDoWhileDead, 63 Player_CannotWhileInCombat.
//// - `opcode.0x569`: an item moved to an empty place is the item's guid and the
////   place as one 64-bit value, the bag index in bits 0 to 7 and the location
////   in bits 8 to 15, so inventory slot 5 is 1 * 256 + 5 = 261.
//// - `opcode.0x568`: a swap is two pairs of a guid and a place, the moved item
////   at the destination first and the other item at the source second.
//// - `opcode.0x111.guid`: an item keeps its guid when it moves.
//// - The items are the Engineer's Novice set the tests' character wears (guids 1
////   to 7 in bag order, `novice_tables`), each at the bag index of its slot, and
////   a second copy of the chest piece in inventory slot 0 (guid 8): the equipped
////   slot flags of an item are its own, so the copy fits the chest slot, bag
////   index 0, and no other.
//// - A refusal's guid is the guid of the item at the source, or 0 for no item:
////   the client reads none (`opcode.0x56a`), so which one is the server's choice.
//// - A move to a location the server keeps no items at (3 to 99 except 10) is
////   refused with code 1: the server's choice (the coordinator's decision on the
////   issue's test list), as the client sends such a move only for locations the
////   server never fills.
//// - Stacks: `opcode.0x17d` (a split is 0x17D {guid, place, count}, which the
////   client sends only onto an empty slot, 0x1406d48c0), `opcode.0x149` (a
////   delete is 0x149 {place}; its sender 0x1403c1360 refuses an Item2 with flags
////   0x10000 with 156), `opcode.0x17f` and `opcode.0x148` (the replies),
////   `opcode.0x111` (the new stack) and 0x1403b8060 (the reason 0, StackSplit,
////   raises no notice). A merge is a 0x182 onto a stack of the same stackable
////   Item2 (0x1406d50f0). The Item2 rows are the client's own, roots of the
////   fixture: 1039 stacks to 20 (its category's flags hold 0x4), 12049 is a bag
////   that holds 6 with no stackable flag, and 80875 has flags 0x10000 and
////   stacks to 1.

import character/item/equip_requirement_support
import character/item/item_flags_support
import character/world_entry_support
import genesis_prime/character/ability/ability_book_frame
import genesis_prime/character/item/equip_requirement.{type Wearer, Wearer}
import genesis_prime/character/item/inventory.{
  type Effect, type Moving, type Taken, Asks, EquipCheckBroken, Log, NoItemRow,
  Refused, Send,
}
import genesis_prime/data/message/item_action_failed.{ItemActionFailed}
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed.{ItemCountChanged}
import genesis_prime/data/message/item_delete.{ItemDelete}
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_moved.{ItemMoved}
import genesis_prime/data/message/item_place
import genesis_prime/data/message/item_removed.{ItemRemoved}
import genesis_prime/data/message/item_split
import genesis_prime/data/message/items_swapped.{ItemsSwapped}
import genesis_prime/data/table/id.{Item2Id, Spell4BaseId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{
  type HeldItem, AccountId, HeldItem, ItemMade, ItemMove, ItemPlace,
  ItemsNotSaved, ItemsSaved, MergeItems, MoveItems, SaveRefused, SplitItem,
}
import genesis_prime/root/table_loader/derivation
import genesis_prime/root/table_loader/server_table
import genesis_prime/shared/item/item_frame
import genesis_prime/unit/life/player_life.{type Life}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import gleam/string
import support/bank_support
import support/character_intent_support
import support/character_support
import support/character_tables
import support/fixture_tables
import support/game_connection_support
import tools/owned_test
import unit/life/player_life_support

/// The Engineer's seven worn items, guids 1 to 7 in bag order, with a second
/// chest piece in inventory slot 0 (guid 8).
fn held() -> List(HeldItem) {
  let worn =
    world_entry_support.novice_items(
      character: game_connection_support.world_character(),
    )
  let assert [chest, ..] = worn
    as "the Engineer's set has its chest piece first"
  assert chest.bag_index == 0
    as "the chest slot is bag index 0, the lowest bit of its slot flags"
  list.append(worn, [
    HeldItem(
      item_guid: 8,
      item2_id: chest.item2_id,
      location: 1,
      bag_index: 0,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    ),
  ])
}

/// A copy of the worn chest piece in the bank, which the server never opens.
fn bank_item() -> HeldItem {
  let assert [chest, ..] = held()
  HeldItem(..chest, item_guid: 9, location: 2, bag_index: 0)
}

fn fighting() -> Life {
  let #(life, _) =
    player_life.threatened(
      life: player_life_support.alive(),
      unit_id: 7,
      creature_life: 3,
      gone: set.new(),
    )
  assert player_life.in_combat(life:)
  life
}

/// The body of a 0x182 from one place to another.
fn move_body(from from: #(Int, Int), to to: #(Int, Int)) -> BitArray {
  game_connection_support.item_move_body(
    from: item_place.ItemPlace(location: from.0, bag_index: from.1),
    to: item_place.ItemPlace(location: to.0, bag_index: to.1),
  )
}

/// The move of the Engineer of the tests (`equip_requirement_support.engineer`).
fn taken(
  items items: List(HeldItem),
  life life: Life,
  from from: #(Int, Int),
  to to: #(Int, Int),
) -> Result(Taken, inventory.Refusal) {
  taken_by(
    wearer: equip_requirement_support.engineer(),
    items:,
    life:,
    from:,
    to:,
  )
}

fn taken_by(
  wearer wearer: Wearer,
  items items: List(HeldItem),
  life life: Life,
  from from: #(Int, Int),
  to to: #(Int, Int),
) -> Result(Taken, inventory.Refusal) {
  taken_with(wearer:, bag_slots: 0, items:, life:, from:, to:)
}

/// A move with the BagSlots value the client was sent.
fn taken_with(
  wearer wearer: Wearer,
  bag_slots bag_slots: Int,
  items items: List(HeldItem),
  life life: Life,
  from from: #(Int, Int),
  to to: #(Int, Int),
) -> Result(Taken, inventory.Refusal) {
  inventory.take(
    items: items,
    life: player_life.own(life:),
    tables: fixture_tables.shared(),
    wearer: wearer,
    allowed: bank_support.allowed(bag_slots:),
    bank: None,
    now_unix_ms: 0,
    asked: character_intent_support.inventory(
      message_id: item_move.message_id,
      body: move_body(from:, to:),
    ),
  )
}

/// The move the rule asks the store for, which it must have accepted.
fn accepted(
  items items: List(HeldItem),
  from from: #(Int, Int),
  to to: #(Int, Int),
) -> Moving {
  let assert Ok(Asks(moving:)) =
    taken(items:, life: player_life_support.alive(), from:, to:)
    as "the move passes every check, so the store is asked"
  moving
}

/// The 0x56A the effects write, decoded: its guid and code.
fn failed_with(effects: List(Effect)) -> List(#(Int, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Send(frame:) -> {
        assert frame.message_id == item_action_failed.message_id
          as "a refusal is written as 0x56A"
        let assert Ok(ItemActionFailed(unread_1: item_guid, code:)) =
          item_action_failed.decode(frame.body)
          as "0x56A decodes"
        Ok(#(item_guid, code))
      }
      Log(..) -> Error(Nil)
    }
  })
}

fn at(items items: List(HeldItem), guid guid: Int) -> #(Int, Int) {
  let assert Ok(item) = list.find(items, fn(item) { item.item_guid == guid })
    as "the item is held"
  #(item.location, item.bag_index)
}

pub fn a_move_to_an_empty_slot_is_saved_then_answered_with_its_new_place_test() -> Nil {
  use <- owned_test.run(10_000)
  // The spare chest piece to inventory slot 5, then the worn chest piece to
  // inventory slot 3 (an unequip).
  let items = held()
  let moving = accepted(items:, from: #(1, 0), to: #(1, 5))
  assert moving.guid == 8
  assert item_flags_support.moves_of(moving)
    == [
      ItemMove(
        item_guid: 8,
        from: ItemPlace(1, 0),
        to: ItemPlace(1, 5),
        flags_set: 0,
      ),
    ]
    as "one move, the item from where it is held to where the client asked"
  assert inventory.request(
      moving:,
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
    )
    == store.Items(MoveItems(
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
      moves: item_flags_support.moves_of(moving),
    ))
    as "the store is asked for the moves, fenced by the login's epoch"
  assert items == held() as "nothing is moved before the store has answered"
  let #(moved, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemsSaved,
      now_unix_ms: 0,
    )
  assert at(items: moved, guid: 8) == #(1, 5)
    as "opcode.0x111.guid: the item is at its new place with the guid it had"
  assert list.length(moved) == list.length(items)
  assert list.filter(moved, fn(item) { item.item_guid != 8 })
    == list.filter(items, fn(item) { item.item_guid != 8 })
    as "no other item changed"
  assert list.map(item_flags_support.sent(effects), fn(frame) {
      let assert Ok(message) = item_moved.decode(frame.body)
      #(frame.message_id, message)
    })
    == [#(0x0569, ItemMoved(item_guid: 8, place: 261))]
    as "opcode.0x569: the guid and the place, location 1 in bits 8 to 15 and slot 5 in bits 0 to 7"
  let unequipped = accepted(items:, from: #(0, 0), to: #(1, 3))
  let #(moved, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving: unequipped,
      answer: ItemsSaved,
      now_unix_ms: 0,
    )
  assert at(items: moved, guid: 1) == #(1, 3)
    as "an unequip is the same message: the chest piece is in inventory slot 3"
  assert list.map(item_flags_support.sent(effects), fn(frame) {
      let assert Ok(message) = item_moved.decode(frame.body)
      message
    })
    == [ItemMoved(item_guid: 1, place: 259)]
    as "opcode.0x569: inventory slot 3 is 1 * 256 + 3"
}

pub fn a_move_onto_an_item_swaps_the_two_test() -> Nil {
  use <- owned_test.run(10_000)
  // The worn chest piece (guid 1) onto inventory slot 0, which holds the spare
  // chest piece (guid 8): the spare is equipped and the worn one unequipped.
  let items = held()
  let moving = accepted(items:, from: #(0, 0), to: #(1, 0))
  assert item_flags_support.moves_of(moving)
    == [
      ItemMove(
        item_guid: 1,
        from: ItemPlace(0, 0),
        to: ItemPlace(1, 0),
        flags_set: 0,
      ),
      ItemMove(
        item_guid: 8,
        from: ItemPlace(1, 0),
        to: ItemPlace(0, 0),
        flags_set: 0,
      ),
    ]
    as "two moves, each item to the other's place, which the store applies together"
  let #(moved, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemsSaved,
      now_unix_ms: 0,
    )
  assert at(items: moved, guid: 1) == #(1, 0)
  assert at(items: moved, guid: 8) == #(0, 0)
    as "each item keeps its guid and takes the other's place"
  assert list.map(item_flags_support.sent(effects), fn(frame) {
      let assert Ok(message) = items_swapped.decode(frame.body)
      #(frame.message_id, message)
    })
    == [
      #(
        0x0568,
        ItemsSwapped(
          first_guid: 1,
          first_place: 256,
          second_guid: 8,
          second_place: 0,
        ),
      ),
    ]
    as "opcode.0x568: the moved item at the destination (1 * 256 + 0), then the other item at the source (0)"
}

pub fn a_move_the_client_would_refuse_is_refused_with_its_code_test() -> Nil {
  use <- owned_test.run(10_000)
  // The held items and a copy of the chest piece in the bank (guid 9), the one
  // place besides the bags and worn gear a move can start from.
  let items = list.append(held(), [bank_item()])
  // Each row: what it breaks, the life, the move and the code with the guid of
  // the item at the source (0 for none).
  let rows = [
    // 0x1403ad100's caller: a dead player or a ghost, Player_CantDoWhileDead.
    #("dead", player_life_support.dead(), #(1, 0), #(1, 5), 8, 57),
    #(
      "dead before a locked destination",
      player_life_support.dead(),
      #(1, 0),
      #(100, 0),
      8,
      57,
    ),
    // The destination locations 100 to 299 are locked: Item_Locked, checked
    // before the source is looked for.
    #("destination 100", player_life_support.alive(), #(1, 0), #(100, 0), 8, 32),
    #("destination 299", player_life_support.alive(), #(1, 0), #(299, 0), 8, 32),
    #(
      "a locked destination of no item",
      player_life_support.alive(),
      #(1, 40),
      #(150, 0),
      0,
      32,
    ),
    // No held item at the source: Params.
    #(
      "no item at the source",
      player_life_support.alive(),
      #(1, 7),
      #(1, 8),
      0,
      1,
    ),
    // 0x1403ad100: the same slot, a destination location of 300 or more, an
    // equipped bag index above 30 and an inventory index of 96 or more are
    // Params.
    #("the same slot", player_life_support.alive(), #(1, 0), #(1, 0), 8, 1),
    #(
      "destination location 300",
      player_life_support.alive(),
      #(1, 0),
      #(300, 0),
      8,
      1,
    ),
    #("equipped index 31", player_life_support.alive(), #(1, 0), #(0, 31), 8, 1),
    #(
      "inventory index 96",
      player_life_support.alive(),
      #(1, 0),
      #(1, 96),
      8,
      1,
    ),
    // 0x1403ad100 tests the inventory index after the combat and the closed
    // checks, so an index of 96 or more in combat or from the bank is 63 or 2.
    #("in combat, an unequip to index 96", fighting(), #(0, 0), #(1, 96), 1, 63),
    #(
      "the bank to index 96",
      player_life_support.alive(),
      #(2, 0),
      #(1, 96),
      9,
      2,
    ),
    // 0x1403aecd0: in combat a move with an equipped side is refused,
    // Player_CannotWhileInCombat.
    #("in combat, an unequip", fighting(), #(0, 0), #(1, 5), 1, 63),
    #("in combat, an equip", fighting(), #(1, 0), #(0, 0), 8, 63),
    // The bank, a bank bag slot (equipped 21 to 30) and location 10 are not
    // opened by the server: PlayerBusy.
    #("bank", player_life_support.alive(), #(1, 0), #(2, 0), 8, 2),
    #(
      "equipped bank bag slot 21",
      player_life_support.alive(),
      #(1, 0),
      #(0, 21),
      8,
      2,
    ),
    #(
      "equipped bank bag slot 30",
      player_life_support.alive(),
      #(1, 0),
      #(0, 30),
      8,
      2,
    ),
    #("location 10", player_life_support.alive(), #(1, 0), #(10, 0), 8, 2),
    // 0x1403b11b0: the inventory holds 16 slots with no bags worn:
    // Item_BagToSmall.
    #(
      "inventory index 16",
      player_life_support.alive(),
      #(1, 0),
      #(1, 16),
      8,
      37,
    ),
    // An item entering location 0 at a slot whose bit its equipped slot flags
    // lack, or at bag slot 17 to 20, is Item_NotValidforSlot; the other item of
    // a swap is checked too when the source is equipped.
    #(
      "a chest piece at the legs slot",
      player_life_support.alive(),
      #(1, 0),
      #(0, 1),
      8,
      31,
    ),
    #(
      "a chest piece at bag slot 17",
      player_life_support.alive(),
      #(1, 0),
      #(0, 17),
      8,
      31,
    ),
    #(
      "a chest piece at bag slot 20",
      player_life_support.alive(),
      #(1, 0),
      #(0, 20),
      8,
      31,
    ),
    #(
      "the legs swapped with a chest piece",
      player_life_support.alive(),
      #(0, 1),
      #(1, 0),
      2,
      31,
    ),
    // A location the server keeps no items at: Params (server choice).
    #("location 5", player_life_support.alive(), #(1, 0), #(5, 0), 8, 1),
    #("location 99", player_life_support.alive(), #(1, 0), #(99, 0), 8, 1),
  ]
  list.each(rows, fn(row) {
    let #(what, life, from, to, guid, code) = row
    let result = taken(items:, life:, from:, to:)
    let assert Ok(Refused(effects:)) = result
      as { what <> ": refused, so no ask is made" }
    assert failed_with(effects) == [#(guid, code)]
      as { what <> ": one 0x56A with the client's code" }
    assert list.length(effects) == 1
      as { what <> ": nothing else is written or logged" }
  })
  // The checks do not refuse what the client allows: a move in combat with no
  // equipped side, the worn chest piece's own slot and a bag slot the client
  // accepts.
  assert list.all(
    [
      taken(items:, life: fighting(), from: #(1, 0), to: #(1, 5)),
      taken(items:, life: player_life_support.alive(), from: #(1, 0), to: #(
        0,
        0,
      )),
      taken(items:, life: player_life_support.alive(), from: #(1, 0), to: #(
        1,
        15,
      )),
    ],
    is_ask,
  )
    as "a move that breaks no check asks the store"
}

/// The held items with one more in inventory slot 1: this Item2 row, guid 9.
fn with_spare(item2_id: Int) -> List(HeldItem) {
  list.append(held(), [
    HeldItem(
      item_guid: 9,
      item2_id: Item2Id(item2_id),
      location: 1,
      bag_index: 1,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    ),
  ])
}

pub fn gear_with_stats_is_equipped_into_its_slot_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client's Item2 row 8527 is a chest piece with a budget (itemBudgetId 3)
  // and a stat (itemStatId 6), of the same Item2Type (8) as the novice chest
  // piece (row 1229), so its slot is the chest, bag index 0; the gear of the
  // quests and the vendors is all of this kind. The rule must not read the
  // budget or stat as a reason to refuse the slot.
  //
  // The row requires class 24 (classes 4 and 5, masks of bit `class - 1`) and its
  // category 2's ItemProficiency is mask 4, which the Engineer's 66 lacks
  // (0x1403b4710): the wearer is a Medic (class 4) with that one proficiency.
  let items = with_spare(8527)
  let wearer =
    Wearer(
      ..equip_requirement_support.of_class(
        equip_requirement_support.engineer(),
        class_id: 4,
      ),
      item_proficiencies: 4,
    )
  let assert Ok(Asks(moving:)) =
    taken_by(
      wearer:,
      items:,
      life: player_life_support.alive(),
      from: #(1, 1),
      to: #(0, 0),
    )
    as "the move passes every check, so the store is asked"
  assert item_flags_support.moves_of(moving)
    == [
      ItemMove(
        item_guid: 9,
        from: ItemPlace(1, 1),
        to: ItemPlace(0, 0),
        flags_set: 0,
      ),
      ItemMove(
        item_guid: 1,
        from: ItemPlace(0, 0),
        to: ItemPlace(1, 1),
        flags_set: 0,
      ),
    ]
    as "the statted chest piece is worn in place of the novice one, which goes to the bag slot it left"
  let assert Ok(Refused(effects:)) =
    taken_by(
      wearer:,
      items:,
      life: player_life_support.alive(),
      from: #(1, 1),
      to: #(0, 1),
    )
    as "the chest piece is still refused at the legs slot, bag index 1"
  assert failed_with(effects) == [#(9, 31)]
}

pub fn a_held_item_with_no_item_row_ends_the_move_as_a_bug_test() -> Nil {
  use <- owned_test.run(10_000)
  // No row of Item2 has this id, so the client could not hold the item: the
  // server's state is broken, which no GenericError code describes (0x1403b11b0
  // gives Item_BadId 6 only for an id the client could not look up).
  let items = with_spare(99_999_999)
  let assert Error(NoItemRow(item2_id:)) =
    taken(items:, life: player_life_support.alive(), from: #(1, 1), to: #(0, 0))
    as "an item with no row ends the move, it is not refused as a wrong slot"
  assert item2_id == Item2Id(99_999_999)
    as "the refusal names the item that has no row"
  assert list.all(
    [
      taken(items:, life: player_life_support.alive(), from: #(1, 1), to: #(
        1,
        2,
      )),
    ],
    is_ask,
  )
    as "no row matters only for a slot that needs the item's equipped slot flags"
}

fn is_ask(result: Result(Taken, inventory.Refusal)) -> Bool {
  case result {
    Ok(Asks(..)) -> True
    Ok(Refused(..)) | Error(NoItemRow(..)) | Error(EquipCheckBroken(..)) ->
      False
  }
}

pub fn a_move_the_store_did_not_make_is_refused_db_failure_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = held()
  let moving = accepted(items:, from: #(1, 0), to: #(1, 5))
  let #(unmoved, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemsNotSaved,
      now_unix_ms: 0,
    )
  assert unmoved == items as "nothing was moved, so the items are as they were"
  assert failed_with(effects) == [#(8, 5)]
    as "GenericError 5 DbFailure, naming the item"
  let assert [Log(level: level, text: text), Send(..)] = effects
    as "a log line, then the refusal"
  assert level == step.LogWarning
    as "a later login, a stale place or no such character is an outside failure of the store, a warning"
  assert string.contains(text, "moved")
  let #(unmoved, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: SaveRefused(constraint: "character_item_one_per_slot"),
      now_unix_ms: 0,
    )
  assert unmoved == items as "a refused place leaves the items as they were"
  assert failed_with(effects) == [#(8, 5)]
  let assert [Log(level: level, text: text), Send(..)] = effects
    as "a log line, then the refusal"
  assert level == step.LogError
    as "no place the rule asks for breaks a constraint, so it is a bug of the server's"
  assert string.contains(text, "character_item_one_per_slot")
    as "the failed write names the constraint"
}

/// Item2 1039, a stackable item of the client's tables that holds 20.
fn stackable() -> Int {
  fixture_tables.root("Item2", 1039)
}

/// Item2 12049: a bag the client lets hold 6 with no stackable flag.
fn bag() -> Int {
  fixture_tables.root("Item2", 12_049)
}

/// Item2 80875: its flags hold 0x10000, so it cannot be deleted, and it stacks
/// to 1.
fn undeletable() -> Int {
  fixture_tables.root("Item2", 80_875)
}

/// An item of the inventory.
fn in_bag(
  guid guid: Int,
  item2_id item2_id: Int,
  index index: Int,
  count count: Int,
) -> HeldItem {
  HeldItem(
    item_guid: guid,
    item2_id: Item2Id(item2_id),
    location: 1,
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

fn body_of_delete(at at: #(Int, Int)) -> BitArray {
  let assert Ok(body) =
    item_delete.encode(
      ItemDelete(place: item_place.ItemPlace(location: at.0, bag_index: at.1)),
    )
    as "a place of 9 and 32 bits fits 0x149"
  body
}

fn split_taken(
  items items: List(HeldItem),
  life life: Life,
  guid guid: Int,
  to to: #(Int, Int),
  count count: Int,
) -> Result(Taken, inventory.Refusal) {
  inventory.take(
    items: items,
    life: player_life.own(life:),
    tables: fixture_tables.shared(),
    wearer: equip_requirement_support.engineer(),
    allowed: bank_support.allowed(bag_slots: 0),
    bank: None,
    now_unix_ms: 0,
    asked: character_intent_support.inventory(
      message_id: item_split.message_id,
      body: character_support.split_body(guid:, to:, count:),
    ),
  )
}

fn delete_taken(
  items items: List(HeldItem),
  at at: #(Int, Int),
) -> Result(Taken, inventory.Refusal) {
  inventory.take(
    items: items,
    life: player_life.own(life: player_life_support.alive()),
    tables: fixture_tables.shared(),
    wearer: equip_requirement_support.engineer(),
    allowed: bank_support.allowed(bag_slots: 0),
    bank: None,
    now_unix_ms: 0,
    asked: character_intent_support.inventory(
      message_id: item_delete.message_id,
      body: body_of_delete(at:),
    ),
  )
}

fn asked(result: Result(Taken, inventory.Refusal)) -> Moving {
  let assert Ok(Asks(moving:)) = result
    as "the change passes every check, so the store is asked"
  moving
}

/// The guid, count and reason of each 0x17F the effects write, in order.
fn counts_in(effects: List(Effect)) -> List(#(Int, Int, Int)) {
  list.map(item_flags_support.sent(effects), fn(frame) {
    assert frame.message_id == item_count_changed.message_id
      as "opcode.0x17f: only count changes are written"
    let assert Ok(ItemCountChanged(item_guid:, count:, reason:)) =
      item_count_changed.decode(frame.body)
    #(item_guid, count, reason)
  })
}

fn count_of(items items: List(HeldItem), guid guid: Int) -> Int {
  let assert Ok(item) = list.find(items, fn(item) { item.item_guid == guid })
    as "the item is held"
  item.stack_count
}

fn without(
  items items: List(HeldItem),
  guids guids: List(Int),
) -> List(HeldItem) {
  list.filter(items, fn(item) { !list.contains(guids, item.item_guid) })
}

pub fn a_split_onto_an_empty_slot_is_saved_then_answered_with_the_new_stack_test() -> Nil {
  use <- owned_test.run(10_000)
  // A stack of 10 of Item2 1039 in inventory slot 1; 3 of it go to slot 2.
  let stack = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 10)
  let items = list.append(held(), [stack])
  let moving =
    asked(split_taken(
      items:,
      life: player_life_support.alive(),
      guid: 20,
      to: #(1, 2),
      count: 3,
    ))
  assert moving.guid == 20 as "a refusal would name the stack the player split"
  assert moving.change
    == inventory.Split(source: stack, count: 3, to: ItemPlace(1, 2))
    as "3 of the stack to the empty slot"
  assert inventory.request(
      moving:,
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
    )
    == store.Items(SplitItem(
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
      source: stack,
      count: 3,
      to: ItemPlace(1, 2),
    ))
    as "the store is asked for the split, fenced by the login's epoch and the stack as held"
  let #(made, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemMade(item_guid: 77),
      now_unix_ms: 0,
    )
  assert count_of(items: made, guid: 20) == 7
    as "the source keeps what is left of it"
  assert list.find(made, fn(item) { item.item_guid == 77 })
    == Ok(in_bag(guid: 77, item2_id: stackable(), index: 2, count: 3))
    as "opcode.0x111.guid: the new stack is held with the guid the store made, the same Item2, the empty slot and the count"
  assert without(items: made, guids: [20, 77]) == without(items:, guids: [20])
    as "no other item changed"
  let frames = item_flags_support.sent(effects)
  assert list.map(frames, fn(frame) { frame.message_id }) == [0x017F, 0x0111]
    as "opcode.0x17f of the source then opcode.0x111 of the new stack"
  let assert [counted, added] = frames
  assert item_count_changed.decode(counted.body)
    == Ok(ItemCountChanged(item_guid: 20, count: 7, reason: 0))
    as "opcode.0x17f: the source's new count, reason 0 (StackSplit, which raises no loot notice, 0x1403b8060)"
  let assert Ok(item_added.ItemAdded(held_item:)) =
    item_added.decode(added.body)
  let shared = held_item.item
  assert #(
      shared.item_guid,
      shared.item_id,
      shared.location,
      shared.bag_index,
      shared.stack_count,
      held_item.reason,
    )
    == #(77, 1039, 1, 2, 3, 0)
    as "opcode.0x111: the new stack's guid, item, place and count, reason 0"
}

pub fn a_split_stack_holds_all_the_words_of_its_source_test() -> Nil {
  use <- owned_test.run(10_000)
  // The new stack is the same item as the source, so it holds the source's random stats,
  // charges, flags and moment; the store copies the same words from its own row.
  let words =
    store.ItemWords(
      random_stats: 6,
      charges: 4,
      item_flags: 2,
      expires_at_unix_ms: Some(48_000),
      refund: None,
    )
  let source =
    HeldItem(
      ..in_bag(guid: 20, item2_id: stackable(), index: 1, count: 10),
      words:,
    )
  let items = list.append(held(), [source])
  let moving =
    asked(split_taken(
      items:,
      life: player_life_support.alive(),
      guid: 20,
      to: #(1, 2),
      count: 3,
    ))
  let #(made, _) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemMade(item_guid: 77),
      now_unix_ms: 0,
    )
  let assert Ok(new_stack) = list.find(made, fn(item) { item.item_guid == 77 })
  assert new_stack.words == words
    as "the new stack holds the source's words, moment included"
  let assert Ok(left) = list.find(made, fn(item) { item.item_guid == 20 })
  assert left.words == words as "the source keeps its words"
}

pub fn a_merged_stack_runs_out_at_the_earlier_moment_of_the_two_test() -> Nil {
  use <- owned_test.run(10_000)
  // The target keeps the earlier moment of the two stacks, or the one there is; what is
  // left of the source keeps its own moment.
  // #(the target's moment, the source's moment, the target's moment after the merge, why)
  let rows = [
    #(Some(5000), Some(9000), Some(5000), "the target's is the earlier"),
    #(Some(9000), Some(5000), Some(5000), "the source's is the earlier"),
    #(None, Some(5000), Some(5000), "only the source has one"),
    #(Some(5000), None, Some(5000), "only the target has one"),
    #(None, None, None, "neither has one"),
  ]
  list.each(rows, fn(row) {
    let #(target_moment, source_moment, expected, why) = row
    let source =
      timed(
        in_bag(guid: 20, item2_id: stackable(), index: 1, count: 5),
        expires_at_unix_ms: source_moment,
      )
    let target =
      timed(
        in_bag(guid: 21, item2_id: stackable(), index: 2, count: 18),
        expires_at_unix_ms: target_moment,
      )
    let items = list.append(held(), [source, target])
    // 2 of the source's 5 fit under the stack limit of 20, so the source stays with 3.
    let moving = accepted(items:, from: #(1, 1), to: #(1, 2))
    let #(merged, _) =
      inventory.answered(
        tables: character_tables.shared(),
        items:,
        moving:,
        answer: ItemsSaved,
        now_unix_ms: 0,
      )
    let assert Ok(raised) = list.find(merged, fn(item) { item.item_guid == 21 })
    assert raised.words.expires_at_unix_ms == expected
      as {
        why <> ": the target runs out at the earlier of the moments present"
      }
    let assert Ok(left) = list.find(merged, fn(item) { item.item_guid == 20 })
    assert left.words.expires_at_unix_ms == source_moment
      as { why <> ": what is left of the source keeps its own moment" }
  })
}

fn timed(
  item: HeldItem,
  expires_at_unix_ms expires_at_unix_ms: Option(Int),
) -> HeldItem {
  HeldItem(..item, words: store.ItemWords(..item.words, expires_at_unix_ms:))
}

pub fn a_split_the_client_would_not_send_is_refused_with_its_code_test() -> Nil {
  use <- owned_test.run(10_000)
  let stack = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 10)
  let items = list.append(held(), [stack])
  // Each row: what it breaks, the guid, the destination, the count, and the
  // guid and code of the 0x56A.
  let rows = [
    // Check 1: no held item has the guid, so the guid is 0.
    #("no held item has the guid", 999, #(1, 2), 3, 0, 1),
    // Check 2: the count is 0, or the held count or more (10).
    #("count 0", 20, #(1, 2), 0, 20, 1),
    #("count equal to the stack", 20, #(1, 2), 10, 20, 1),
    #("count past the stack", 20, #(1, 2), 11, 20, 1),
    #("count 0 to the bank", 20, #(2, 0), 0, 20, 1),
    // Check 3: the bank, an equipped bank bag slot and location 10 are not
    // opened by the server.
    #("bank destination", 20, #(2, 0), 3, 20, 2),
    #("equipped bank bag slot 21", 20, #(0, 21), 3, 20, 2),
    #("location 10", 20, #(10, 0), 3, 20, 2),
    // Check 4: any other place that is not the inventory, or an index of 96 or
    // more.
    #("equipped destination", 20, #(0, 5), 3, 20, 1),
    #("location 300", 20, #(300, 0), 3, 20, 1),
    #("inventory index 96", 20, #(1, 96), 3, 20, 1),
    // Check 5: the inventory holds 16 slots with no bags worn.
    #("inventory index 16", 20, #(1, 16), 3, 20, 37),
    // Check 6: an item is held at the destination (the spare chest piece).
    #("an occupied slot", 20, #(1, 0), 3, 20, 1),
  ]
  list.each(rows, fn(row) {
    let #(what, guid, to, count, shown, code) = row
    let assert Ok(Refused(effects:)) =
      split_taken(items:, life: player_life_support.alive(), guid:, to:, count:)
      as { what <> ": refused, so no ask is made" }
    assert failed_with(effects) == [#(shown, code)]
      as { what <> ": one 0x56A with the code of the check" }
    assert list.length(effects) == 1
      as { what <> ": nothing else is written or logged" }
  })
  // The client's split path has no dead or combat check (opcode.0x17d), so a
  // player in either is asked for.
  let lives = [
    #("dead", player_life_support.dead()),
    #("in combat", fighting()),
  ]
  list.each(lives, fn(row) {
    let #(state, life) = row
    assert is_ask(split_taken(items:, life:, guid: 20, to: #(1, 2), count: 3))
      as { state <> ": a split in combat or dead is asked for" }
  })
}

pub fn a_move_onto_a_stack_of_the_same_item_merges_it_whole_test() -> Nil {
  use <- owned_test.run(10_000)
  // 3 of Item2 1039 in slot 1 dropped on 4 of it in slot 2: the limit is 20, so
  // all 3 fit.
  let source = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 3)
  let target = in_bag(guid: 21, item2_id: stackable(), index: 2, count: 4)
  let items = list.append(held(), [source, target])
  let moving = accepted(items:, from: #(1, 1), to: #(1, 2))
  assert moving.guid == 20 as "the item the player dragged"
  assert moving.change == inventory.Merged(source:, target:, count: 3)
    as "all 3 of the source go onto the target"
  assert inventory.request(
      moving:,
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
    )
    == store.Items(MergeItems(
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
      source:,
      target:,
      count: 3,
    ))
    as "the store is asked for the merge, fenced by the login's epoch and both stacks as held"
  let #(merged, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemsSaved,
      now_unix_ms: 0,
    )
  assert count_of(items: merged, guid: 21) == 7 as "the target holds the sum"
  assert list.find(merged, fn(item) { item.item_guid == 20 }) == Error(Nil)
    as "the source is gone"
  assert without(items: merged, guids: [21]) == without(items:, guids: [20, 21])
    as "no other item changed"
  let frames = item_flags_support.sent(effects)
  assert list.map(frames, fn(frame) { frame.message_id }) == [0x017F, 0x0148]
    as "opcode.0x17f of the target then opcode.0x148 of the source"
  let assert [counted, removed] = frames
  assert item_count_changed.decode(counted.body)
    == Ok(ItemCountChanged(item_guid: 21, count: 7, reason: 0))
    as "opcode.0x17f: the target's new count, reason 0, which also clears the move wait"
  assert item_removed.decode(removed.body)
    == Ok(ItemRemoved(item_guid: 20, reason: 0))
    as "opcode.0x148: the source is gone, reason 0"
}

pub fn a_merge_past_the_stack_limit_fills_the_target_and_keeps_the_rest_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 1039 holds 20 (maxStackCount): the target at 18 has room for 2 of the
  // source's 5.
  let source = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 5)
  let target = in_bag(guid: 21, item2_id: stackable(), index: 2, count: 18)
  let items = list.append(held(), [source, target])
  let moving = accepted(items:, from: #(1, 1), to: #(1, 2))
  assert moving.change == inventory.Merged(source:, target:, count: 2)
    as "only the 2 that fit move"
  let #(merged, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemsSaved,
      now_unix_ms: 0,
    )
  assert count_of(items: merged, guid: 21) == 20
    as "the target is full, at the Item2's maxStackCount"
  assert count_of(items: merged, guid: 20) == 3
    as "the source keeps the 3 that did not fit"
  assert list.length(merged) == list.length(items)
  assert counts_in(effects) == [#(21, 20, 0), #(20, 3, 0)]
    as "opcode.0x17f of the target at the limit then of the source at what is left, reason 0"
}

pub fn a_move_onto_a_full_stack_or_an_item_that_does_not_stack_swaps_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each row: what it is, the item in slot 1, the item in slot 2. A 0x182 of
  // slot 1 onto slot 2 is the swap for each.
  let rows = [
    #(
      "a full target",
      in_bag(guid: 20, item2_id: stackable(), index: 1, count: 5),
      in_bag(guid: 21, item2_id: stackable(), index: 2, count: 20),
    ),
    #(
      "a stack that holds only 1",
      in_bag(guid: 20, item2_id: undeletable(), index: 1, count: 1),
      in_bag(guid: 21, item2_id: undeletable(), index: 2, count: 1),
    ),
    #(
      "a bag of the same Item2 id",
      in_bag(guid: 20, item2_id: bag(), index: 1, count: 1),
      in_bag(guid: 21, item2_id: bag(), index: 2, count: 1),
    ),
    #(
      "a different Item2 id",
      in_bag(guid: 20, item2_id: stackable(), index: 1, count: 5),
      in_bag(guid: 21, item2_id: bag(), index: 2, count: 1),
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, first, second) = row
    let items = list.append(held(), [first, second])
    let moving = accepted(items:, from: #(1, 1), to: #(1, 2))
    assert item_flags_support.moves_of(moving)
      == [
        ItemMove(
          item_guid: 20,
          from: ItemPlace(1, 1),
          to: ItemPlace(1, 2),
          flags_set: 0,
        ),
        ItemMove(
          item_guid: 21,
          from: ItemPlace(1, 2),
          to: ItemPlace(1, 1),
          flags_set: 0,
        ),
      ]
      as { what <> ": the two items trade places" }
    let #(swapped, effects) =
      inventory.answered(
        tables: character_tables.shared(),
        items:,
        moving:,
        answer: ItemsSaved,
        now_unix_ms: 0,
      )
    assert at(items: swapped, guid: 20) == #(1, 2)
      as { what <> ": the first item stands at the second place" }
    assert at(items: swapped, guid: 21) == #(1, 1)
      as { what <> ": the second item stands at the first place" }
    assert count_of(items: swapped, guid: 20) == first.stack_count
      as { what <> ": no count changed" }
    assert list.map(item_flags_support.sent(effects), fn(frame) {
        frame.message_id
      })
      == [0x0568]
      as { what <> ": opcode.0x568, the swap's answer" }
  })
}

pub fn a_delete_is_saved_then_answered_with_the_destroy_reason_test() -> Nil {
  use <- owned_test.run(10_000)
  let stack = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 10)
  let items = list.append(held(), [stack])
  let moving = asked(delete_taken(items:, at: #(1, 1)))
  assert moving.guid == 20
  assert moving.change
    == inventory.Deleted(item: stack, by: inventory.RemovedByPlayer)
    as "the whole stack at the place"
  assert inventory.request(
      moving:,
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
    )
    == store.Items(
      store.DeleteItem(
        open_sets: [],
        account_id: AccountId(7),
        character_id: store.character_id(42),
        session_epoch: character_support.epoch(1),
        item: stack,
        learn: [],
        unlock: [],
      ),
    )
    as "the store is asked for the delete, fenced by the login's epoch and the item as held"
  let #(left, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemsSaved,
      now_unix_ms: 0,
    )
  assert left == held() as "the stack is gone and no other item changed"
  let assert [frame] = item_flags_support.sent(effects)
  assert frame.message_id == 0x0148
  assert item_removed.decode(frame.body)
    == Ok(ItemRemoved(item_guid: 20, reason: 21))
    as "opcode.0x148 with the reason 21, PlayerRequested"
  assert list.length(effects) == 1
}

pub fn a_delete_the_client_would_not_send_is_refused_with_its_code_test() -> Nil {
  use <- owned_test.run(10_000)
  let stack = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 10)
  let locked = in_bag(guid: 21, item2_id: undeletable(), index: 3, count: 1)
  let items = list.append(held(), [stack, locked])
  // Each row: what it breaks, the place, and the guid and code of the 0x56A.
  // The first four are places the client's sender (0x1403c1360) sends nothing
  // for, so the guid is 0.
  let rows = [
    #("location 300", #(300, 0), 0, 1),
    #("bag index 0xffffffff", #(1, 0xffffffff), 0, 1),
    #("equipped index 31", #(0, 31), 0, 1),
    #("an empty place", #(1, 50), 0, 1),
    // Item2 80875's flags hold 0x10000: Item_CannotBeDeleted.
    #("an Item2 whose flags hold 0x10000", #(1, 3), 21, 156),
  ]
  list.each(rows, fn(row) {
    let #(what, at, guid, code) = row
    let assert Ok(Refused(effects:)) = delete_taken(items:, at:)
      as { what <> ": refused, so no ask is made" }
    assert failed_with(effects) == [#(guid, code)]
      as { what <> ": one 0x56A with the code" }
    assert list.length(effects) == 1
      as { what <> ": nothing else is written or logged" }
  })
  // An item with no Item2 row is the server's broken state: the connection ends.
  let broken =
    list.append(held(), [
      in_bag(guid: 22, item2_id: 99_999_999, index: 4, count: 1),
    ])
  let assert Error(NoItemRow(item2_id:)) =
    delete_taken(items: broken, at: #(1, 4))
    as "no row for the item ends the connection, as the client's sender gives Item_BadId"
  assert item2_id == Item2Id(99_999_999)
}

pub fn a_split_merge_or_delete_the_store_did_not_save_is_refused_db_failure_test() -> Nil {
  use <- owned_test.run(10_000)
  let source = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 5)
  let target = in_bag(guid: 21, item2_id: stackable(), index: 2, count: 4)
  let items = list.append(held(), [source, target])
  // Each row: what the change does, the word its log line holds, the change.
  let changes = [
    #(
      "split",
      "split",
      asked(split_taken(
        items:,
        life: player_life_support.alive(),
        guid: 20,
        to: #(1, 3),
        count: 2,
      )),
    ),
    #("merge", "merged", accepted(items:, from: #(1, 1), to: #(1, 2))),
    #("delete", "deleted", asked(delete_taken(items:, at: #(1, 1)))),
  ]
  list.each(changes, fn(change) {
    let #(what, word, moving) = change
    let #(unchanged, effects) =
      inventory.answered(
        tables: character_tables.shared(),
        items:,
        moving:,
        answer: ItemsNotSaved,
        now_unix_ms: 0,
      )
    assert unchanged == items
      as { what <> ": nothing was saved, so the items are as they were" }
    assert failed_with(effects) == [#(20, 5)]
      as {
        what <> ": GenericError 5 DbFailure, naming the stack the player named"
      }
    let assert [Log(level:, text:), Send(..)] = effects
      as { what <> ": a log line, then the refusal" }
    assert level == step.LogWarning
      as {
        what
        <> ": a later login or a stale row is an outside failure, a warning"
      }
    assert string.contains(text, word)
      as { what <> ": the log line names " <> word }
    let #(unchanged, effects) =
      inventory.answered(
        tables: character_tables.shared(),
        items:,
        moving:,
        answer: SaveRefused(constraint: "character_item_one_per_slot"),
        now_unix_ms: 0,
      )
    assert unchanged == items
      as { what <> ": a refused change leaves the items as they were" }
    assert failed_with(effects) == [#(20, 5)]
      as {
        what <> ": the refusal of a change the store refused is the same 0x56A"
      }
    let assert [Log(level:, text:), Send(..)] = effects
      as { what <> ": a log line, then the refusal" }
    assert level == step.LogError
      as {
        what
        <> ": no change the rule asks for breaks a constraint, so it is a bug of the server's"
      }
    assert string.contains(text, "character_item_one_per_slot")
      as { what <> ": the failed write names the constraint" }
  })
}

/// The Engineer's worn items with one more in inventory slot 0: this Item2
/// row, guid 9. The spare chest piece of `held` is not there.
fn worn_with_slot_zero(item2_id: Int) -> List(HeldItem) {
  let assert [_, ..] as worn =
    list.filter(held(), fn(item) { item.location == 0 })
  list.append(worn, [
    HeldItem(
      item_guid: 9,
      item2_id: Item2Id(item2_id),
      location: 1,
      bag_index: 0,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    ),
  ])
}

pub fn an_item_that_is_not_slotted_is_refused_not_valid_for_slot_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client's Item2 row 80982 has its own equippedSlotFlags 0x1, but its
  // Item2Type, Item2Category and Item2Family flags hold no 0x400, so
  // CheckItemEquipSlot (0x1403b11b0) refuses every equipped location 0 slot for
  // it, the chest slot (bag index 0, bit 0x1) included: Item_NotValidforSlot,
  // 31. The server took the item's own flags alone and accepted the move.
  let items = worn_with_slot_zero(80_982)
  let assert Ok(Refused(effects:)) =
    taken(items:, life: player_life_support.alive(), from: #(1, 0), to: #(0, 0))
    as "the item is refused, so the store is not asked"
  assert failed_with(effects) == [#(9, 31)]
    as "one 0x56A with the guid of the item at the source and code 31"
  assert list.length(effects) == 1 as "nothing else is written or logged"
}

pub fn an_item_whose_type_has_no_slot_row_is_refused_not_valid_for_slot_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client's Item2 row 84594 is of Item2Type 537, whose itemSlotId is 0, and
  // ItemSlot has no row 0; its type, category and family flags hold no 0x400, so
  // CheckItemEquipSlot (0x1403b11b0) refuses it at every equipped location 0 slot
  // with Item_NotValidforSlot, 31, before it reads any slot flags. The server read
  // the missing ItemSlot row first and ended the connection.
  let items = worn_with_slot_zero(84_594)
  let assert Ok(Refused(effects:)) =
    taken(items:, life: player_life_support.alive(), from: #(1, 0), to: #(0, 0))
    as "the item is refused, not a broken state, and the store is not asked"
  assert failed_with(effects) == [#(9, 31)]
    as "one 0x56A with the guid of the item at the source and code 31"
  assert list.length(effects) == 1 as "nothing else is written or logged"
}

/// The log lines of the effects, each with its level.
fn logged(effects: List(Effect)) -> List(#(step.LogLevel, String)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Log(level:, text:) -> Ok(#(level, text))
      Send(..) -> Error(Nil)
    }
  })
}

pub fn gear_the_character_cannot_wear_is_refused_with_its_code_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each row: what it shows, the Item2 row put in inventory slot 1 (guid 9), the
  // equipped bag index it is moved to (its slot's bit in the ItemSlot of its
  // Item2Type: 12769 a primary weapon, bit 16; 1229 and 50770 a chest, bit 0;
  // 77689 a head, bit 2) and the code the client's CheckEquipRequirements
  // (0x1403b4710) gives the Engineer: 12769 is for class mask 64, 1229's
  // category needs proficiency 4, 50770 needs level 3 and 77689's prerequisite
  // is a loyalty. The codes are those of the first rows of
  // `equip_requirement_test.the_checks_run_in_the_clients_order_test`.
  let rows = [
    #("class", 12_769, 16, 40),
    #("proficiency", 1229, 0, 41),
    #("level", 50_770, 0, 42),
    #("a prerequisite the server does not read", 77_689, 2, 144),
  ]
  list.each(rows, fn(row) {
    let #(what, item2_id, bag_index, code) = row
    let result =
      taken(
        items: with_spare(item2_id),
        life: player_life_support.alive(),
        from: #(1, 1),
        to: #(0, bag_index),
      )
    let assert Ok(Refused(effects:)) = result
      as { what <> ": refused, so the store is not asked and the items stay" }
    assert failed_with(effects) == [#(9, code)]
      as {
        what
        <> ": one 0x56A with the guid of the item at the source and the code"
      }
    // Only the prerequisite the server cannot read is logged: the client would
    // decide it.
    case code {
      144 -> {
        let assert [#(level, text)] = logged(effects)
          as "the refusal is logged once"
        assert level == step.LogWarning
          as {
            what
            <> ": the prerequisite the server cannot read is logged as a warning"
          }
        assert string.contains(text, "PrerequisiteType 270")
          as {
            what
            <> ": the log names the condition type of prerequisite 39240, a loyalty"
          }
      }
      _ -> {
        assert list.length(effects) == 1
          as { what <> ": nothing else is written or logged" }
      }
    }
  })
}

/// The fixture's tables with one row of a table gone and no requirement checked,
/// which the server's own load would refuse: the tables an equip check meets only
/// when the load is wrong.
fn tables_without(table table: String, id id: Int) -> table_store.Tables {
  let assert Ok(rows) =
    fixture_tables.remove(rows: fixture_tables.rows(), table:, id:)
    as "the fixture holds the row"
  let assert Ok(tables) =
    fixture_tables.edited(
      rows:,
      entries: server_table.entries(),
      requirements: [],
      derivations: derivation.all(),
    )
    as "the tables load with no requirement checked"
  tables
}

pub fn a_prerequisite_row_the_tables_lack_ends_the_move_and_the_log_names_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // 77689 is worn at the head slot (bag index 2) and names prerequisite 39240; the
  // tables here lack that row, which the load refuses, so the move ends as the
  // server's own state broken. The description names the row that is missing, not
  // the item's own row, which the tables hold.
  let assert Error(refusal) =
    inventory.take(
      items: with_spare(77_689),
      life: player_life.own(life: player_life_support.alive()),
      tables: tables_without(table: "Prerequisite", id: 39_240),
      wearer: equip_requirement_support.engineer(),
      allowed: bank_support.allowed(bag_slots: 0),
      bank: None,
      now_unix_ms: 0,
      asked: character_intent_support.inventory(
        message_id: item_move.message_id,
        body: move_body(from: #(1, 1), to: #(0, 2)),
      ),
    )
    as "a prerequisite the tables lack ends the move, it is not refused with a code"
  let description = inventory.describe(refusal:)
  assert string.contains(description, "Item2 77689")
    as "the description names the item"
  assert string.contains(description, "the table Prerequisite has no row 39240")
    as "and the table and the row the check could not read"
}

pub fn a_swap_checks_the_other_item_against_the_source_slot_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x1403ad100 checks the item at the destination for the place the moved item
  // leaves. 1133 is a chest piece for class mask 4, and 1229 a chest piece
  // whose category needs proficiency 4, which the Engineer lacks: the unequip
  // of the Engineer's chest piece onto either is refused.
  let rows = [#("class", 1133, 40), #("proficiency", 1229, 41)]
  list.each(rows, fn(row) {
    let #(what, item2_id, code) = row
    let result =
      taken(
        items: worn_with_slot_zero(item2_id),
        life: player_life_support.alive(),
        from: #(0, 0),
        to: #(1, 0),
      )
    let assert Ok(Refused(effects:)) = result
      as { what <> ": refused, so the store is not asked and the items stay" }
    assert failed_with(effects) == [#(1, code)]
      as {
        what
        <> ": the guid of the worn chest piece, the item at the source, and the code"
      }
    assert list.length(effects) == 1
      as { what <> ": nothing else is written or logged" }
  })
}

/// The Engineer's worn items with a bag, 17814, worn at equipped slot 17 (guid
/// 20) and a second one in inventory slot 0 (guid 21).
fn with_two_bags() -> List(HeldItem) {
  let assert [_, ..] as worn =
    list.filter(held(), fn(item) { item.location == 0 })
  list.append(worn, [
    HeldItem(
      item_guid: 20,
      item2_id: Item2Id(17_814),
      location: 0,
      bag_index: 17,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    ),
    HeldItem(
      item_guid: 21,
      item2_id: Item2Id(17_814),
      location: 1,
      bag_index: 0,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    ),
  ])
}

pub fn a_second_unique_equipped_item_is_refused_unique_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 17814 has bindFlags 10, which holds bit 1, the unique-equipped bit
  // (Item2.bindFlags), and its slot flags 0x7FFE0000 are the bag slots 17 to 30.
  // 0x1403ad100: an item entering location 0 from outside is refused with
  // Item_Unique, 30, when an item of its Item2 is worn, before the slot fit
  // (bag slots 17 to 20 are closed, 31); a destination holding an item of the
  // same Item2 skips the unique test.
  let items = with_two_bags()
  let assert Ok(Refused(effects:)) =
    taken(items:, life: player_life_support.alive(), from: #(1, 0), to: #(0, 18))
    as "a second bag is refused"
  assert failed_with(effects) == [#(21, 30)]
  assert list.length(effects) == 1 as "nothing else is written or logged"
  let assert Ok(Refused(effects:)) =
    taken(items:, life: player_life_support.alive(), from: #(1, 0), to: #(0, 17))
    as "a bag onto its own copy is refused as a closed bag slot"
  assert failed_with(effects) == [#(21, 31)]
    as "the unique test is skipped for a destination of the same Item2, the slot fit follows"
}

pub fn gear_the_character_can_wear_is_equipped_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x1403b4710 passes: 50770 needs level 3, which the wearer has reached, and
  // 12918 has requiredLevel 36 with flags bit 0, which sets it to 1. Each takes
  // the place of the chest piece worn. 50770's bindFlags hold bind on equip, so the equip
  // binds it (`0x1403c17d0.equip_confirm`); 12918's hold bind on pickup, which binds nothing.
  let rows = [
    #(
      "level reached",
      50_770,
      Wearer(..equip_requirement_support.engineer(), level: 3),
      1,
    ),
    #(
      "flags bit 0 sets level 1",
      12_918,
      equip_requirement_support.engineer(),
      0,
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, item2_id, wearer, flags_set) = row
    let assert Ok(Asks(moving:)) =
      taken_by(
        wearer:,
        items: worn_with_slot_zero(item2_id),
        life: player_life_support.alive(),
        from: #(1, 0),
        to: #(0, 0),
      )
      as { what <> ": the move passes every check, so the store is asked" }
    assert item_flags_support.moves_of(moving)
      == [
        ItemMove(
          item_guid: 9,
          from: ItemPlace(1, 0),
          to: ItemPlace(0, 0),
          flags_set:,
        ),
        ItemMove(
          item_guid: 1,
          from: ItemPlace(0, 0),
          to: ItemPlace(1, 0),
          flags_set: 0,
        ),
      ]
      as {
        what <> ": worn in place of the chest piece, which takes the bag slot"
      }
  })
}

// ---- worn bags ----

/// A wearer of level 18, which Item2 5423 needs.
fn bagger() -> Wearer {
  Wearer(..equip_requirement_support.engineer(), level: 18)
}

/// A move with BagSlots 4, the value Hybrid tier 1 gives (`reward_property`).
fn bagged(
  items items: List(HeldItem),
  from from: #(Int, Int),
  to to: #(Int, Int),
) -> Result(Taken, inventory.Refusal) {
  taken_with(
    wearer: bagger(),
    bag_slots: 4,
    items:,
    life: player_life_support.alive(),
    from:,
    to:,
  )
}

/// The Engineer's seven worn items.
fn worn_set() -> List(HeldItem) {
  list.filter(held(), fn(item) { item.location == 0 })
}

/// A bag of the Item2 worn at an equipped slot.
fn worn_bag(
  guid guid: Int,
  item2_id item2_id: Int,
  slot slot: Int,
) -> HeldItem {
  HeldItem(
    item_guid: guid,
    item2_id: Item2Id(item2_id),
    location: 0,
    bag_index: slot,
    stack_count: 1,
    words: store.ItemWords(
      random_stats: 0,
      charges: 0,
      item_flags: 0,
      expires_at_unix_ms: None,
      refund: None,
    ),
  )
}

/// One item of Item2 1039 in each inventory index, guid 200 plus the index.
fn fillers(indexes indexes: List(Int)) -> List(HeldItem) {
  list.map(indexes, fn(index) {
    in_bag(guid: 200 + index, item2_id: stackable(), index:, count: 1)
  })
}

/// The inventory indexes from `first` to `last`.
fn indexes(first first: Int, to last: Int) -> List(Int) {
  int.range(from: last, to: first - 1, with: [], run: list.prepend)
}

fn size_of(items: List(HeldItem)) -> Int {
  let assert Ok(size) = inventory.size(items:, tables: fixture_tables.shared())
    as "every held item has its rows"
  size
}

/// The guid and code of the one 0x56A a refused move writes.
fn refusal(result: Result(Taken, inventory.Refusal)) -> List(#(Int, Int)) {
  let assert Ok(Refused(effects:)) = result
    as "the move is refused and answered with a 0x56A"
  assert list.length(effects) == 1 as "nothing else is written or logged"
  failed_with(effects)
}

/// The guid and place of each 0x569 the effects write; any other frame fails.
fn moved_places(effects: List(Effect)) -> List(#(Int, Int)) {
  list.map(item_flags_support.sent(effects), fn(frame) {
    assert frame.message_id == item_moved.message_id
      as "opcode.0x569: an item moved to an empty place"
    let assert Ok(ItemMoved(item_guid:, place:)) = item_moved.decode(frame.body)
    #(item_guid, place)
  })
}

/// The bag tests' expected values come from these places.
/// - `player.inventory_capacity` and 0x1403d2e10: the inventory holds 16 slots
///   and the size of each bag worn at equipped 17 to 20, a bag's size being the
///   Item2's maxStackCount (`Item2.bags`): 4753 holds 4, 5423 holds 8 and needs
///   level 18, 4763 is a proxy and so no bag (`0x1404445d0.proxy`).
/// - 0x1403aecd0: a bag worn at 17 to 20 that goes anywhere else is refused
///   with 35 Item_BagMustBeEmpty when its size less the size of the bag that
///   takes its place (0 for none) is above 0 and the empty slots among the usable
///   ones are no more than that, counted before the move.
/// - 0x1403ad100.reverse: a swap runs the same check for the item at the
///   destination going to the source place.
/// - 0x1403b11b0: location 0 at 17 + n is refused with 31 when n is at or past
///   BagSlots (the value 0x92C gave), and for an item whose slot flags lack the
///   slot's bit, so a non-bag and a proxy are refused at every bag slot.
/// - 0x1403aecd0.index and the server's rule: an inventory index at or past the
///   usable size is refused with 37.
/// - The server's choices, where the client's rule gives none: the items past a
///   shrunk inventory go to the lowest free slots in index order (a 0x569 each,
///   before the bag's answer), a bag dropped at or past the new size is refused
///   with 38 (CantPutBagInItself) and a worn bag cannot be deleted (1 Params),
///   as the client never sends it (0x1403c1360).
pub fn a_bag_worn_in_a_bag_slot_opens_its_slots_test() -> Nil {
  use <- owned_test.run(10_000)
  let big = fixture_tables.root("Item2", 5423)
  let small = fixture_tables.root("Item2", 4753)
  let items =
    list.append(held(), [
      in_bag(guid: 20, item2_id: big, index: 1, count: 1),
      in_bag(guid: 21, item2_id: small, index: 2, count: 1),
    ])
  assert size_of(items) == 16 as "no bag is worn"
  list.each([17, 18, 19, 20], fn(slot) {
    let moving = asked(bagged(items:, from: #(1, 2), to: #(0, slot)))
    assert item_flags_support.moves_of(moving)
      == [
        ItemMove(
          item_guid: 21,
          from: ItemPlace(1, 2),
          to: ItemPlace(0, slot),
          flags_set: 1,
        ),
      ]
      as {
        "bag slot "
        <> int.to_string(slot)
        <> ": a bag goes into each of the four bag slots, and 4753 binds on equip (bindFlags 16)"
      }
  })
  let moving = asked(bagged(items:, from: #(1, 1), to: #(0, 17)))
  assert item_flags_support.moves_of(moving)
    == [
      ItemMove(
        item_guid: 20,
        from: ItemPlace(1, 1),
        to: ItemPlace(0, 17),
        flags_set: 1,
      ),
    ]
  assert inventory.request(
      moving:,
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
    )
    == store.Items(MoveItems(
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
      moves: item_flags_support.moves_of(moving),
    ))
    as "the store is asked for the bag's move"
  let #(worn, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemsSaved,
      now_unix_ms: 0,
    )
  assert at(items: worn, guid: 20) == #(0, 17)
  assert item_flags_support.frame_ids(effects) == [0x0569, 0x0567]
    as "opcode.0x569 then the 0x567 of its bind on equip (bindFlags 16)"
  assert moved_places(list.take(effects, 1)) == [#(20, 17)]
    as "opcode.0x569: the bag at location 0, index 17"
  assert size_of(worn) == 24 as "16 and the 8 slots of Item2 5423"
  // The room the bag opened takes a move: slots 16 to 23 exist, 24 does not.
  assert is_ask(bagged(items: worn, from: #(1, 0), to: #(1, 23)))
  assert refusal(bagged(items: worn, from: #(1, 0), to: #(1, 24))) == [#(8, 37)]
    as "an index at the size is past the last slot"
  // A second bag adds its slots to the first's.
  let moving = asked(bagged(items: worn, from: #(1, 2), to: #(0, 18)))
  let #(both, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items: worn,
      moving:,
      answer: ItemsSaved,
      now_unix_ms: 0,
    )
  assert item_flags_support.frame_ids(effects) == [0x0569, 0x0567]
    as "opcode.0x569 then the 0x567 of its bind on equip (bindFlags 16)"
  assert moved_places(list.take(effects, 1)) == [#(21, 18)]
    as "opcode.0x569: the second bag at location 0, index 18"
  assert size_of(both) == 28 as "16, 8 and the 4 slots of Item2 4753"
  assert is_ask(bagged(items: both, from: #(1, 0), to: #(1, 27)))
  assert refusal(bagged(items: both, from: #(1, 0), to: #(1, 28))) == [#(8, 37)]
}

pub fn a_bag_slot_past_the_unlocked_count_is_refused_31_test() -> Nil {
  use <- owned_test.run(10_000)
  // 0x1403b11b0: equipped 17 + n with n at or past BagSlots is refused. The
  // client has 4 bag slots, so the count the rule is given is lowered to reach
  // the check.
  let small = fixture_tables.root("Item2", 4753)
  let items =
    list.append(held(), [in_bag(guid: 20, item2_id: small, index: 1, count: 1)])
  let with_slots = fn(slots, slot) {
    taken_with(
      wearer: bagger(),
      bag_slots: slots,
      items:,
      life: player_life_support.alive(),
      from: #(1, 1),
      to: #(0, slot),
    )
  }
  assert is_ask(with_slots(2, 18)) as "n = 1 is below BagSlots 2"
  assert refusal(with_slots(2, 19)) == [#(20, 31)] as "n = 2 is at BagSlots 2"
  assert refusal(with_slots(0, 17)) == [#(20, 31)]
    as "no 0x92C: BagSlots is 0, so no bag can be worn"
  assert is_ask(with_slots(4, 20)) as "n = 3 is below BagSlots 4"
}

pub fn only_a_bag_goes_in_a_bag_slot_test() -> Nil {
  use <- owned_test.run(10_000)
  let small = fixture_tables.root("Item2", 4753)
  let proxy = fixture_tables.root("Item2", 4763)
  let items =
    list.append(held(), [
      in_bag(guid: 20, item2_id: small, index: 1, count: 1),
      in_bag(guid: 21, item2_id: proxy, index: 2, count: 1),
      worn_bag(guid: 22, item2_id: small, slot: 17),
    ])
  assert is_ask(bagged(items:, from: #(1, 1), to: #(0, 18)))
    as "a bag goes into a free bag slot"
  assert refusal(bagged(items:, from: #(1, 0), to: #(0, 18))) == [#(8, 31)]
    as "a chest piece has no bag slot bit"
  assert refusal(bagged(items:, from: #(1, 2), to: #(0, 18))) == [#(21, 31)]
    as "0x1404445d0.proxy: a proxy has no slot flags, whatever its row says"
  assert refusal(bagged(items:, from: #(0, 17), to: #(0, 3))) == [#(22, 31)]
    as "a bag does not go into a gear slot"
  assert refusal(bagged(items:, from: #(1, 1), to: #(0, 21))) == [#(20, 2)]
    as "equipped 21 is a bank bag slot, and the bank is closed"
}

pub fn a_bag_whose_items_would_not_fit_is_refused_35_test() -> Nil {
  use <- owned_test.run(10_000)
  let big = fixture_tables.root("Item2", 5423)
  let small = fixture_tables.root("Item2", 4753)
  let bag_8 = worn_bag(guid: 20, item2_id: big, slot: 17)
  // Size 24 with the bag worn. Taking it off needs more than its 8 slots empty
  // among the 24: 16 held leave 8, 15 held leave 9.
  let off = fn(held_slots) {
    bagged(
      items: list.flatten([worn_set(), [bag_8], fillers(indexes: held_slots)]),
      from: #(0, 17),
      to: #(1, 15),
    )
  }
  assert refusal(off(list.append(indexes(first: 0, to: 14), [17])))
    == [#(20, 35)]
    as "8 empty slots are not more than the bag's 8"
  assert is_ask(off(indexes(first: 0, to: 14)))
    as "9 empty slots are more than 8"
  // A swap with a smaller bag: 8 less 4 is 4, counted for the bag that goes.
  let swapped = fn(held_slots) {
    bagged(
      items: list.flatten([
        worn_set(),
        [bag_8, in_bag(guid: 21, item2_id: small, index: 0, count: 1)],
        fillers(indexes: held_slots),
      ]),
      from: #(1, 0),
      to: #(0, 17),
    )
  }
  assert refusal(swapped(indexes(first: 1, to: 19))) == [#(21, 35)]
    as "0x1403ad100.reverse: 4 empty slots are not more than 4"
  assert is_ask(swapped(indexes(first: 1, to: 18)))
    as "5 empty slots are more than 4"
  // Between two bag slots nothing leaves the bags, so a full inventory does not
  // matter.
  assert is_ask(
    bagged(
      items: list.flatten([
        worn_set(),
        [bag_8],
        fillers(indexes: indexes(first: 0, to: 23)),
      ]),
      from: #(0, 17),
      to: #(0, 18),
    ),
  )
    as "a bag moved to another bag slot keeps its slots"
  // In combat the bag slots are as locked as every equipped slot.
  assert refusal(
      taken_with(
        wearer: bagger(),
        bag_slots: 4,
        items: list.append(worn_set(), [bag_8]),
        life: fighting(),
        from: #(0, 17),
        to: #(1, 15),
      ),
    )
    == [#(20, 63)]
}

pub fn items_past_a_shrunk_inventory_move_to_free_slots_test() -> Nil {
  use <- owned_test.run(10_000)
  let big = fixture_tables.root("Item2", 5423)
  // Size 24: items at 20, 21 and 23 are past the 16 slots left once the bag is
  // off. Slots 0, 1, 2, 4, 6 and 8 are held; 3 is where the bag goes.
  let items =
    list.flatten([
      worn_set(),
      [worn_bag(guid: 20, item2_id: big, slot: 17)],
      fillers(indexes: [0, 1, 2, 4, 6, 8, 20, 21, 23]),
    ])
  let moving = asked(bagged(items:, from: #(0, 17), to: #(1, 3)))
  assert item_flags_support.moves_of(moving)
    == [
      ItemMove(
        item_guid: 20,
        from: ItemPlace(0, 17),
        to: ItemPlace(1, 3),
        flags_set: 0,
      ),
      ItemMove(
        item_guid: 220,
        from: ItemPlace(1, 20),
        to: ItemPlace(1, 5),
        flags_set: 0,
      ),
      ItemMove(
        item_guid: 221,
        from: ItemPlace(1, 21),
        to: ItemPlace(1, 7),
        flags_set: 0,
      ),
      ItemMove(
        item_guid: 223,
        from: ItemPlace(1, 23),
        to: ItemPlace(1, 9),
        flags_set: 0,
      ),
    ]
    as "the bag, then each item past the new end, in index order, to the lowest free slot but the bag's own"
  let #(moved, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemsSaved,
      now_unix_ms: 0,
    )
  assert moved_places(effects)
    == [#(220, 261), #(221, 263), #(223, 265), #(20, 259)]
    as "opcode.0x569: each displaced item's new place, then the bag's, 1 * 256 + the index"
  assert at(items: moved, guid: 220) == #(1, 5)
  assert at(items: moved, guid: 221) == #(1, 7)
  assert at(items: moved, guid: 223) == #(1, 9)
  assert at(items: moved, guid: 20) == #(1, 3)
  assert size_of(moved) == 16
  assert list.length(moved) == list.length(items) as "no item is lost"
  let #(unchanged, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemsNotSaved,
      now_unix_ms: 0,
    )
  assert unchanged == items as "a save the store did not make leaves every item"
  assert failed_with(effects) == [#(20, 5)]
}

pub fn a_bag_dropped_into_its_own_slots_is_refused_38_test() -> Nil {
  use <- owned_test.run(10_000)
  let big = fixture_tables.root("Item2", 5423)
  let items =
    list.flatten([
      worn_set(),
      [worn_bag(guid: 20, item2_id: big, slot: 17)],
      fillers(indexes: indexes(first: 0, to: 14)),
    ])
  assert refusal(bagged(items:, from: #(0, 17), to: #(1, 20))) == [#(20, 38)]
    as "slot 20 is one of the slots the bag opens, and is gone once it is off"
  assert is_ask(bagged(items:, from: #(0, 17), to: #(1, 15)))
    as "slot 15 stays when the bag is off"
}

pub fn a_worn_bag_cannot_be_deleted_test() -> Nil {
  use <- owned_test.run(10_000)
  let big = fixture_tables.root("Item2", 5423)
  let items =
    list.append(worn_set(), [worn_bag(guid: 20, item2_id: big, slot: 17)])
  let assert Ok(Refused(effects:)) = delete_taken(items:, at: #(0, 17))
    as "a worn bag is refused"
  assert failed_with(effects) == [#(0, 1)]
    as "0x1403c1360: the client sends no delete of a worn bag, so it is Params with no guid, as for any place the client does not send"
  // A split onto the room the worn bag opened: slots 16 to 23 exist, 24 does
  // not.
  let stacked =
    list.append(items, [
      in_bag(guid: 22, item2_id: stackable(), index: 3, count: 10),
    ])
  let moving =
    asked(split_taken(
      items: stacked,
      life: player_life_support.alive(),
      guid: 22,
      to: #(1, 23),
      count: 3,
    ))
  assert moving.guid == 22
  let #(_, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items: stacked,
      moving:,
      answer: ItemMade(item_guid: 77),
      now_unix_ms: 0,
    )
  let assert [_, added] = item_flags_support.sent(effects)
    as "opcode.0x17f of the source then opcode.0x111 of the new stack"
  let assert Ok(item_added.ItemAdded(held_item:)) =
    item_added.decode(added.body)
  assert #(
      held_item.item.item_guid,
      held_item.item.location,
      held_item.item.bag_index,
    )
    == #(77, 1, 23)
    as "opcode.0x111: the new stack is at inventory index 23"
  assert refusal(split_taken(
      items: stacked,
      life: player_life_support.alive(),
      guid: 22,
      to: #(1, 24),
      count: 3,
    ))
    == [#(22, 37)]
    as "a split onto an index at the size is refused"
}

/// A split makes the new stack with the charges its source holds (`opcode.0x111.charges`: the
/// client refuses to use a charged item that holds none): a stack of Item2 14838 (maxCharges
/// 1) holding 1 splits into a stack holding 1, and a stack of 1039 (no charges) into one
/// holding 0.
pub fn a_split_stack_keeps_the_charges_of_its_source_test() -> Nil {
  use <- owned_test.run(10_000)
  let cases = [
    #("a stack of a row with 1 charge, holding 1", 14_838, 1),
    #("a stack of a row with no charges", 1039, 0),
  ]
  list.each(cases, fn(row) {
    let #(why, item2, charges) = row
    let bag = in_bag(guid: 20, item2_id: item2, index: 1, count: 10)
    let stack = HeldItem(..bag, words: store.ItemWords(..bag.words, charges:))
    let items = list.append(held(), [stack])
    let moving =
      asked(split_taken(
        items:,
        life: player_life_support.alive(),
        guid: 20,
        to: #(1, 2),
        count: 2,
      ))
    let #(made, _) =
      inventory.answered(
        tables: character_tables.shared(),
        items:,
        moving:,
        answer: ItemMade(item_guid: 77),
        now_unix_ms: 0,
      )
    let assert Ok(split) = list.find(made, fn(item) { item.item_guid == 77 })
      as "the new stack is held"
    assert split.words.charges == charges as why
  })
}

pub fn item_added_frames_carry_the_held_charges_test() -> Nil {
  use <- owned_test.run(10_000)
  // A split copies the source's charges (opcode.0x111.charges): the new stack's 0x111 holds
  // the 1 charge the source holds.
  let bag = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 10)
  let stack = HeldItem(..bag, words: store.ItemWords(..bag.words, charges: 1))
  let items = list.append(held(), [stack])
  let moving =
    asked(split_taken(
      items:,
      life: player_life_support.alive(),
      guid: 20,
      to: #(1, 2),
      count: 3,
    ))
  let #(_, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemMade(item_guid: 77),
      now_unix_ms: 0,
    )
  let assert [_, added] = item_flags_support.sent(effects)
  let assert Ok(item_added.ItemAdded(held_item:)) =
    item_added.decode(added.body)
  assert held_item.item.charges == 1
    as "the split's 0x111 carries the source's charges"
  // The frame builder writes the charges it is given.
  let charges_of = fn(charges) {
    let frame =
      item_frame.item_added_frame(
        rune_slots: 0,
        item_guid: 5,
        item_id: stackable(),
        location: 1,
        bag_index: 0,
        stack_count: 1,
        random_stats: 0,
        charges:,
        reason: 0,
        item_flags: 0,
        time_left_ms: 0,
        refund: None,
      )
    let assert Ok(item_added.ItemAdded(held_item:)) =
      item_added.decode(frame.body)
    held_item.item.charges
  }
  assert list.map([0, 1, 99, 9999], charges_of) == [0, 1, 99, 9999]
    as "opcode.0x111.charges: the 32-bit value is written as given"
}

/// The held items with the chest piece (guid 1, worn at bag index 0) holding the flags byte
/// `worn` (or gone, for an empty chest slot) and the spare chest piece (guid 8, inventory
/// slot 0) holding `spare`.
fn chest_scene(worn worn: Option(Int), spare spare: Int) -> List(HeldItem) {
  list.filter_map(held(), fn(item) {
    case item.item_guid, worn {
      1, None -> Error(Nil)
      1, Some(item_flags) ->
        Ok(HeldItem(..item, words: store.ItemWords(..item.words, item_flags:)))
      8, _ ->
        Ok(
          HeldItem(
            ..item,
            words: store.ItemWords(..item.words, item_flags: spare),
          ),
        )
      _, _ -> Ok(item)
    }
  })
}

/// The flags byte of each 0x567 the effects write, with the guid it names.
fn flags_changed_in(effects: List(Effect)) -> List(#(Int, Int)) {
  item_flags_support.flags_in(frames: item_flags_support.sent(effects))
}

/// A move binds what the client's own equip check asks to confirm: a bind-on-equip item that
/// is not soulbound and goes to a worn slot (`0x1403c17d0.equip_confirm`), the one that lands
/// in a worn slot in a swap too. The ask carries the bits to set, the store's answer writes
/// 0x567 with the whole byte after the move's own frame (`opcode.0x567`, `opcode.0x569`,
/// `opcode.0x568`), and the held items hold the byte.
pub fn an_equip_asks_the_move_with_the_flags_it_sets_test() -> Nil {
  use <- owned_test.run(30_000)
  let row = item_flags_support.chest()
  // What it shows, the row's bindFlags, the items, the move, the bits each move of the ask
  // sets, the message ids written, each 0x567 written (guid, byte), and the byte each item
  // holds after.
  let cases = [
    #(
      "unbound bind on equip, inventory to the empty worn slot",
      16,
      chest_scene(worn: None, spare: 0),
      #(#(1, 0), #(0, 0)),
      [1],
      [0x0569, 0x0567],
      [#(8, 1)],
      [#(8, 1)],
    ),
    #(
      "the same row bind on pickup",
      8,
      chest_scene(worn: None, spare: 0),
      #(#(1, 0), #(0, 0)),
      [0],
      [0x0569],
      [],
      [#(8, 0)],
    ),
    #(
      "the same row already soulbound",
      16,
      chest_scene(worn: None, spare: 1),
      #(#(1, 0), #(0, 0)),
      [0],
      [0x0569],
      [],
      [#(8, 1)],
    ),
    #(
      "soulbound worn to the inventory keeps the bit",
      16,
      chest_scene(worn: Some(1), spare: 0),
      #(#(0, 0), #(1, 5)),
      [0],
      [0x0569],
      [],
      [#(1, 1)],
    ),
    #(
      "unbound to another inventory slot",
      16,
      chest_scene(worn: None, spare: 0),
      #(#(1, 0), #(1, 5)),
      [0],
      [0x0569],
      [],
      [#(8, 0)],
    ),
    #(
      "unbound dragged onto an occupied worn slot: the incoming item binds, the displaced keeps its byte",
      16,
      chest_scene(worn: Some(1), spare: 0),
      #(#(1, 0), #(0, 0)),
      [1, 0],
      [0x0568, 0x0567],
      [#(8, 1)],
      [#(8, 1), #(1, 1)],
    ),
    #(
      "a soulbound worn item dragged onto an inventory slot holding an unbound one: that one binds",
      16,
      chest_scene(worn: Some(1), spare: 0),
      #(#(0, 0), #(1, 0)),
      [0, 1],
      [0x0568, 0x0567],
      [#(8, 1)],
      [#(8, 1), #(1, 1)],
    ),
  ]
  list.each(cases, fn(case_) {
    let #(
      why,
      bind_flags,
      items,
      move,
      flags_set,
      ids,
      flags_written,
      held_after,
    ) = case_
    use tables <- item_flags_support.with_bind_flags(
      item2_id: row,
      bind_flags:,
      flags: None,
    )
    let moving =
      item_flags_support.asking(items:, tables:, from: move.0, to: move.1)
    assert list.map(item_flags_support.moves_of(moving), fn(move) {
        move.flags_set
      })
      == flags_set
      as { why <> ": the bits the ask sets in each moved item" }
    let #(moved, effects) =
      inventory.answered(
        tables: character_tables.shared(),
        items:,
        moving:,
        answer: ItemsSaved,
        now_unix_ms: 0,
      )
    assert item_flags_support.frame_ids(effects) == ids
      as { why <> ": the move's own frame, then each 0x567" }
    assert flags_changed_in(effects) == flags_written
      as { why <> ": the guid and the whole byte of each 0x567" }
    assert list.map(held_after, fn(pair) {
        #(pair.0, item_flags_support.flags_of(items: moved, guid: pair.0))
      })
      == held_after
      as { why <> ": the byte each item holds once the store has saved" }
    let moved_guids =
      list.map(item_flags_support.moves_of(moving), fn(move) { move.item_guid })
    let others = fn(items: List(HeldItem)) {
      list.filter(items, fn(item) {
        !list.contains(moved_guids, item.item_guid)
      })
    }
    assert others(moved) == others(items)
      as { why <> ": no item the move leaves alone changed" }
  })
  // An equip the wearer's requirements refuse binds nothing and asks nothing: Item2 50770 is
  // a chest piece that binds on equip and needs level 3, the Engineer of the tests is
  // level 1 (code 42, as in `gear_the_character_cannot_wear_is_refused_with_its_code_test`).
  let items = with_spare(50_770)
  let assert Ok(Refused(effects:)) =
    item_flags_support.take(
      items:,
      tables: fixture_tables.shared(),
      from: #(1, 1),
      to: #(0, 0),
    )
    as "the equip is refused, so the store is not asked"
  assert failed_with(effects) == [#(9, 42)]
  assert flags_changed_in(effects) == [] as "a refused equip writes no 0x567"
}

/// 0x111 writes the flags byte it is given, whole (`opcode.0x111.shared_item_unnamed`), and
/// the ability bag's items hold none.
pub fn item_added_frames_carry_the_held_flags_test() -> Nil {
  use <- owned_test.run(10_000)
  let flags_of = fn(item_flags) {
    let frame =
      item_frame.item_added_frame(
        rune_slots: 0,
        item_guid: 5,
        item_id: stackable(),
        location: 1,
        bag_index: 0,
        stack_count: 1,
        random_stats: 0,
        charges: 0,
        item_flags:,
        reason: 0,
        time_left_ms: 0,
        refund: None,
      )
    let assert Ok(item_added.ItemAdded(held_item:)) =
      item_added.decode(frame.body)
    held_item.item.item_flags
  }
  assert list.map([0, 1, 9], flags_of) == [0, 1, 9]
    as "the byte is written as given"
  let ability =
    ability_book_frame.held_ability(
      character_number: 1,
      bag_index: 0,
      base: Spell4BaseId(1),
    )
  let assert Ok(item_added.ItemAdded(held_item:)) =
    item_added.decode(ability.body)
  assert held_item.item.item_flags == 0
    as "an ability at location 4 holds no flags"
}

/// A split makes the new stack with the flags byte its source holds, so a split never loses a
/// binding: the stack of Item2 1039 holding 0 splits into one holding 0, and one holding 1
/// (a state the data does not make, so the copy is proved here) into one holding 1; the new
/// stack's 0x111 carries the byte.
pub fn a_split_stack_keeps_the_flags_of_its_source_test() -> Nil {
  use <- owned_test.run(10_000)
  let cases = [
    #("a stack holding no flags", 0),
    #("a stack holding the soulbound bit", 1),
  ]
  list.each(cases, fn(case_) {
    let #(why, item_flags) = case_
    let bag = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 10)
    let stack =
      HeldItem(..bag, words: store.ItemWords(..bag.words, item_flags:))
    let items = list.append(held(), [stack])
    let moving =
      asked(split_taken(
        items:,
        life: player_life_support.alive(),
        guid: 20,
        to: #(1, 2),
        count: 2,
      ))
    let #(made, effects) =
      inventory.answered(
        tables: character_tables.shared(),
        items:,
        moving:,
        answer: ItemMade(item_guid: 77),
        now_unix_ms: 0,
      )
    let assert Ok(split) = list.find(made, fn(item) { item.item_guid == 77 })
      as "the new stack is held"
    assert split.words.item_flags == item_flags as why
    let assert [_, added] = item_flags_support.sent(effects)
    let assert Ok(item_added.ItemAdded(held_item:)) =
      item_added.decode(added.body)
    assert held_item.item.item_flags == item_flags
      as { why <> ": the new stack's 0x111" }
  })
}

pub fn item_added_frames_carry_the_time_left_test() -> Nil {
  use <- owned_test.run(10_000)
  // The held item's frame carries the milliseconds to its moment, at least 1 for an item that
  // runs out and 0 for one that does not (`opcode.0x111.time_left`), whatever its place; an
  // ability, which is never stored, carries 0.
  let now = 1_700_000_000_000
  // #(the item's moment, the time its 0x111 carries, why)
  let cases = [
    #(None, 0, "an item with no moment"),
    #(Some(now + 1), 1, "a moment 1 ms ahead"),
    #(Some(now), 1, "a moment that is now"),
    #(Some(now - 5000), 1, "a moment already past"),
    #(Some(now + 1_728_000_000), 1_728_000_000, "a moment 20 days ahead"),
  ]
  list.each(cases, fn(row) {
    let #(expires_at_unix_ms, expected, why) = row
    let bag = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 10)
    let item =
      HeldItem(..bag, words: store.ItemWords(..bag.words, expires_at_unix_ms:))
    let frame =
      item_frame.held_item_frame(
        tables: character_tables.shared(),
        item:,
        now_unix_ms: now,
        reason: 0,
      )
    let assert Ok(added) = item_added.decode(frame.body) as "the 0x111 decodes"
    assert added.held_item.item.time_left_ms == expected
      as {
        why
        <> ": opcode.0x111.time_left: the milliseconds to the moment, 0 for none, never 0 for a moment"
      }
    assert added.held_item.item.item_guid == 20
      && added.held_item.item.stack_count == 10
      as { why <> ": the item's other words are as before" }
  })
  let ability =
    ability_book_frame.held_ability(
      character_number: 42,
      bag_index: 0,
      base: Spell4BaseId(1),
    )
  let assert Ok(added) = item_added.decode(ability.body)
    as "the ability's 0x111 decodes"
  assert added.held_item.item.time_left_ms == 0 as "an ability never runs out"
}

pub fn a_delete_names_its_reason_test() -> Nil {
  use <- owned_test.run(10_000)
  let stack = in_bag(guid: 20, item2_id: stackable(), index: 1, count: 10)
  let items = list.append(held(), [stack])
  let player_deletes = asked(delete_taken(items:, at: #(1, 1)))
  let expiry_deletes = inventory.expiring(items:, item: stack)
  assert expiry_deletes.change
    == inventory.Deleted(item: stack, by: inventory.RemovedByExpiry)
    as "the removal of an item that ran out deletes the whole stack"
  // #(who deletes, the store's answer, the ids of the frames, the reason of a 0x148, why)
  let cases = [
    #(
      player_deletes,
      ItemsSaved,
      [0x0148],
      Some(21),
      "the player's own delete is answered with the reason 21, PlayerRequested",
    ),
    #(
      expiry_deletes,
      ItemsSaved,
      [0x0148],
      Some(26),
      "an item that ran out is removed with the reason 26, Expired (opcode.0x148.expired)",
    ),
    #(
      player_deletes,
      ItemsNotSaved,
      [0x056A],
      None,
      "a delete the store did not save is the player's refused action: 0x56A",
    ),
    #(
      expiry_deletes,
      ItemsNotSaved,
      [],
      None,
      "a removal the store did not save is no action of the player's: no 0x56A",
    ),
    #(
      expiry_deletes,
      SaveRefused(constraint: "character_item_one_per_slot"),
      [],
      None,
      "a removal the store refused tells the client nothing either",
    ),
  ]
  list.each(cases, fn(row) {
    let #(moving, answer, ids, reason, why) = row
    let #(left, effects) =
      inventory.answered(
        tables: character_tables.shared(),
        items:,
        moving:,
        answer:,
        now_unix_ms: 0,
      )
    let frames = item_flags_support.sent(effects)
    assert list.map(frames, fn(frame) { frame.message_id }) == ids as why
    assert case reason {
      Some(reason) -> {
        let assert [frame] = frames
        item_removed.decode(frame.body)
        == Ok(ItemRemoved(item_guid: 20, reason:))
      }
      None -> True
    }
      as why
    assert { left == items } == { answer != ItemsSaved }
      as { why <> ": the items are as they were unless the delete is saved" }
  })
}

// The refund of a stack bought from a vendor rides in its words
// (`opcode.0x111.shared_item_fields`: one window and one price for the whole stack), so a
// stack that is split, merged or swapped must keep it true.

/// A refund of 5 credits for each item that ends at `until`.
fn refund_until(until until: Int) -> store.Refund {
  store.Refund(until_unix_ms: until, unit_price: 5, currency_type_id: 1)
}

fn refunding(item: HeldItem, refund refund: Option(store.Refund)) -> HeldItem {
  HeldItem(..item, words: store.ItemWords(..item.words, refund:))
}

/// The rule's answer to a move at the time given.
fn taken_at(
  items items: List(HeldItem),
  from from: #(Int, Int),
  to to: #(Int, Int),
  now_unix_ms now_unix_ms: Int,
) -> Result(Taken, inventory.Refusal) {
  item_flags_support.take_at(
    items:,
    tables: fixture_tables.shared(),
    from:,
    to:,
    now_unix_ms:,
  )
}

pub fn a_split_copies_the_refund_to_both_stacks_test() -> Nil {
  use <- owned_test.run(10_000)
  // The cost on the 0x111 is for one item (`opcode.0x111.shared_item_fields`), so the part
  // split off is refundable on the stack's own window and the rest keeps it.
  let refund = Some(refund_until(until: 9000))
  let source =
    refunding(
      in_bag(guid: 20, item2_id: stackable(), index: 1, count: 10),
      refund:,
    )
  let items = list.append(held(), [source])
  let moving =
    asked(split_taken(
      items:,
      life: player_life_support.alive(),
      guid: 20,
      to: #(1, 2),
      count: 3,
    ))
  let #(made, effects) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemMade(item_guid: 77),
      now_unix_ms: 1000,
    )
  let assert Ok(new_stack) = list.find(made, fn(item) { item.item_guid == 77 })
  assert new_stack.words.refund == refund
    as "the new stack holds the source's refund"
  let assert Ok(left) = list.find(made, fn(item) { item.item_guid == 20 })
  assert left.words.refund == refund as "the source keeps its refund"
  let assert Ok(added) =
    list.find(item_flags_support.sent(effects), fn(frame) {
      frame.message_id == item_added.message_id
    })
    as "the new stack is announced with a 0x111"
  let assert Ok(record) = item_added.decode(added.body)
  assert record.held_item.item.refund_window_ms == 8000
    as "the new stack's 0x111 carries the 8 s left of the window, from 1 s to 9 s"
}

pub fn a_merge_of_equal_open_refunds_keeps_the_refund_test() -> Nil {
  use <- owned_test.run(10_000)
  // Two stacks with the same refund, window and price, merge as any two stacks do, and the
  // target keeps the refund, which is true of every item on it.
  let refund = Some(refund_until(until: 9000))
  let source =
    refunding(
      in_bag(guid: 20, item2_id: stackable(), index: 1, count: 3),
      refund:,
    )
  let target =
    refunding(
      in_bag(guid: 21, item2_id: stackable(), index: 2, count: 4),
      refund:,
    )
  let items = list.append(held(), [source, target])
  let assert Ok(Asks(moving:)) =
    taken_at(items:, from: #(1, 1), to: #(1, 2), now_unix_ms: 1000)
    as "equal open refunds merge"
  assert moving.change == inventory.Merged(source:, target:, count: 3)
  let #(merged, _) =
    inventory.answered(
      tables: character_tables.shared(),
      items:,
      moving:,
      answer: ItemsSaved,
      now_unix_ms: 1000,
    )
  let assert Ok(raised) = list.find(merged, fn(item) { item.item_guid == 21 })
  assert raised.stack_count == 7
  assert raised.words.refund == refund as "the merged stack keeps the refund"
}

pub fn a_merge_of_unequal_refunds_swaps_instead_of_merging_test() -> Nil {
  use <- owned_test.run(10_000)
  // One stack has one window and price for every item on it, so two stacks whose refunds
  // differ while either is open do not merge: the move swaps them (Jim's answer,
  // 2026-12-13). A refund that has ended is nothing to keep, so it merges. The time is 1 s.
  let open = Some(refund_until(until: 9000))
  let later = Some(refund_until(until: 9500))
  let dearer =
    Some(store.Refund(until_unix_ms: 9000, unit_price: 6, currency_type_id: 1))
  let ended = Some(refund_until(until: 1000))
  // #(why, the source's refund, the target's refund, whether the stacks merge)
  let rows = [
    #("open against none", open, None, False),
    #("none against open", None, open, False),
    #("open against another deadline", open, later, False),
    #("open against another price", open, dearer, False),
    #("ended against none", ended, None, True),
    #("none against ended", None, ended, True),
    #(
      "ended against another ended",
      ended,
      Some(refund_until(until: 500)),
      True,
    ),
    #("none against none", None, None, True),
  ]
  list.each(rows, fn(row) {
    let #(why, source_refund, target_refund, merges) = row
    let source =
      refunding(
        in_bag(guid: 20, item2_id: stackable(), index: 1, count: 3),
        refund: source_refund,
      )
    let target =
      refunding(
        in_bag(guid: 21, item2_id: stackable(), index: 2, count: 4),
        refund: target_refund,
      )
    let items = list.append(held(), [source, target])
    let assert Ok(Asks(moving:)) =
      taken_at(items:, from: #(1, 1), to: #(1, 2), now_unix_ms: 1000)
      as { why <> ": the move is accepted" }
    case merges {
      True -> {
        assert moving.change == inventory.Merged(source:, target:, count: 3)
          as { why <> ": the stacks merge" }
        let #(merged, _) =
          inventory.answered(
            tables: character_tables.shared(),
            items:,
            moving:,
            answer: ItemsSaved,
            now_unix_ms: 1000,
          )
        let assert Ok(raised) =
          list.find(merged, fn(item) { item.item_guid == 21 })
        assert raised.words.refund == None
          as { why <> ": a refund is kept only when both stacks carry it" }
      }
      False -> {
        assert item_flags_support.moves_of(moving)
          == [
            ItemMove(
              item_guid: 20,
              from: ItemPlace(1, 1),
              to: ItemPlace(1, 2),
              flags_set: 0,
            ),
            ItemMove(
              item_guid: 21,
              from: ItemPlace(1, 2),
              to: ItemPlace(1, 1),
              flags_set: 0,
            ),
          ]
          as { why <> ": the two stacks trade places and keep their words" }
        let #(swapped, _) =
          inventory.answered(
            tables: character_tables.shared(),
            items:,
            moving:,
            answer: ItemsSaved,
            now_unix_ms: 1000,
          )
        assert count_of(items: swapped, guid: 20) == 3
        assert count_of(items: swapped, guid: 21) == 4
          as { why <> ": no count changed" }
      }
    }
  })
}

/// A stack taken from the account inventory is soulbound (item flags bit 0): it and an unbound
/// stack of the same Item2 stay two stacks, dragged either way, and each keeps its binding.
pub fn a_bound_and_an_unbound_stack_never_merge_test() -> Nil {
  use <- owned_test.run(60_000)
  let unbound = in_bag(guid: 1, item2_id: stackable(), index: 0, count: 3)
  let loose = in_bag(guid: 2, item2_id: stackable(), index: 1, count: 4)
  let bound =
    HeldItem(..loose, words: store.ItemWords(..loose.words, item_flags: 1))
  list.each([#(#(1, 0), #(1, 1)), #(#(1, 1), #(1, 0))], fn(drag) {
    let #(from, to) = drag
    // Two unbound stacks merge; a bound one takes the other's slot instead.
    let merged = accepted(items: [unbound, loose], from:, to:)
    let assert inventory.Merged(..) = merged.change
    let kept = accepted(items: [unbound, bound], from:, to:)
    let assert inventory.Moved(..) = kept.change
  })
}
