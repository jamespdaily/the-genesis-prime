//// The player's changes of held items: 0x182, which a drag in the bags or the character
//// window sends, 0x17D, which splits a stack, and 0x149, which destroys one; a feature of
//// the game connection's rule (genesis_prime/connection/connection) taken from inside 0x038C.
////
//// ```
//// 0x182 {from, to}  ─▶ take(items, life, tables, wearer, message, body)
//// 0x17D {guid, place, count}  ├─ refused ─▶ Refused([Send(0x56A guid, code)])   no ask
//// 0x149 {place}               └─ accepted ─▶ Asks(moving) ─▶ request(moving, ..) to the store;
////                                                            waits, frames held
//// the store's answer ─▶ answered(items, moving, answer)
////   ├─ ItemsSaved:     the change's replies, items updated
////   ├─ ItemMade(guid): a split's replies, the new stack held
////   ├─ ItemsNotSaved:  Warning, 0x56A code 5, items unchanged; an expired item leaves
////   └─ SaveRefused(c): Fault naming c, 0x56A code 5
//// ```
////
//// - A move, a swap, an equip and an unequip are all 0x182 {from, to}; the client sends
////   one at a time and refuses the rest with PlayerBusy (`opcode.0x182`).
//// - Replies: 0x569 to an empty destination (`opcode.0x569`), 0x568 to an occupied one
////   (`opcode.0x568`), 0x56A with a GenericError code to a refusal (`opcode.0x56a`).
//// - The guid is the item's identity and stays with it when it moves (`opcode.0x111.guid`).
//// - The refusal checks run in the client's order (`opcode.0x182`, `0x1403ad100`,
////   `0x1403aecd0`, `0x1403b11b0`), so a refusal's code is the one the client would show.
//// - An item with no table row is the server's broken state: the connection ends (`NoItemRow`).
//// - The client refuses locally, before sending 0x182, a location above 299, an unset
////   index or an equipped index above 30 (`opcode.0x182`, `0x1403c17d0`).
//// - A store that is unavailable or past its deadline ends the connection with reason 8.
//// - A merge is a 0x182 onto a stack of the same stackable Item2 with room under its
////   maxStackCount (`0x1406d50f0`).
//// - Split and merge replies carry reason 0 (StackSplit, `0x1403b8060`); a delete is
////   answered 0x148 with reason 21 (PlayerRequested).
//// - A refused split is answered 0x56A {the held item's guid, or 0; code}.
//// - The client sends no delete for a worn bag or an item in a trade (`opcode.0x149`,
////   `0x1403c1360`); a delete of a worn bag is answered 1 Params, guid 0, and there is no trade.
//// - An item a move puts in a worn slot that binds on equip gets the soulbound bit in the
////   move's statement, then a 0x567 (`item_flags.set_by_move`, `0x1403c17d0.equip_confirm`,
////   `opcode.0x567`).
//// - A bag taken off shrinks the inventory, and a bank bag the bank: items past the new end
////   move to the lowest free slots below it, each told with a 0x569 before the move's answer
////   (a server choice).
//// - The bank (location 2), its bag slots (equipped 21 to 30) and the realm bank (location
////   10) are open only while that bank's window is, with its banker in reach
////   (`0x1403ad100`); 0x17D, 0x149 and 0xb6 keep to the same rule.
//// - 0x00B6 {guid, into} is a move the server picks the slot of: a stack of the same Item2
////   with room, else the first free slot (a server choice).
//// - The realm bank takes what the client's `CanGiveItemTo` lets the same account have
////   (`giving.may_give`). An item put there loses its refund: its row keeps none.
//// - Gear properties, max health, worn visuals and the cast's weapon read the fixed loadout.

import genesis_prime/character/item/bank
import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/character/item/giving
import genesis_prime/character/item/item_flags
import genesis_prime/data/message/bag_item_to_bank
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/item_action_failed.{ItemActionFailed}
import genesis_prime/data/message/item_delete
import genesis_prime/data/message/item_flags_changed.{ItemFlagsChanged}
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_moved.{ItemMoved}
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/data/message/item_split
import genesis_prime/data/message/items_swapped.{ItemsSwapped}
import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogError, LogWarning}
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type ItemMove,
  type ItemsAnswer, type SessionEpoch, Bought, CurrencySet, ItemMade,
  ItemsNotSaved, ItemsSaved, SaveRefused, Sold, TurnedIn,
}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/item/reward_property.{type ItemAllowances}
import genesis_prime/shared/item/rune_fit
import genesis_prime/shared/unit/unit_facts.{type OwnLife}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set

/// An inventory message of the client, read.
pub type Asked {
  /// 0x0182.
  MoveRequested(request: item_move.ItemMove)
  /// 0x017D.
  SplitRequested(request: item_split.ItemSplit)
  /// 0x0149.
  DeleteRequested(request: item_delete.ItemDelete)
  /// 0x00B6.
  BankMoveRequested(request: bag_item_to_bank.BagItemToBank)
}

/// What the rule asks the connection to do.
pub type Effect {
  /// Write a frame to the player's client.
  Send(frame: Frame)
  /// Write a log line.
  Log(level: LogLevel, text: String)
}

/// A change the rule accepted and the store is asked for: `change` is what is
/// saved, `items` the held items as they stand once the store has saved it (a
/// split's new stack is added with the guid the store makes), and `guid` the
/// item the player named, which a refusal's 0x56A names.
pub type Moving {
  Moving(guid: Int, change: Change, items: List(HeldItem))
}

/// What an accepted change saves, with the rows as they are held, which fence
/// the store's statement.
pub type Change {
  /// The moves of one change, saved together: one move, two for a swap, and a
  /// move for each item a worn bag's leaving puts at a free slot. `moved` are
  /// the frames (0x569 or 0x568) the client gets once they are saved, in the
  /// order they are sent.
  Moved(moves: List(ItemMove), moved: List(Frame))
  /// `count` of the stack `source` put onto the stack `target`, of the same
  /// Item2: the source goes when none of it is left.
  Merged(source: HeldItem, target: HeldItem, count: Int)
  /// `count` of the stack `source` made into a new stack at the empty place `to`.
  Split(source: HeldItem, count: Int, to: store.ItemPlace)
  /// The whole stack `item` destroyed, `by` the player's own delete or by running out.
  Deleted(item: HeldItem, by: Removal)
}

/// Who removes a stack and so the reason its 0x148 carries: the player's own delete, 21
/// PlayerRequested, or the item running out, 26 Expired (`Item.CodeEnumItemUpdateReason`,
/// `opcode.0x148.expired`). Only the player's delete is answered with a 0x56A when the store
/// refuses it: an item that ran out is not the player's action.
pub type Removal {
  RemovedByPlayer
  RemovedByExpiry
}

/// What the rule makes of a move the client sent.
pub type Taken {
  /// The move breaks a check: the effects answer it, no ask is made and the
  /// items are unchanged.
  Refused(effects: List(Effect))
  /// The move passes every check: the store is asked for it.
  Asks(moving: Moving)
}

/// Why the move ends the connection with no answer: the client's own code never
/// sends it, or the server's own state is broken.
pub type Refusal {
  /// A held item whose slot the tables cannot give: the server holds an item the
  /// client's tables have no row for, which is the server's own state broken.
  NoItemRow(item2_id: Item2Id)
  /// A held item whose equip check cannot read a row of the tables, the row's
  /// table and id in the error: the load requires these rows, so the server's own
  /// state is broken.
  EquipCheckBroken(item2_id: Item2Id, error: equip_requirement.CheckError)
}

/// Why a move does not pass the checks: the code of the check it breaks, which
/// the client is answered with, or a refusal that ends the connection.
pub type Stop {
  Code(code: Int)
  /// A prerequisite of the item rests on a condition type the server does not
  /// read: the client would decide it, so the move is refused with 144 and logged.
  Unread(item2_id: Item2Id, prerequisite_type: Int)
  Broken(refusal: Refusal)
}

/// The location the worn items are held at (`opcode.0x182`).
const equipped = 0

/// The location of the inventory.
pub const in_bags = 1

