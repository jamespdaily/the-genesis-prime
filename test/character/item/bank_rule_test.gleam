//// The bank and the realm bank in the item rule (`genesis_prime/character/item/inventory`):
//// what a 0x00B6, a 0x0182, a 0x017D and a refusal make of the held items. Expected
//// values come from these places.
//// - `opcode.0xb6`: the guid and one bit; 1 moves the item from the bags into the open
////   bank, 0 moves a bank or realm bank item back to the bags, and the server picks the
////   slot: a stack of the same Item2 with room, else the first free slot.
//// - 0x1403ad100: PlayerBusy (2) when either side of a move is the bank, a bank bag's
////   slot (equipped 21 to 30) or the realm bank and its window is not open.
//// - 0x1403b11b0: 31 for bag slot 21+n when n is at or past BankSlots (property 13).
//// - 0x1403aecd0: 35 for a bag taken out while the slots it opens are needed, 37 past
////   the usable size. Its test lets an index equal to the size through, which the server
////   refuses.
//// - `player.realm_bank_capacity`: 20 realm bank slots with the unlock.
//// - 0x14056a2b0 (`CanGiveItemTo`) and `0x1403aecd0.realm_bank`: what the realm bank
////   takes, each refusal 32 (Item_Locked).
//// - The Item2 rows are the client's own, roots of the fixture: 91747 is a shield,
////   1039 stacks to 20, 12049 is a bag that holds 6, 3908 has a TradeskillMaterial row
////   and 49969 is account-bound (flags 0x40000).

import character/item/equip_requirement_support
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_out
import genesis_prime/character/character_rule
import genesis_prime/character/item/bank
import genesis_prime/character/item/inventory.{
  type Asked, type Refusal, type Taken, Asks, BankMoveRequested, Merged,
  MoveRequested, Moved, Refused, Send, Split, SplitRequested,
}
import genesis_prime/character/message as character_message
import genesis_prime/connection/intent
import genesis_prime/data/message/bag_item_to_bank.{BagItemToBank}
import genesis_prime/data/message/item_move.{ItemMove}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_split.{ItemSplit}
import genesis_prime/platform/store/store.{type HeldItem, HeldItem, ItemWords}
import genesis_prime/shared/item/reward_property.{type ItemAllowances}
import genesis_prime/unit/life/player_life
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import support/bank_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import support/game_connection_support
import support/trainer_support as trainers
import support/worn_item_support
import tools/owned_test
import unit/life/player_life_support

/// Creature2 18838, a banker.
const banker = 18_838

/// Creature2 75889, a realm banker.
const realm_banker = 75_889

const bags = 1

const banked = 2

const realm = 10

const shield = 91_747

const stacking = 1039

const bag = 12_049

const material = 3908

const account_bound = 49_969

/// Item2 1139 binds on equip (bindFlags 16), so it may be given away while its own flag is clear;
/// the shield binds on pickup, which the realm bank refuses (`0x14056a3f0`).
const tradable = 1139

fn item(
  item2_id item2_id: Int,
  guid guid: Int,
  at at: #(Int, Int),
) -> HeldItem {
  worn_item_support.held(
    item2_id:,
    item_guid: guid,
    location: at.0,
    bag_index: at.1,
  )
}

fn stack(guid guid: Int, at at: #(Int, Int), count count: Int) -> HeldItem {
  HeldItem(..item(item2_id: stacking, guid:, at:), stack_count: count)
}

fn flagged(held: HeldItem, item_flags: Int) -> HeldItem {
  HeldItem(..held, words: ItemWords(..held.words, item_flags:))
}