/// The locations the client's move check treats as equipping: the worn slots,
/// 8 and 9 (0x1403ad100).
const equip_like_locations = [0, 8, 9]

/// The inventory size with no bags worn: slots 0 to 15 (`opcode.0x182`).
const usable_inventory_size = 16

/// The equipped slots of the four bags, Bag0 to Bag3 (`0x1403d2e10`).
const first_bag_slot = 17

const last_bag_slot = 20

/// The bank's size with no bank bags worn (`opcode.0x182`).
const usable_bank_size = 32

/// The locations of a limited size that the player moves items between: the bags and the
/// two banks.
const sized_locations = [
  in_bags,
  bank_place.bank_location,
  bank_place.realm_bank_location,
]

/// The size of the inventory's slot array: 0x1403ad100 refuses an inventory
/// destination index at or past it with Params.
const inventory_slots = 96

/// The client's GenericError codes of a refused move (`opcode.0x56a`,
/// `GameLib.CodeEnumGenericError`): 1 Params.
pub const params = 1

/// 2 PlayerBusy: the client's answer for a move sent while another waits for its own, and for a
/// bank move with the bank closed (`opcode.0x182`).
pub const player_busy = 2

/// 5 DbFailure.
pub const db_failure = 5

/// 27 Item_InventoryFull: the code of an item the bags have no place for.
pub const inventory_full = 27

/// 30 Item_Unique.
const item_unique = 30

/// 31 Item_NotValidforSlot: the code of the client's slot check, 0x1403b11b0, for an item whose
/// slot flags hold no slot.
pub const not_valid_for_slot = 31

/// 35 Item_BagMustBeEmpty.
const bag_must_be_empty = 35

/// 32 Item_Locked.
const item_locked = 32

/// 37 Item_BagToSmall.
const bag_too_small = 37

/// 38 CantPutBagInItself.
const cant_put_bag_in_itself = 38

/// 156 Item_CannotBeDeleted.
const cannot_be_deleted = 156

/// 57 Player_CantDoWhileDead.
const cant_do_while_dead = 57

/// 63 Player_CannotWhileInCombat.
const cannot_while_in_combat = 63

/// The reason of the replies to a split and a merge: 0 StackSplit, which raises
/// no notice (0x1403b8060).
const stack_split = 0

/// The reason of the reply to a delete: 21 PlayerRequested (0x1403b8250).
const player_requested = 21

/// A bag index the client's delete never sends (0x1403c1360).
const unset_bag_index = 0xffffffff

/// The location from which the client's delete sends nothing (0x1403c1360).
const first_location_never_deleted = 300

/// What the client's message is answered with: a refusal with the code of the
/// first check it breaks, or the store's ask. `allowed` is what the values the client was
/// sent in 0x92C allow (`reward_property.item_allowances`), `bank` the bank whose window is
/// open with its banker in reach, and `now_unix_ms` the time a refund window is judged at.
pub fn take(
  items items: List(HeldItem),
  life life: OwnLife,
  tables tables: table_store.Tables,
  wearer wearer: Wearer,
  allowed allowed: ItemAllowances,
  bank open: Option(bank.Kind),
  now_unix_ms now_unix_ms: Int,
  asked asked: Asked,
) -> Result(Taken, Refusal) {
  case asked {
    MoveRequested(request:) ->
      take_move(
        items:,
        life:,
        tables:,
        wearer:,
        allowed:,
        open:,
        now_unix_ms:,
        move: request,
      )
    SplitRequested(request:) ->
      take_split(items:, tables:, allowed:, open:, split: request)
    DeleteRequested(request:) ->
      take_delete(items:, tables:, open:, delete: request)
    BankMoveRequested(request:) ->
      take_bank_move(
        items:,
        life:,
        tables:,
        wearer:,
        allowed:,
        open:,
        now_unix_ms:,
        request:,
      )
  }
}

/// What a 0x00B6 is answered with: the 0x0182 it stands for, from the item's place to a slot
/// of the other side the server picks, so the move's checks are the drag's own.
fn take_bank_move(
  items items: List(HeldItem),
  life life: OwnLife,
  tables tables: table_store.Tables,
  wearer wearer: Wearer,
  allowed allowed: ItemAllowances,
  open open: Option(bank.Kind),
  now_unix_ms now_unix_ms: Int,
  request request: bag_item_to_bank.BagItemToBank,
) -> Result(Taken, Refusal) {
  let source =
    item_lookup.held_with_guid(items:, guid: request.item_guid)
    |> option.to_result(Nil)
  case source {
    Error(Nil) -> refused_with(item: source, code: params)
    Ok(item) -> {
      let from = ItemPlace(location: item.location, bag_index: item.bag_index)
      let side = case request.into_bank == 1, item.location {
        True, location if location == in_bags ->
          case open {
            Some(bank.CharacterBank) -> Ok(bank_place.bank_location)
            Some(bank.RealmBank) -> Ok(bank_place.realm_bank_location)
            None -> Error(player_busy)
          }
        False, location
          if location == bank_place.bank_location
          || location == bank_place.realm_bank_location
        ->
          case closed(from, open:) {
            True -> Error(player_busy)
            False -> Ok(in_bags)
          }
        _, _ -> Error(params)
      }
      case side {
        Error(code) -> refused_with(item: source, code:)
        Ok(location) ->
          case
            free_place(
              items:,
              tables:,
              allowed:,
              now_unix_ms:,
              item:,
              location:,
            )
          {
            Error(stop) -> stopped(stop:, source:)
            Ok(to) ->
              take_move(
                items:,
                life:,
                tables:,
                wearer:,
                allowed:,
                open:,
                now_unix_ms:,
                move: item_move.ItemMove(from:, to:),
              )
          }
      }
    }
  }
}

/// The slot of the location the server puts the item in: the first stack of its Item2 with
/// room, else the first free slot; 27 when there is neither.
fn free_place(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  allowed allowed: ItemAllowances,
  now_unix_ms now_unix_ms: Int,
  item item: HeldItem,
  location location: Int,
) -> Result(ItemPlace, Stop) {
  use limit <- result.try(
    item_property.stack_limit(tables:, item2_id: item.item2_id.value)
    |> result.replace_error(Broken(NoItemRow(item2_id: item.item2_id))),
  )
  use usable <- result.try(
    usable_slots(items:, tables:, allowed:, location:)
    |> result.map_error(Broken),
  )
  let found =
    placed_in(
      items:,
      location:,
      item2_id: item.item2_id,
      size: usable,
      limit: option.unwrap(limit, 1),
      wanted: 1,
      words: item.words,
      now_unix_ms:,
      joins: True,
    )
  let index = case found {
    Ok(#([growth, ..], _)) ->
      item_lookup.held_with_guid(items:, guid: growth.item_guid)
      |> option.map(fn(held) { held.bag_index })
      |> option.to_result(Nil)
    Ok(#([], [stack, ..])) -> Ok(stack.bag_index)
    Ok(#([], [])) | Error(Nil) -> Error(Nil)
  }
  case index {
    Ok(bag_index) -> Ok(ItemPlace(location:, bag_index:))
    Error(Nil) -> Error(Code(inventory_full))
  }
}

/// The inventory's usable slots: 16 and the size of each bag worn at equipped 17
/// to 20, which the client recomputes whenever it files an item in those slots
/// (`0x1403d2e10`, `player.inventory_capacity`). The error is a held item with
/// no row in the tables.
pub fn size(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
) -> Result(Int, Refusal) {
  widened(
    items: list.filter(items, worn_in_a_bag_slot),
    tables:,
    from: usable_inventory_size,
  )
}

/// The bank's usable slots: 32 and the size of each bag worn at equipped 21 to 30
/// (`0x1403aecd0`).
fn bank_size(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
) -> Result(Int, Refusal) {
  widened(
    items: list.filter(items, fn(item) {
      item.location == equipped && bank_place.in_bank_bag_slots(item.bag_index)
    }),
    tables:,
    from: usable_bank_size,
  )
}

/// The slots with the bags' own added.
fn widened(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  from base: Int,
) -> Result(Int, Refusal) {
  list.try_fold(items, base, fn(total, item) {
    use bag_size <- result.map(bag_size(tables:, item:))
    total + bag_size
  })
}

/// The slots the held item opens when worn as a bag: 0 for an item that is no
/// bag.
fn bag_size(
  tables tables: table_store.Tables,
  item item: HeldItem,
) -> Result(Int, Refusal) {
  item_property.bag_size(tables:, item2_id: item.item2_id.value)
  |> result.map(option.unwrap(_, 0))
  |> result.replace_error(NoItemRow(item2_id: item.item2_id))
}

/// Whether the item is worn at one of the four bag slots.
fn worn_in_a_bag_slot(item: HeldItem) -> Bool {
  item.location == equipped && in_bag_slots(item.bag_index)
}

/// Whether the equipped index is one of the four bag slots.
fn in_bag_slots(bag_index: Int) -> Bool {
  bag_index >= first_bag_slot && bag_index <= last_bag_slot
}

/// A 0x56A that refuses with the code, naming the item the player named.
fn refused_with(
  item item: Result(HeldItem, Nil),
  code code: Int,
) -> Result(Taken, Refusal) {
  Ok(Refused(refusal_effects(item:, code:)))
}

/// The effects of a refusal: the 0x56A with the code, naming the item the player
/// named.
fn refusal_effects(
  item item: Result(HeldItem, Nil),
  code code: Int,
) -> List(Effect) {
  [
    Send(failed(
      guid: result.map(item, fn(item) { item.item_guid }) |> result.unwrap(0),
      code:,
    )),
  ]
}

/// What a 0x017D is answered with: the first of the split's checks it breaks
/// (this module's doc), else the ask.
fn take_split(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  allowed allowed: ItemAllowances,
  open open: Option(bank.Kind),
  split split: item_split.ItemSplit,
) -> Result(Taken, Refusal) {
  let to = split.to
  let source =
    item_lookup.held_with_guid(items:, guid: split.item_guid)
    |> option.to_result(Nil)
  case source {
    Error(Nil) -> refused_with(item: source, code: params)
    Ok(item) ->
      case split.count < 1 || split.count >= item.stack_count {
        True -> refused_with(item: source, code: params)
        False ->
          case split_code(items:, tables:, allowed:, open:, item:, to:) {
            Error(stop) -> stopped(stop:, source:)
            Ok(Nil) -> {
              let place =
                store.ItemPlace(location: to.location, bag_index: to.bag_index)
              Ok(
                Asks(Moving(
                  guid: item.item_guid,
                  change: Split(source: item, count: split.count, to: place),
                  items: restacked(
                    items:,
                    guid: item.item_guid,
                    count: item.stack_count - split.count,
                  ),
                )),
              )
            }
          }
      }
  }
}

/// The first of a split's checks that it breaks.
/// The order is the split's own (closed before the location test), so it does
/// not call `checked`'s place checks.
fn split_code(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  allowed allowed: ItemAllowances,
  open open: Option(bank.Kind),
  item item: HeldItem,
  to to: ItemPlace,
) -> Result(Nil, Stop) {
  let from = ItemPlace(location: item.location, bag_index: item.bag_index)
  use <- bool.guard(
    when: closed(from, open:) || closed(to, open:),
    return: Error(Code(player_busy)),
  )
  use <- bool.guard(
    when: !list.contains(sized_locations, to.location)
      || to.location == in_bags
      && to.bag_index >= inventory_slots,
    return: Error(Code(params)),
  )
  use Nil <- result.try(within_size(items:, tables:, allowed:, to:))
  use Nil <- result.try(realm_given(tables:, allowed:, item:, to:))
  case item_lookup.held_at(items:, place: to) {
    Ok(_) -> Error(Code(params))
    Error(Nil) -> Ok(Nil)
  }
}

/// The usable slots of the realm bank, of the bank, or for any other location of the
/// inventory.
fn usable_slots(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  allowed allowed: ItemAllowances,
  location location: Int,
) -> Result(Int, Refusal) {
  case location {
    location if location == bank_place.realm_bank_location ->
      Ok(allowed.realm_bank_slots)
    location if location == bank_place.bank_location ->
      bank_size(items:, tables:)
    _ -> size(items:, tables:)
  }
}

/// A destination past its location's usable size: 37, the client's code (`0x1403aecd0`). The
/// client lets an index equal to the size through, which the server refuses: 37 in the bags
/// and the bank, 32 in the realm bank. A location outside those three has no size here.
fn within_size(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  allowed allowed: ItemAllowances,
  to to: ItemPlace,
) -> Result(Nil, Stop) {
  use <- bool.guard(
    when: !list.contains(sized_locations, to.location),
    return: Ok(Nil),
  )
  use usable <- result.try(
    usable_slots(items:, tables:, allowed:, location: to.location)
    |> result.map_error(Broken),
  )
  case int.compare(to.bag_index, usable) {
    order.Lt -> Ok(Nil)
    order.Eq if to.location == bank_place.realm_bank_location ->
      Error(Code(item_locked))
    order.Eq | order.Gt -> Error(Code(bag_too_small))
  }
}

/// An item the realm bank does not take, put there: 32 (`giving.may_give`, the same account).
fn realm_given(
  tables tables: table_store.Tables,
  allowed allowed: ItemAllowances,
  item item: HeldItem,
  to to: ItemPlace,
) -> Result(Nil, Stop) {
  use <- bool.guard(
    when: to.location != bank_place.realm_bank_location,
    return: Ok(Nil),
  )
  let worn_bag = worn_in_a_bag_slot(item)
  case
    giving.may_give(
      tables:,
      allowed:,
      item2_id: item.item2_id,
      item_flags: item.words.item_flags,
      worn_bag:,
      same_account: True,
    )
  {
    Error(Nil) -> Error(Broken(NoItemRow(item2_id: item.item2_id)))
    Ok(True) -> Ok(Nil)
    Ok(False) -> Error(Code(item_locked))
  }
}

/// What a 0x0149 is answered with: the first of the delete's checks it breaks
/// (this module's doc), else the ask.
fn take_delete(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  open open: Option(bank.Kind),
  delete delete: item_delete.ItemDelete,
) -> Result(Taken, Refusal) {
  let place = delete.place
  use <- bool.lazy_guard(
    when: place.location >= first_location_never_deleted
      || place.bag_index == unset_bag_index
      || out_of_equipped_range(place),
    return: fn() { refused_with(item: Error(Nil), code: params) },
  )
  use <- bool.lazy_guard(when: closed(place, open:), return: fn() {
    refused_with(item: item_lookup.held_at(items:, place:), code: player_busy)
  })
  case item_lookup.held_at(items:, place:) {
    Error(Nil) -> refused_with(item: Error(Nil), code: params)
    Ok(item) ->
      case worn_in_a_bag_slot(item) || worn_in_a_bank_bag_place(place) {
        True -> refused_with(item: Error(Nil), code: params)
        False ->
          case item_property.deletable(tables:, item2_id: item.item2_id.value) {
            Error(_) -> Error(NoItemRow(item2_id: item.item2_id))
            Ok(False) -> refused_with(item: Ok(item), code: cannot_be_deleted)
            Ok(True) ->
              Ok(
                Asks(Moving(
                  guid: item.item_guid,
                  change: Deleted(item:, by: RemovedByPlayer),
                  items: without(items:, guid: item.item_guid),
                )),
              )
          }
      }
  }
}

/// The items with the stack of the guid holding `count`.
pub fn restacked(
  items items: List(HeldItem),
  guid guid: Int,
  count count: Int,
) -> List(HeldItem) {
  changed(items:, guid:, with: fn(item) {
    store.HeldItem(..item, stack_count: count)
  })
}

/// The items with `change` made to the item of the guid.
pub fn changed(
  items items: List(HeldItem),
  guid guid: Int,
  with change: fn(HeldItem) -> HeldItem,
) -> List(HeldItem) {
  list.map(items, fn(item) {
    case item.item_guid == guid {
      True -> change(item)
      False -> item
    }
  })
}

/// The items but the one of the guid.
pub fn without(items items: List(HeldItem), guid guid: Int) -> List(HeldItem) {
  list.filter(items, fn(item) { item.item_guid != guid })
}

/// What a 0x0182 is answered with.
fn take_move(
  items items: List(HeldItem),
  life life: OwnLife,
  tables tables: table_store.Tables,
  wearer wearer: Wearer,
  allowed allowed: ItemAllowances,
  open open: Option(bank.Kind),
  now_unix_ms now_unix_ms: Int,
  move move: item_move.ItemMove,
) -> Result(Taken, Refusal) {
  let source = item_lookup.held_at(items:, place: move.from)
  let destination = item_lookup.held_at(items:, place: move.to)
  case
    checked(
      life:,
      items:,
      tables:,
      wearer:,
      allowed:,
      open:,
      move:,
      source:,
      destination:,
    )
  {
    Error(stop) -> stopped(stop:, source:)
    Ok(item) ->
      case merge(items:, tables:, now_unix_ms:, item:, destination:) {
        Error(refusal) -> Error(refusal)
        Ok(Some(merging)) -> Ok(Asks(merging))
        Ok(None) ->
          case
            moving(items:, tables:, now_unix_ms:, move:, item:, destination:)
          {
            Ok(moving) -> Ok(Asks(moving))
            Error(stop) -> stopped(stop:, source:)
          }
      }
  }
}

/// What a refused check is answered with: the 0x56A of its code, the refusal
/// that ends the connection, or the 0x56A of an item the server does not read
/// the requirements of, with the log that says so.
fn stopped(
  stop stop: Stop,
  source source: Result(HeldItem, Nil),
) -> Result(Taken, Refusal) {
  case stop {
    Broken(refusal:) -> Error(refusal)
    Code(code:) -> refused_with(item: source, code:)
    Unread(item2_id:, prerequisite_type:) ->
      Ok(
        Refused([
          Log(
            level: LogWarning,
            text: "the item is not worn: Item2 "
              <> int.to_string(item2_id.value)
              <> " needs a prerequisite on PrerequisiteType "
              <> int.to_string(prerequisite_type)
              <> ", which the server does not read, so it is refused with the client's code 144",
          ),
          ..refusal_effects(
            item: source,
            code: equip_requirement.prerequisite_failed,
          )
        ]),
      )
  }
}

/// The merge a move makes when it lands on a stack of the same Item2 that
/// stacks and has room under the Item2's maxStackCount: as much of the moved
/// stack as fits goes onto it (the drop handler 0x1406d50f0 sends such a drop
/// as a 0x182, and a drop on any other occupied slot as the same message, which
/// swaps). `None` for a move that swaps, also when the stacks hold different refunds while
/// one is open (`item_refund.joinable`): a stack has the one window and price of its items.
/// An item with no row in the tables is no answer at all.
fn merge(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  item item: HeldItem,
  destination destination: Result(HeldItem, Nil),
) -> Result(Option(Moving), Refusal) {
  case destination {
    Ok(target) if target.item2_id == item.item2_id -> {
      use limit <- result.map(
        item_property.stack_limit(tables:, item2_id: item.item2_id.value)
        |> result.replace_error(NoItemRow(item2_id: item.item2_id)),
      )
      let joinable =
        item_refund.joinable(
          first: item.words,
          second: target.words,
          now_unix_ms:,
        )
      case limit {
        Some(maximum) if joinable && target.stack_count < maximum ->
          Some(merged(
            items:,
            source: item,
            target:,
            count: int.min(item.stack_count, maximum - target.stack_count),
          ))
        Some(_) | None -> None
      }
    }
    Ok(_) | Error(Nil) -> Ok(None)
  }
}

/// The ask and the answer of `count` of the stack `source` put onto the stack
/// `target`: the target is raised and the source goes when none of it is left.
fn merged(
  items items: List(HeldItem),
  source source: HeldItem,
  target target: HeldItem,
  count count: Int,
) -> Moving {
  let raised =
    changed(items:, guid: target.item_guid, with: fn(item) {
      store.HeldItem(
        ..item,
        stack_count: target.stack_count + count,
        words: store.ItemWords(
          ..item.words,
          expires_at_unix_ms: item_expiry.earlier(
            first: target.words.expires_at_unix_ms,
            second: source.words.expires_at_unix_ms,
          ),
          refund: item_refund.joined(target: target.words, source: source.words),
        ),
      )
    })
  let left = source.stack_count - count
  Moving(
    guid: source.item_guid,
    change: Merged(source:, target:, count:),
    items: case left {
      0 -> without(items: raised, guid: source.item_guid)
      _ -> restacked(items: raised, guid: source.item_guid, count: left)
    },
  )
}

/// The item the move moves, or the first check the move breaks, in the client's
/// order (this module's doc).
fn checked(
  life life: OwnLife,
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  wearer wearer: Wearer,
  allowed allowed: ItemAllowances,
  open open: Option(bank.Kind),
  move move: item_move.ItemMove,
  source source: Result(HeldItem, Nil),
  destination destination: Result(HeldItem, Nil),
) -> Result(HeldItem, Stop) {
  let from = move.from
  let to = move.to
  use <- bool.guard(when: life.dead, return: Error(Code(cant_do_while_dead)))
  use <- bool.guard(
    when: to.location >= 100 && to.location <= 299,
    return: Error(Code(item_locked)),
  )
  use item <- result.try(result.replace_error(source, Code(params)))
  use <- bool.guard(
    when: from == to
      || to.location >= 300
      || out_of_equipped_range(from)
      || out_of_equipped_range(to),
    return: Error(Code(params)),
  )
  use <- bool.guard(
    when: life.in_combat
      && { from.location == equipped || to.location == equipped },
    return: Error(Code(cannot_while_in_combat)),
  )
  use <- bool.guard(
    when: closed(from, open:) || closed(to, open:),
    return: Error(Code(player_busy)),
  )
  use <- bool.guard(
    when: to.location == in_bags && to.bag_index >= inventory_slots,
    return: Error(Code(params)),
  )
  use Nil <- result.try(unique_at(
    items:,
    tables:,
    item:,
    from:,
    to:,
    other: destination,
  ))
  use Nil <- result.try(bag_fits(
    items:,
    tables:,
    item:,
    from:,
    to:,
    other: destination,
  ))
  use Nil <- result.try(within_size(items:, tables:, allowed:, to:))
  use Nil <- result.try(wearable_at(tables:, wearer:, allowed:, item:, to:))
  use Nil <- result.try(realm_given(tables:, allowed:, item:, to:))
  use Nil <- result.try(case destination {
    Ok(other) -> {
      use Nil <- result.try(unique_at(
        items:,
        tables:,
        item: other,
        from: to,
        to: from,
        other: Ok(item),
      ))
      use Nil <- result.try(bag_fits(
        items:,
        tables:,
        item: other,
        from: to,
        to: from,
        other: Ok(item),
      ))
      use Nil <- result.try(wearable_at(
        tables:,
        wearer:,
        allowed:,
        item: other,
        to: from,
      ))
      realm_given(tables:, allowed:, item: other, to: from)
    }
    Error(Nil) -> Ok(Nil)
  })
  use Nil <- result.try(bag_lands_inside(
    items:,
    tables:,
    item:,
    from:,
    to:,
    destination:,
  ))
  use <- bool.guard(
    when: to.location >= 3
      && to.location <= 99
      && to.location != bank_place.realm_bank_location,
    return: Error(Code(params)),
  )
  Ok(item)
}

/// The equipped slots end at index 30; the client's delete sends nothing for a
/// place past it either (0x1403c1360).
fn out_of_equipped_range(place: ItemPlace) -> Bool {
  place.location == equipped && place.bag_index > 30
}

/// Whether the place is one whose bank's window is not open: the bank and a bank bag's slot
/// without the bank's, the realm bank without its own (`0x1403ad100`).
fn closed(place: ItemPlace, open open: Option(bank.Kind)) -> Bool {
  case place.location {
    location if location == bank_place.realm_bank_location ->
      open != Some(bank.RealmBank)
    location if location == bank_place.bank_location ->
      open != Some(bank.CharacterBank)
    _ -> worn_in_a_bank_bag_place(place) && open != Some(bank.CharacterBank)
  }
}

/// The unique check of one item going from a place to another, the client's
/// first check of an item (0x1403ad100): Item_Unique when the item enters an
/// equip-like place and is unique-equipped with an item of its Item2 worn, unless
/// the item at the destination is of the same Item2, or holds a unique rune that
/// a worn item other than the one at the destination holds. Of the runes of the item
/// that moves, only one that fits its slot counts (`rune_fit.fitting`). `other` is the
/// item held at the destination. Not built: a unique rune worn in two slots still gives its stats, where the
/// client gives it none (0x14056af20).
fn unique_at(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  item item: HeldItem,
  from from: ItemPlace,
  to to: ItemPlace,
  other other: Result(HeldItem, Nil),
) -> Result(Nil, Stop) {
  use <- bool.guard(when: !equip_like(to) || equip_like(from), return: Ok(Nil))
  let broken = fn(item2_id) { Broken(NoItemRow(item2_id:)) }
  let same_as_other = case other {
    Ok(held) -> held.item2_id == item.item2_id
    Error(Nil) -> False
  }
  use unique_equipped <- result.try(case same_as_other {
    False ->
      item_property.is_unique_equipped(tables:, item2_id: item.item2_id.value)
      |> result.replace_error(broken(item.item2_id))
    True -> Ok(False)
  })
  let worn_already =
    list.any(items, fn(held) {
      held.location == equipped && held.item2_id == item.item2_id
    })
  use <- bool.guard(
    when: unique_equipped && worn_already,
    return: Error(Code(item_unique)),
  )
  let but = case other {
    Ok(held) -> [item.item_guid, held.item_guid]
    Error(Nil) -> [item.item_guid]
  }
  use runes <- result.try(
    rune_fit.fitting(tables:, item:)
    |> result.replace_error(broken(item.item2_id)),
  )
  use unique <- result.try(
    list.try_fold(runes, [], fn(unique, rune_id) {
      use once <- result.map(
        item_property.is_unique_equipped(tables:, item2_id: rune_id)
        |> result.replace_error(broken(Item2Id(rune_id))),
      )
      case once {
        True -> [rune_id, ..unique]
        False -> unique
      }
    }),
  )
  let worn = worn_runes(items:, but:)
  case list.any(unique, list.contains(worn, _)) {
    True -> Error(Code(item_unique))
    False -> Ok(Nil)
  }
}

/// The runes in the slots of the worn items but the items `but`, 0 for an empty slot, whether
/// or not each fits its slot (`0x1403af9e0`).
pub fn worn_runes(
  items items: List(HeldItem),
  but but: List(Int),
) -> List(Int) {
  list.flat_map(items, fn(held) {
    case held.words.runes {
      Some(runes) if held.location == equipped ->
        case list.contains(but, held.item_guid) {
          True -> []
          False -> runes.rune_item_ids
        }
      Some(_) | None -> []
    }
  })
}

/// The slot fit and the requirements of one item going to an equipped place, in
/// the client's order (the equip slot check 0x1403b11b0, then the requirements);
/// any other place passes.
pub fn wearable_at(
  tables tables: table_store.Tables,
  wearer wearer: Wearer,
  allowed allowed: ItemAllowances,
  item item: HeldItem,
  to to: ItemPlace,
) -> Result(Nil, Stop) {
  let broken = Broken(NoItemRow(item2_id: item.item2_id))
  let item2_id = item.item2_id.value
  use <- bool.guard(when: to.location != equipped, return: Ok(Nil))
  use slotted <- result.try(
    item_property.is_slotted(tables:, item2_id:)
    |> result.replace_error(broken),
  )
  use <- bool.guard(
    when: !slotted
      || {
      in_bag_slots(to.bag_index)
      && to.bag_index - first_bag_slot >= allowed.bag_slots
    }
      || {
      bank_place.in_bank_bag_slots(to.bag_index)
      && to.bag_index - bank_place.first_bank_bag_slot >= allowed.bank_bag_slots
    },
    return: Error(Code(not_valid_for_slot)),
  )
  use flags <- result.try(
    item_property.equipped_slot_flags(tables:, item2_id:)
    |> result.replace_error(broken),
  )
  let bit = int.bitwise_shift_left(1, to.bag_index)
  use <- bool.guard(
    when: int.bitwise_and(flags, bit) == 0,
    return: Error(Code(not_valid_for_slot)),
  )
  case
    equip_requirement.check(
      tables:,
      item2_id: item.item2_id,
      crafted: item.words.crafted,
      wearer:,
    )
  {
    Error(error) ->
      Error(Broken(EquipCheckBroken(item2_id: item.item2_id, error:)))
    Ok(equip_requirement.Wearable) -> Ok(Nil)
    Ok(equip_requirement.Refused(code:)) -> Error(Code(code))
    Ok(equip_requirement.PrerequisiteNotRead(prerequisite_type:)) ->
      Error(Unread(item2_id: item.item2_id, prerequisite_type:))
  }
}

/// Whether the place is one the client's move check treats as equipping.
fn equip_like(place: ItemPlace) -> Bool {
  list.contains(equip_like_locations, place.location)
}

/// The items once the item has moved from the place to the other, and the item
/// held there, if any, has taken the place it left.
fn after(
  items items: List(HeldItem),
  item item: HeldItem,
  from from: ItemPlace,
  to to: ItemPlace,
  destination destination: Result(HeldItem, Nil),
) -> List(HeldItem) {
  let moved = relocated(items:, guid: item.item_guid, to: stored(to))
  case destination {
    Error(Nil) -> moved
    Ok(other) ->
      relocated(items: moved, guid: other.item_guid, to: stored(from))
  }
}

/// A place as the store keeps it.
fn stored(place: ItemPlace) -> store.ItemPlace {
  store.ItemPlace(location: place.location, bag_index: place.bag_index)
}

/// The ask and the answer of an accepted move: one move to an empty place, two
/// for an item that takes the place of another, and a move for each item the
/// move leaves past the end of a smaller inventory, which goes to the lowest free
/// slot below the new end (a server choice: the client moves none). The frames
/// are those items' 0x569s, in index order, then the answer to the move itself.
/// The client's own check, 35, leaves free slots enough for them
/// (`0x1403aecd0`); a move it would leave short is refused with 35.
fn moving(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  now_unix_ms now_unix_ms: Int,
  move move: item_move.ItemMove,
  item item: HeldItem,
  destination destination: Result(HeldItem, Nil),
) -> Result(Moving, Stop) {
  let from = move.from
  let to = move.to
  use first_bits <- result.try(flags_set(
    tables:,
    item:,
    to: stored(to),
    now_unix_ms:,
  ))
  let first =
    store.ItemMove(
      item_guid: item.item_guid,
      from: stored(from),
      to: stored(to),
      flags_set: first_bits,
      durability_lost: item.words.durability_lost,
    )
  use #(moves, answer) <- result.try(case destination {
    Error(Nil) -> Ok(#([first], frame_of_move(guid: item.item_guid, place: to)))
    Ok(other) -> {
      use second_bits <- result.map(flags_set(
        tables:,
        item: other,
        to: stored(from),
        now_unix_ms:,
      ))
      #(
        [
          first,
          store.ItemMove(
            item_guid: other.item_guid,
            from: stored(to),
            to: stored(from),
            flags_set: second_bits,
            durability_lost: other.words.durability_lost,
          ),
        ],
        frame_of_swap(first: #(item.item_guid, to), second: #(
          other.item_guid,
          from,
        )),
      )
    }
  })
  let moved =
    after(items:, item:, from:, to:, destination:)
    |> flagged(moves:)
  use displaced <- result.try(
    list.try_map(
      [#(in_bags, size), #(bank_place.bank_location, bank_size)],
      fn(space) {
        let #(location, usable) = space
        use current <- result.try(
          usable(items, tables) |> result.map_error(Broken),
        )
        use remaining <- result.try(
          usable(moved, tables) |> result.map_error(Broken),
        )
        displaced(items: moved, location:, current:, remaining:)
        |> result.replace_error(Code(bag_must_be_empty))
      },
    )
    |> result.map(list.flatten),
  )
  Ok(Moving(
    guid: item.item_guid,
    change: Moved(
      moves: list.append(
        moves,
        list.map(displaced, fn(displacement) {
          let #(held, index) = displacement
          store.ItemMove(
            item_guid: held.item_guid,
            from: store.ItemPlace(
              location: held.location,
              bag_index: held.bag_index,
            ),
            to: store.ItemPlace(location: held.location, bag_index: index),
            flags_set: 0,
            durability_lost: held.words.durability_lost,
          )
        }),
      ),
      moved: list.append(
        list.map(displaced, fn(displacement) {
          let #(held, index) = displacement
          frame_of_move(
            guid: held.item_guid,
            place: ItemPlace(location: held.location, bag_index: index),
          )
        }),
        [answer, ..flag_frames(moves:, items: moved)],
      ),
    ),
    items: list.fold(displaced, moved, fn(held_items, displacement) {
      let #(held, index) = displacement
      relocated(
        items: held_items,
        guid: held.item_guid,
        to: store.ItemPlace(location: held.location, bag_index: index),
      )
    }),
  ))
}

/// The flag bits a move of the item to the place adds to its flags byte
/// (`item_flags.set_by_move`); an item whose row the tables lack is the server's own
/// state broken.
fn flags_set(
  tables tables: table_store.Tables,
  item item: HeldItem,
  to to: store.ItemPlace,
  now_unix_ms now_unix_ms: Int,
) -> Result(Int, Stop) {
  item_flags.set_by_move(tables:, item:, to:, now_unix_ms:)
  |> result.replace_error(Broken(NoItemRow(item2_id: item.item2_id)))
}

/// The items with the flag bits of each move set in the flags byte of its item.
fn flagged(
  items items: List(HeldItem),
  moves moves: List(store.ItemMove),
) -> List(HeldItem) {
  list.fold(moves, items, fn(held, move) {
    changed(items: held, guid: move.item_guid, with: fn(item) {
      store.HeldItem(
        ..item,
        words: store.ItemWords(
          ..item.words,
          item_flags: int.bitwise_or(item.words.item_flags, move.flags_set),
        ),
      )
    })
  })
}

/// The 0x567 of each item whose move set a bit, after the move's own answer, with the
/// whole byte the item holds once the move is made (`items`).
fn flag_frames(
  moves moves: List(store.ItemMove),
  items items: List(HeldItem),
) -> List(Frame) {
  list.filter_map(moves, fn(move) {
    case move.flags_set {
      0 -> Error(Nil)
      _ ->
        item_lookup.held_with_guid(items:, guid: move.item_guid)
        |> option.to_result(Nil)
        |> result.map(fn(item) {
          item_flags_changed_frame(
            guid: item.item_guid,
            item_flags: item.words.item_flags,
          )
        })
    }
  })
}

/// The items a smaller inventory or bank leaves past its end, in index order, each with
/// the lowest free slot below the end that it goes to; `Error` when the free
/// slots are fewer. `items` are the items once the move is made. A location
/// that does not shrink displaces none.
fn displaced(
  items items: List(HeldItem),
  location location: Int,
  current current: Int,
  remaining remaining: Int,
) -> Result(List(#(HeldItem, Int)), Nil) {
  use <- bool.guard(when: remaining >= current, return: Ok([]))
  let held = list.filter(items, fn(item) { item.location == location })
  let past =
    list.filter(held, fn(item) { item.bag_index >= remaining })
    |> list.sort(fn(a, b) { int.compare(a.bag_index, b.bag_index) })
  let free =
    int.range(from: remaining - 1, to: -1, with: [], run: list.prepend)
    |> list.filter(fn(index) {
      !list.any(held, fn(item) { item.bag_index == index })
    })
  case list.length(free) < list.length(past) {
    True -> Error(Nil)
    False -> Ok(list.zip(past, free))
  }
}

/// A worn bag that leaves the bag slots, or a bank bag its slot, while the items in the
/// slots it opens would have nowhere to go: 35 Item_BagMustBeEmpty, by the
/// client's count (0x1403aecd0). `other` is the item at the place the item goes
/// to, whose own bag size (0 for none or no bag) the slots it opens make up for.
/// The empty slots are counted among the usable ones before the move, the item's
/// own included. A bank bag that goes into the bank itself, to an empty slot, needs one
/// slot more.
fn bag_fits(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  item item: HeldItem,
  from from: ItemPlace,
  to to: ItemPlace,
  other other: Result(HeldItem, Nil),
) -> Result(Nil, Stop) {
  let leaves_bags = worn_in_a_bag_place(from) && !worn_in_a_bag_place(to)
  let leaves_bank =
    worn_in_a_bank_bag_place(from) && !worn_in_a_bank_bag_place(to)
  use <- bool.guard(when: !leaves_bags && !leaves_bank, return: Ok(Nil))
  use leaving <- result.try(
    bag_size(tables:, item:) |> result.map_error(Broken),
  )
  use replacing <- result.try(
    case other {
      Ok(held) -> bag_size(tables:, item: held)
      Error(Nil) -> Ok(0)
    }
    |> result.map_error(Broken),
  )
  let shrinking = leaving - replacing
  let #(location, usable) = case leaves_bags {
    True -> #(in_bags, size(items:, tables:))
    False -> #(bank_place.bank_location, bank_size(items:, tables:))
  }
  use current <- result.try(usable |> result.map_error(Broken))
  let empty =
    current
    - list.count(items, fn(held) {
      held.location == location && held.bag_index < current
    })
  let short = case leaves_bags {
    True -> shrinking > 0 && empty <= shrinking
    False -> {
      let needed = case other == Error(Nil) && to.location == location {
        True -> shrinking + 1
        False -> shrinking
      }
      needed > 0 && empty < needed
    }
  }
  case short {
    True -> Error(Code(bag_must_be_empty))
    False -> Ok(Nil)
  }
}

/// A worn bag that leaves its slot for an index the smaller inventory or bank it
/// opened no longer has: 38 CantPutBagInItself, a server choice, as the
/// client allows it and would leave the bag at a slot that is gone.
fn bag_lands_inside(
  items items: List(HeldItem),
  tables tables: table_store.Tables,
  item item: HeldItem,
  from from: ItemPlace,
  to to: ItemPlace,
  destination destination: Result(HeldItem, Nil),
) -> Result(Nil, Stop) {
  list.try_each(
    [
      #(worn_in_a_bag_place, in_bags, size),
      #(worn_in_a_bank_bag_place, bank_place.bank_location, bank_size),
    ],
    fn(space) {
      let #(worn, location, usable) = space
      let landing = case worn(from), worn(to) {
        True, False -> Ok(to)
        False, True ->
          case destination {
            Ok(_) -> Ok(from)
            Error(Nil) -> Error(Nil)
          }
        _, _ -> Error(Nil)
      }
      case landing {
        Error(Nil) -> Ok(Nil)
        Ok(place) -> {
          use remaining <- result.try(
            usable(after(items:, item:, from:, to:, destination:), tables)
            |> result.map_error(Broken),
          )
          case place.location == location && place.bag_index >= remaining {
            True -> Error(Code(cant_put_bag_in_itself))
            False -> Ok(Nil)
          }
        }
      }
    },
  )
}

/// Whether the place is one of the four bag slots.
fn worn_in_a_bag_place(place: ItemPlace) -> Bool {
  place.location == equipped && in_bag_slots(place.bag_index)
}

/// Whether the place is a bank bag's slot.
fn worn_in_a_bank_bag_place(place: ItemPlace) -> Bool {
  place.location == equipped && bank_place.in_bank_bag_slots(place.bag_index)
}

/// The items with the item of the guid held at the place; in the realm bank it has no refund.
fn relocated(
  items items: List(HeldItem),
  guid guid: Int,
  to place: store.ItemPlace,
) -> List(HeldItem) {
  changed(items:, guid:, with: fn(item) {
    store.HeldItem(
      ..item,
      location: place.location,
      bag_index: place.bag_index,
      words: words_at(words: item.words, location: place.location),
    )
  })
}

/// The words a stack has at the location: the realm bank keeps no refund.
fn words_at(
  words words: store.ItemWords,
  location location: Int,
) -> store.ItemWords {
  case location == bank_place.realm_bank_location {
    True -> store.ItemWords(..words, refund: None)
    False -> words
  }
}

/// A place as the client's messages write it: the bag index in bits 0 to 7 and
/// the location in bits 8 to 15 (`opcode.0x569`).
fn place_value(place: ItemPlace) -> Int {
  place.location * 256 + place.bag_index
}

/// The 0x569 of an item moved to an empty place.
fn frame_of_move(guid guid: Int, place place: ItemPlace) -> Frame {
  let body =
    bit_stream.must(
      ItemMoved(item_guid: guid, place: place_value(place)),
      item_moved.encode,
    )
  Frame(message_id: item_moved.message_id, body:)
}

/// The 0x568 of two items that traded places: the moved one at the destination
/// and the other at the source.
fn frame_of_swap(
  first first: #(Int, ItemPlace),
  second second: #(Int, ItemPlace),
) -> Frame {
  let body =
    bit_stream.must(
      ItemsSwapped(
        first_guid: first.0,
        first_place: place_value(first.1),
        second_guid: second.0,
        second_place: place_value(second.1),
      ),
      items_swapped.encode,
    )
  Frame(message_id: items_swapped.message_id, body:)
}

/// A 0x56A with the code.
pub fn failed(guid guid: Int, code code: Int) -> Frame {
  let body =
    bit_stream.must(
      ItemActionFailed(unread_1: guid, code:),
      item_action_failed.encode,
    )
  Frame(message_id: item_action_failed.message_id, body:)
}

/// The store's request for an accepted change, fenced by the login's epoch.
pub fn request(
  moving moving: Moving,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
) -> store.Request {
  store.Items(case moving.change {
    Moved(moves:, ..) ->
      store.MoveItems(account_id:, character_id:, session_epoch:, moves:)
    Merged(source:, target:, count:) ->
      store.MergeItems(
        account_id:,
        character_id:,
        session_epoch:,
        source:,
        target:,
        count:,
      )
    Split(source:, count:, to:) ->
      store.SplitItem(
        account_id:,
        character_id:,
        session_epoch:,
        source:,
        count:,
        to:,
      )
    Deleted(item:, ..) ->
      store.DeleteItem(
        account_id:,
        character_id:,
        session_epoch:,
        item:,
        gives: item_gives.nothing,
      )
  })
}

/// The held items and the effects the store's answer to the change leaves: the
/// items of `moving` and its replies for `ItemsSaved`, or for `ItemMade` the
/// split's, and the items as they were with a log line and 0x56A code 5 for any
/// other answer (a removal of an item that ran out gets no 0x56A). Such a removal
/// answered `ItemsNotSaved` found no row, so the item is gone: an earlier ask whose
/// answer was lost deleted it, or a newer login holds the character, whose load
/// deletes it (`delete_expired_character_items.sql`); it leaves with a warning.
pub fn answered(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  moving moving: Moving,
  answer answer: ItemsAnswer,
  now_unix_ms now_unix_ms: Int,
) -> #(List(HeldItem), List(Effect)) {
  case answer {
    ItemsSaved ->
      case moving.change {
        Moved(moved:, ..) -> #(moving.items, list.map(moved, Send))
        Merged(source:, target:, count:) -> #(moving.items, [
          Send(item_frame.count_changed_frame(
            guid: target.item_guid,
            count: target.stack_count + count,
            reason: stack_split,
          )),
          Send(case count == source.stack_count {
            True ->
              item_frame.item_removed_frame(
                guid: source.item_guid,
                reason: stack_split,
              )
            False ->
              item_frame.count_changed_frame(
                guid: source.item_guid,
                count: source.stack_count - count,
                reason: stack_split,
              )
          }),
        ])
        Deleted(item:, by:) -> #(moving.items, [removed(item:, by:)])
        Split(..) -> panic as "the store answers a split with ItemMade"
      }
    ItemMade(item_guid:) ->
      case moving.change {
        Split(source:, count:, to:) -> {
          let made =
            store.HeldItem(
              item_guid:,
              item2_id: source.item2_id,
              location: to.location,
              bag_index: to.bag_index,
              stack_count: count,
              words: words_at(words: source.words, location: to.location),
            )
          #(list.append(moving.items, [made]), [
            Send(item_frame.count_changed_frame(
              guid: source.item_guid,
              count: source.stack_count - count,
              reason: stack_split,
            )),
            Send(item_frame.held_item_frame(
              tables:,
              item: made,
              now_unix_ms:,
              reason: stack_split,
            )),
          ])
        }
        Moved(..) | Merged(..) | Deleted(..) ->
          panic as "the store answers only a split with ItemMade"
      }
    store.StacksMade(..) ->
      panic as "the store answers stacks made only to a craft"
    Bought(..) -> panic as "the store answers a purchase only to a vendor buy"
    Sold(..) -> panic as "the store answers a sale only to a vendor sale"
    TurnedIn(..) ->
      panic as "the store answers a turn-in only to a quest turned in"
    CurrencySet(..) ->
      panic as "the store answers a currency set only to a development command"
    store.DailyLoginClaimed(..) | store.DailyLoginAlreadyClaimed(..) ->
      panic as "the store answers a daily login claim only to a daily login claim"
    store.RewardTrackClaimed(..) | store.RewardTrackAlreadyClaimed(..) ->
      panic as "the store answers a reward track claim only to a reward track claim"
    ItemsNotSaved ->
      case moving.change {
        Deleted(item:, by: RemovedByExpiry) -> #(moving.items, [
          Log(
            level: LogWarning,
            text: "the store deleted no row of the item "
              <> int.to_string(item.item_guid)
              <> " that ran out, so it leaves the client",
          ),
          removed(item:, by: RemovedByExpiry),
        ])
        Moved(..) | Merged(..) | Split(..) | Deleted(by: RemovedByPlayer, ..) -> #(
          items,
          refused(
            moving:,
            log: Log(
              level: LogWarning,
              text: not_done(moving.change)
                <> ": a later login holds the character, or the items are not where the client has them",
            ),
          ),
        )
      }
    SaveRefused(constraint:) -> #(
      items,
      refused(
        moving:,
        log: Log(
          level: LogError,
          text: not_done(moving.change)
            <> ": the store refused the places by the constraint "
            <> constraint,
        ),
      ),
    )
  }
}