/// `count` shields with the guids from 100, at the first slots of the location.
fn filled(location location: Int, count count: Int) -> List(HeldItem) {
  int.range(from: 0, to: count, with: [], run: fn(held, index) {
    [item(item2_id: shield, guid: 100 + index, at: #(location, index)), ..held]
  })
}

fn take(
  items items: List(HeldItem),
  allowed allowed: ItemAllowances,
  open open: Option(bank.Kind),
  asked asked: Asked,
) -> Result(Taken, Refusal) {
  inventory.take(
    items:,
    life: player_life.own(life: player_life_support.alive()),
    tables: fixture_tables.shared(),
    wearer: equip_requirement_support.engineer(),
    allowed:,
    bank: open,
    now_unix_ms: 0,
    asked:,
  )
}

/// A move with the values the server sends and no bag worn.
fn with_open(
  items: List(HeldItem),
  open: Option(bank.Kind),
  asked: Asked,
) -> Result(Taken, Refusal) {
  take(items:, allowed: bank_support.allowed(bag_slots: 0), open:, asked:)
}

fn clicked(guid: Int, into_bank into_bank: Int) -> Asked {
  BankMoveRequested(request: BagItemToBank(item_guid: guid, into_bank:))
}

fn dragged(from: #(Int, Int), to: #(Int, Int)) -> Asked {
  MoveRequested(request: ItemMove(
    from: ItemPlace(location: from.0, bag_index: from.1),
    to: ItemPlace(location: to.0, bag_index: to.1),
  ))
}

fn refused(guid: Int, code: Int) -> Result(Taken, Refusal) {
  Ok(Refused(effects: [Send(frame: inventory.failed(guid:, code:))]))
}

/// The guid and new place of each move of an accepted change.
fn moves(taken: Result(Taken, Refusal)) -> List(#(Int, Int, Int)) {
  let assert Ok(Asks(moving:)) = taken as "the move passes every check"
  let assert Moved(moves:, ..) = moving.change as "it is saved as moves"
  list.map(moves, fn(move) {
    #(move.item_guid, move.to.location, move.to.bag_index)
  })
}

/// A death's wear is in the character's items before any place save has written it, and a mail, a
/// trade and a bank read the item's row, so the move that takes an item out of the worn slots
/// writes the loss with it. A death wears only worn items, so no item in the bags is behind.
pub fn a_move_carries_the_loss_the_character_holds_wherever_the_item_goes_test() -> Nil {
  use <- owned_test.run(10_000)
  let worn_down = fn(guid, at, lost) {
    let held = item(item2_id: tradable, guid:, at:)
    HeldItem(..held, words: ItemWords(..held.words, durability_lost: lost))
  }
  let own_bank = Some(bank.CharacterBank)
  let from_worn = [worn_down(1, #(0, 0), 4)]
  let from_bag = [worn_down(1, #(bags, 0), 4)]
  [
    #("to the bags", from_worn, None, dragged(#(0, 0), #(bags, 3)), [#(1, 4)]),
    #(
      "from the worn slots to the bank",
      from_worn,
      own_bank,
      dragged(#(0, 0), #(banked, 0)),
      [#(1, 4)],
    ),
    #("a click to the bank", from_bag, own_bank, clicked(1, into_bank: 1), [
      #(1, 4),
    ]),
    #(
      "a click to the realm bank",
      from_bag,
      Some(bank.RealmBank),
      clicked(1, into_bank: 1),
      [#(1, 4)],
    ),
    #(
      "two items that trade places",
      [worn_down(1, #(bags, 0), 4), worn_down(2, #(bags, 1), 7)],
      None,
      dragged(#(bags, 0), #(bags, 1)),
      [#(1, 4), #(2, 7)],
    ),
  ]
  |> list.each(fn(row) {
    let #(why, items, open, asked, losses) = row
    let assert Ok(Asks(moving:)) = with_open(items, open, asked)
      as { why <> ": the move passes every check" }
    let assert Moved(moves:, ..) = moving.change
      as { why <> ": it is saved as moves" }
    assert list.map(moves, fn(move) { #(move.item_guid, move.durability_lost) })
      == losses
      as why
  })
}

pub fn bag_item_to_bank_moves_the_item_to_the_first_free_bank_slot_test() -> Nil {
  use <- owned_test.run(10_000)
  let open = Some(bank.CharacterBank)
  let items = [
    item(item2_id: tradable, guid: 1, at: #(bags, 3)),
    item(item2_id: shield, guid: 2, at: #(banked, 0)),
    item(item2_id: shield, guid: 3, at: #(banked, 2)),
  ]
  assert moves(with_open(items, open, clicked(1, into_bank: 1)))
    == [#(1, banked, 1)]

  // A stack of the same Item2 with room takes the stack before a free slot.
  let source = stack(guid: 1, at: #(bags, 3), count: 4)
  let target = stack(guid: 2, at: #(banked, 5), count: 5)
  let assert Ok(Asks(moving:)) =
    with_open([source, target], open, clicked(1, into_bank: 1))
    as "the stacks join"
  assert moving.change == Merged(source:, target:, count: 4)

  // With the realm bank open the same message goes there.
  assert moves(with_open(items, Some(bank.RealmBank), clicked(1, into_bank: 1)))
    == [#(1, realm, 0)]
}

pub fn a_bank_item_with_bit_0_returns_to_the_bag_test() -> Nil {
  use <- owned_test.run(10_000)
  let worn_in_bags = item(item2_id: shield, guid: 2, at: #(bags, 0))
  let in_bank = [
    item(item2_id: shield, guid: 1, at: #(banked, 4)),
    worn_in_bags,
  ]
  assert moves(with_open(
      in_bank,
      Some(bank.CharacterBank),
      clicked(1, into_bank: 0),
    ))
    == [#(1, bags, 1)]

  let in_realm = [
    item(item2_id: shield, guid: 1, at: #(realm, 2)),
    worn_in_bags,
  ]
  assert moves(with_open(
      in_realm,
      Some(bank.RealmBank),
      clicked(1, into_bank: 0),
    ))
    == [#(1, bags, 1)]
}

pub fn move_to_the_bank_without_an_open_window_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [item(item2_id: shield, guid: 1, at: #(bags, 0))]
  assert with_open(items, None, clicked(1, into_bank: 1))
    == refused(1, inventory.player_busy)
  assert with_open(items, None, dragged(#(bags, 0), #(banked, 0)))
    == refused(1, inventory.player_busy)
  // The same drag with the bank open is taken.
  assert moves(with_open(
      items,
      Some(bank.CharacterBank),
      dragged(#(bags, 0), #(banked, 0)),
    ))
    == [#(1, banked, 0)]
}

pub fn move_from_the_bank_without_an_open_window_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [item(item2_id: shield, guid: 1, at: #(banked, 0))]
  assert with_open(items, None, clicked(1, into_bank: 0))
    == refused(1, inventory.player_busy)
  // The realm bank's window does not open the bank's own slots.
  assert with_open(items, Some(bank.RealmBank), clicked(1, into_bank: 0))
    == refused(1, inventory.player_busy)
  let in_realm = [item(item2_id: shield, guid: 1, at: #(realm, 0))]
  assert with_open(in_realm, Some(bank.CharacterBank), clicked(1, into_bank: 0))
    == refused(1, inventory.player_busy)
  assert moves(with_open(
      items,
      Some(bank.CharacterBank),
      clicked(1, into_bank: 0),
    ))
    == [#(1, bags, 0)]
}

/// The character rule's outs for a drag from the bags into the bank, with the banker the
/// window was opened on `gap` from the player's edge when the move arrives.
fn drag_with_banker_at(gap gap: Float) -> List(character_out.Out) {
  dragged_with_banker(gap:, kind: 66, to: #(banked, 0), entitlements: [])
}

/// The same for the window `kind` opens (66 the bank, 67 the realm bank) and the slot `to`,
/// with the account's stored entitlement counts.
fn dragged_with_banker(
  gap gap: Float,
  kind kind: Int,
  to to: #(Int, Int),
  entitlements entitlements: List(#(Int, Int)),
) -> List(character_out.Out) {
  let #(entered, rules) = driver.a_medic_at(level: 10)
  // Each window is opened by its own banker.
  let creature_id = case kind {
    67 -> realm_banker
    _ -> banker
  }
  let held = item(item2_id: tradable, guid: 50, at: #(bags, 0))
  let state =
    character.State(
      ..entered.character,
      items: [held, ..entered.character.items],
      account_entitlements: dict.from_list(entitlements),
    )
  let opened =
    trainers.clicked_state(
      state:,
      rules:,
      unit_id: trainers.unit,
      kind:,
      picture: trainers.picture(creature_id:, gap: 1.0, alive: True),
    )
  let assert Ok(move) =
    intent.for_character(
      message_id: item_move.message_id,
      body: game_connection_support.item_move_body(
        from: ItemPlace(location: bags, bag_index: 0),
        to: ItemPlace(location: to.0, bag_index: to.1),
      ),
    )
    as "the body is one the client's reader accepts"
  character_rule.step(
    state: opened,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq: 1,
      intent: move,
      facts: facts_support.at(
        picture: trainers.picture(creature_id:, gap:, alive: True),
        now_ms: 0,
      ),
    ),
  ).1
}

pub fn bank_move_out_of_range_of_the_banker_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // 9.0 is the client's reach for a banker (`opcode.0x7ea`).
  assert driver.asks_or_ends(drag_with_banker_at(gap: 8.5))
    as "in reach, the store is asked for the move"
  let far = drag_with_banker_at(gap: 20.0)
  assert !driver.asks_or_ends(far) as "out of reach, nothing is asked"
  assert driver.settled_frames(far)
    == [inventory.failed(guid: 50, code: inventory.player_busy)]
}

pub fn bank_with_no_free_slot_refuses_the_move_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = item(item2_id: shield, guid: 1, at: #(bags, 0))
  let open = Some(bank.CharacterBank)
  assert with_open(
      [held, ..filled(location: banked, count: 32)],
      open,
      clicked(1, into_bank: 1),
    )
    == refused(1, inventory.inventory_full)
  // With one slot left it goes there.
  assert moves(with_open(
      [held, ..filled(location: banked, count: 31)],
      open,
      clicked(1, into_bank: 1),
    ))
    == [#(1, banked, 31)]
}

pub fn bag_and_bank_items_swap_by_drag_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [
    item(item2_id: shield, guid: 1, at: #(bags, 2)),
    stack(guid: 2, at: #(banked, 7), count: 3),
  ]
  let open = Some(bank.CharacterBank)
  assert moves(with_open(items, open, dragged(#(bags, 2), #(banked, 7))))
    == [#(1, banked, 7), #(2, bags, 2)]
  assert moves(with_open(items, open, dragged(#(banked, 7), #(bags, 2))))
    == [#(2, bags, 2), #(1, banked, 7)]
}

pub fn a_stack_splits_into_the_bank_test() -> Nil {
  use <- owned_test.run(10_000)
  let source = stack(guid: 1, at: #(bags, 0), count: 10)
  let asked =
    SplitRequested(request: ItemSplit(
      item_guid: 1,
      to: ItemPlace(location: banked, bag_index: 5),
      count: 4,
    ))
  assert with_open([source], None, asked) == refused(1, inventory.player_busy)
  let assert Ok(Asks(moving:)) =
    with_open([source], Some(bank.CharacterBank), asked)
    as "the split into the open bank passes"
  assert moving.change
    == Split(source:, count: 4, to: store.ItemPlace(banked, 5))
}

pub fn bank_bag_slots_widen_the_bank_by_property_13_test() -> Nil {
  use <- owned_test.run(60_000)
  let allowed =
    reward_property.item_allowances(
      tables: fixture_tables.shared(),
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
      extra_realm_bank_slots: 0,
    )
  assert allowed.bank_bag_slots == 2
    as "BankSlots (13) is 2 for the Hybrid system's signature tier"
  let items = [
    item(item2_id: bag, guid: 1, at: #(0, 21)),
    item(item2_id: shield, guid: 2, at: #(bags, 0)),
  ]
  let into = fn(index) {
    take(
      items:,
      allowed:,
      open: Some(bank.CharacterBank),
      asked: dragged(#(bags, 0), #(banked, index)),
    )
  }
  // The bag of 6 makes the bank 38 slots.
  assert moves(into(37)) == [#(2, banked, 37)]
  assert into(38) == refused(2, 37)
}

pub fn a_bank_bag_past_the_allowed_slots_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [item(item2_id: bag, guid: 1, at: #(bags, 0))]
  let into = fn(slot) {
    with_open(items, Some(bank.CharacterBank), dragged(#(bags, 0), #(0, slot)))
  }
  assert moves(into(22)) == [#(1, 0, 22)]
  assert into(23) == refused(1, inventory.not_valid_for_slot)
  // A bank bag's slot is closed with the bank.
  assert with_open(items, None, dragged(#(bags, 0), #(0, 22)))
    == refused(1, inventory.player_busy)
}

pub fn a_bank_bag_holding_items_cannot_be_taken_out_test() -> Nil {
  use <- owned_test.run(10_000)
  let worn = item(item2_id: bag, guid: 1, at: #(0, 21))
  let out = dragged(#(0, 21), #(bags, 0))
  let open = Some(bank.CharacterBank)
  // 38 slots with the bag: 33 items leave 5 empty, one short of the bag's 6.
  assert with_open([worn, ..filled(location: banked, count: 33)], open, out)
    == refused(1, 35)
  // An item in the bag's slots goes to a free slot of the bank itself.
  let past = item(item2_id: shield, guid: 2, at: #(banked, 35))
  assert moves(with_open([worn, past], open, out))
    == [#(1, bags, 0), #(2, banked, 0)]
}

pub fn a_realm_bank_slot_past_the_accounts_slots_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let items = [item(item2_id: tradable, guid: 1, at: #(bags, 0))]
  let into = fn(index) {
    with_open(items, Some(bank.RealmBank), dragged(#(bags, 0), #(realm, index)))
  }
  assert moves(into(19)) == [#(1, realm, 19)]
  assert into(20) == refused(1, 32)
  assert into(21) == refused(1, 37)

  // Each SharedRealmBankSlots (75) the account holds adds 10 slots.
  let asked = fn(index, extra) {
    driver.asks_or_ends(
      dragged_with_banker(
        gap: 1.0,
        kind: 67,
        to: #(realm, index),
        entitlements: [#(75, extra)],
      ),
    )
  }
  assert asked(29, 1)
  assert !asked(30, 1)
  assert asked(249, 23)
}

/// Item2 91747 binds on pickup (bindFlags 8), which the client holds soulbound whatever its
/// own flags say (`0x14056a3f0`); Item2 1139 binds on equip (bindFlags 16) and can be traded.
pub fn the_realm_bank_refuses_a_bind_on_pickup_item_whose_own_flag_is_clear_test() -> Nil {
  use <- owned_test.run(10_000)
  let into_the_realm_bank = fn(item2_id) {
    with_open(
      [item(item2_id:, guid: 1, at: #(bags, 0))],
      Some(bank.RealmBank),
      dragged(#(bags, 0), #(realm, 0)),
    )
  }
  assert moves(into_the_realm_bank(tradable)) == [#(1, realm, 0)]
  assert into_the_realm_bank(shield) == refused(1, 32)
}

pub fn a_soulbound_item_is_refused_by_the_realm_bank_test() -> Nil {
  use <- owned_test.run(10_000)
  let sent = bank_support.allowed(bag_slots: 0)
  let no_trading = reward_property.ItemAllowances(..sent, trading: False)
  let materials = reward_property.ItemAllowances(..sent, material_trading: True)
  let plain = item(item2_id: tradable, guid: 1, at: #(bags, 0))
  let bound = item(item2_id: account_bound, guid: 1, at: #(bags, 0))
  let cases = [
    #("soulbound", flagged(plain, 1), sent, 0, Some(32)),
    #(
      "a worn bag",
      item(item2_id: bag, guid: 1, at: #(0, 17)),
      sent,
      0,
      Some(32),
    ),
    #("flag bit 7", flagged(plain, 128), sent, 0, Some(32)),
    #("no property 14", plain, no_trading, 0, Some(32)),
    #(
      "a material without property 12",
      item(item2_id: material, guid: 1, at: #(bags, 0)),
      sent,
      0,
      Some(32),
    ),
    #("the index equal to the size", plain, sent, 20, Some(32)),
    #("account-bound by its row", flagged(bound, 1), sent, 0, None),
    #("account-bound by flag bit 6", flagged(plain, 65), sent, 0, None),
    #("unbound", plain, sent, 0, None),
    #(
      "a material with property 12",
      item(item2_id: material, guid: 1, at: #(bags, 0)),
      materials,
      0,
      None,
    ),
  ]
  list.each(cases, fn(row) {
    let #(name, held, allowed, index, code) = row
    let taken =
      take(
        items: [held],
        allowed:,
        open: Some(bank.RealmBank),
        asked: dragged(#(held.location, held.bag_index), #(realm, index)),
      )
    case code {
      Some(code) -> {
        assert taken == refused(1, code) as name
      }
      None -> {
        assert moves(taken) == [#(1, realm, index)] as name
      }
    }
  })
}