/// The effects of a change the store did not save: the log line, and the 0x56A the player is
/// answered with for its own action; the removal of an item that ran out is no action of the
/// player's, so it has none.
fn refused(moving moving: Moving, log log: Effect) -> List(Effect) {
  case moving.change {
    Deleted(by: RemovedByExpiry, ..) -> [log]
    Moved(..) | Merged(..) | Split(..) | Deleted(by: RemovedByPlayer, ..) -> [
      log,
      Send(failed(guid: moving.guid, code: db_failure)),
    ]
  }
}

/// The 0x148 that takes a deleted item from the client.
fn removed(item item: HeldItem, by by: Removal) -> Effect {
  Send(item_frame.item_removed_frame(
    guid: item.item_guid,
    reason: removal_reason(by:),
  ))
}

/// The reason 0x148 carries for a removal.
fn removal_reason(by by: Removal) -> Int {
  case by {
    RemovedByPlayer -> player_requested
    RemovedByExpiry -> item_expiry.expired_reason
  }
}

/// The ask for the removal of a timed item that ran out: its whole stack deleted, as the
/// player's own delete does it, but without the delete's own checks, which refuse the
/// player's action (`item_property.deletable`), not an expiry.
pub fn expiring(items items: List(HeldItem), item item: HeldItem) -> Moving {
  Moving(
    guid: item.item_guid,
    change: Deleted(item:, by: RemovedByExpiry),
    items: without(items:, guid: item.item_guid),
  )
}

/// Whether the change is the removal of an item that ran out, which no action of the player's
/// asked for.
pub fn removes_expired(change change: Change) -> Bool {
  case change {
    Deleted(by: RemovedByExpiry, ..) -> True
    Deleted(by: RemovedByPlayer, ..) | Moved(..) | Split(..) | Merged(..) ->
      False
  }
}

/// What a change that was not saved did not do, for the log.
pub fn not_done(change: Change) -> String {
  case change {
    Moved(..) -> "the item was not moved"
    Split(..) -> "the stack was not split"
    Merged(..) -> "the stacks were not merged"
    Deleted(..) -> "the item was not deleted"
  }
}

/// The 0x567 that gives a held item's flags byte its new value, whole (`opcode.0x567`); the
/// client raises no event for it, so no open tooltip is redrawn.
pub fn item_flags_changed_frame(
  guid guid: Int,
  item_flags item_flags: Int,
) -> Frame {
  let body =
    bit_stream.must(
      ItemFlagsChanged(item_guid: guid, item_flags:),
      item_flags_changed.encode,
    )
  Frame(message_id: item_flags_changed.message_id, body:)
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NoItemRow(item2_id:) ->
      "a held item has no row in the client's tables for its slot: Item2 "
      <> int.to_string(item2_id.value)
    EquipCheckBroken(item2_id:, error:) ->
      "the equip check of Item2 "
      <> int.to_string(item2_id.value)
      <> " cannot read the tables: "
      <> equip_requirement.describe(error:)
  }
}

/// Whether a stack in a take or a sale is taken whole: every item it holds is gone.
pub fn whole(stack stack: store.SoldStack) -> Bool {
  stack.sold_count >= stack.held_count
}

/// What `wanted` items take from the stacks of `held`, lowest bag index first, and the count
/// those stacks are short of it.
pub fn drawn(
  held held: List(HeldItem),
  wanted wanted: Int,
) -> #(List(store.SoldStack), Int) {
  let #(taken, short) =
    held
    |> list.sort(fn(one, two) { int.compare(one.bag_index, two.bag_index) })
    |> list.fold(#([], wanted), fn(so_far, item) {
      let #(taken, short) = so_far
      case int.min(short, item.stack_count) {
        0 -> so_far
        count -> #(
          [
            store.SoldStack(
              item_guid: item.item_guid,
              location: item.location,
              held_count: item.stack_count,
              sold_count: count,
            ),
            ..taken
          ],
          short - count,
        )
      }
    })
  #(list.reverse(taken), short)
}

/// What `wanted` of an Item2 takes from its stacks of the usable inventory (`in_bags`), lowest
/// bag index first, and the count they are short of it.
pub fn drawn_from_bags(
  items items: List(HeldItem),
  item2_id item2_id: Item2Id,
  wanted wanted: Int,
) -> #(List(store.SoldStack), Int) {
  items
  |> list.filter(fn(item) {
    item.location == in_bags && item.item2_id == item2_id
  })
  |> drawn(wanted:)
}

/// The items with each stack of `taken` removed, or lowered by the part taken.
pub fn lowered(
  items items: List(HeldItem),
  taken taken: List(store.SoldStack),
) -> List(HeldItem) {
  list.filter_map(items, fn(item) {
    case list.find(taken, fn(stack) { stack.item_guid == item.item_guid }) {
      Error(Nil) -> Ok(item)
      Ok(stack) ->
        case whole(stack:) {
          True -> Error(Nil)
          False ->
            Ok(
              store.HeldItem(
                ..item,
                stack_count: stack.held_count - stack.sold_count,
              ),
            )
        }
    }
  })
}

/// The frame that takes a whole stack away, or gives a part-taken stack its count, shown for
/// `reason`.
pub fn lowered_frame(
  stack stack: store.SoldStack,
  reason reason: Int,
) -> Frame {
  case whole(stack:) {
    True -> item_frame.item_removed_frame(guid: stack.item_guid, reason:)
    False ->
      item_frame.count_changed_frame(
        guid: stack.item_guid,
        count: stack.held_count - stack.sold_count,
        reason:,
      )
  }
}

/// The items with each stack that grew holding its new count.
pub fn grown(
  items items: List(HeldItem),
  grow grow: List(store.StackGrowth),
) -> List(HeldItem) {
  list.map(items, fn(item) {
    case list.find(grow, fn(growth) { growth.item_guid == item.item_guid }) {
      Ok(growth) -> store.HeldItem(..item, stack_count: growth.new_count)
      Error(Nil) -> item
    }
  })
}

/// Where `wanted` items of an Item2 go (a server choice): the stacks of it in the usable
/// inventory below the limit, lowest bag index first, then the empty usable slots, lowest
/// first, each up to the limit, each new stack holding `words` (a stack that grows keeps its
/// own). Nothing when they do not all fit. With `joins` false no held stack grows (a vendor
/// buy: its stack carries a refund the held stack does not); with it true a held stack grows
/// only when `item_refund.joinable` says so at `now_unix_ms`.
pub fn placed(
  items items: List(HeldItem),
  item2_id item2_id: Item2Id,
  size size: Int,
  limit limit: Int,
  wanted wanted: Int,
  words words: store.ItemWords,
  now_unix_ms now_unix_ms: Int,
  joins joins: Bool,
) -> Result(#(List(store.StackGrowth), List(store.NewStack)), Nil) {
  placed_in(
    items:,
    location: in_bags,
    item2_id:,
    size:,
    limit:,
    wanted:,
    words:,
    now_unix_ms:,
    joins:,
  )
}

/// The slots of `location`, below `size`, that no stack of `items` is in, lowest first.
pub fn empty_slots(
  items items: List(HeldItem),
  location location: Int,
  size size: Int,
) -> List(Int) {
  let taken =
    list.filter(items, fn(item) { item.location == location })
    |> list.map(fn(item) { item.bag_index })
    |> set.from_list
  int.range(from: 0, to: size, with: [], run: list.prepend)
  |> list.reverse
  |> list.filter(fn(index) { !set.contains(taken, index) })
}

/// `placed` in any location of `size` slots.
fn placed_in(
  items items: List(HeldItem),
  location location: Int,
  item2_id item2_id: Item2Id,
  size size: Int,
  limit limit: Int,
  wanted wanted: Int,
  words words: store.ItemWords,
  now_unix_ms now_unix_ms: Int,
  joins joins: Bool,
) -> Result(#(List(store.StackGrowth), List(store.NewStack)), Nil) {
  let usable =
    list.filter(items, fn(item) {
      item.location == location && item.bag_index < size
    })
  let growable =
    list.filter(usable, fn(item) {
      joins
      && item.item2_id == item2_id
      && item.stack_count < limit
      && item_refund.joinable(first: item.words, second: words, now_unix_ms:)
    })
    |> list.sort(fn(a, b) { int.compare(a.bag_index, b.bag_index) })
  let empty = empty_slots(items:, location:, size:)
  let #(wanted, grow) = fill(growable:, limit:, wanted:)
  let #(wanted, make) = open(empty:, location:, limit:, wanted:, words:)
  case wanted {
    0 -> Ok(#(grow, make))
    _ -> Error(Nil)
  }
}

/// The growth of each stack with room for the items wanted, in the order given, and the
/// items left.
fn fill(
  growable growable: List(HeldItem),
  limit limit: Int,
  wanted wanted: Int,
) -> #(Int, List(store.StackGrowth)) {
  case growable, wanted {
    [], _ | _, 0 -> #(wanted, [])
    [stack, ..rest], _ -> {
      let added = int.min(wanted, limit - stack.stack_count)
      let #(left, grown) = fill(growable: rest, limit:, wanted: wanted - added)
      #(left, [
        store.StackGrowth(
          item_guid: stack.item_guid,
          held_count: stack.stack_count,
          new_count: stack.stack_count + added,
        ),
        ..grown
      ])
    }
  }
}

/// The new stack in each empty slot the items wanted need, in the order given, and the
/// items left.
fn open(
  empty empty: List(Int),
  location location: Int,
  limit limit: Int,
  wanted wanted: Int,
  words words: store.ItemWords,
) -> #(Int, List(store.NewStack)) {
  case empty, wanted {
    [], _ | _, 0 -> #(wanted, [])
    [index, ..rest], _ -> {
      let added = int.min(wanted, limit)
      let #(left, made) =
        open(empty: rest, location:, limit:, wanted: wanted - added, words:)
      #(left, [
        store.NewStack(location:, bag_index: index, stack_count: added, words:),
        ..made
      ])
    }
  }
}
