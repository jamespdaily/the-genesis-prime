//// The connection's checks of the client's item moves with its guild's bank (0x473, 0x471),
//// against what the character holds and the tabs it has loaded. A move that passes is asked of
//// the guilds service, whose store judges the rank's rights and the tabs' content under the
//// guild's lock (`genesis_prime/platform/guilds/guild_bank_change`).
////
//// ```
//// 0x473 bags ──▶ bank: the stack is held as named, may be given to another account, does not
////                      run out and is not offered in a trade
//// 0x473 bank ──▶ bags: the item is in a loaded tab; a free slot, or the named one empty or
////                      holding a stack that takes it
//// 0x471:               the item is in a loaded tab
//// ```

import genesis_prime/character/guild/guild_bank
import genesis_prime/character/item/giving
import genesis_prime/character/item/inventory
import genesis_prime/character/item/item_placement
import genesis_prime/data/message/guild_bank_bag_move.{type GuildBankBagMove}
import genesis_prime/data/message/guild_bank_item_move.{type GuildBankItemMove}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/guilds/guild_bank_change
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/item/reward_property.{type ItemAllowances}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// What a move is checked against. `loaded` is what each loaded tab holds, by tab and guid,
/// `tabs` how many tabs the guild has, `allowed` what the account may give and `offered` the
/// guids of the stacks in an open trade.
pub type Holds {
  Holds(
    tables: table_store.Tables,
    items: List(HeldItem),
    loaded: Dict(Int, Dict(Int, HeldItem)),
    tabs: Int,
    allowed: ItemAllowances,
    offered: Set(Int),
    now_unix_ms: Int,
  )
}

/// A move to ask of the service, with what the tables say of its item, and the lines to log
/// about what the client sent.
pub type Asked {
  Asked(
    move: store.BankItemMove,
    limits: store.BankItemLimits,
    notes: List(String),
  )
}

/// The move a 0x473 asks, out of the bags when it leaves them and into them when it goes to
/// them, else the result it is refused with.
pub fn bag_move(
  message message: GuildBankBagMove,
  holds holds: Holds,
) -> Result(Asked, GuildResult) {
  case message.source.location, message.destination.location {
    source, destination
      if source == inventory.in_bags && destination != inventory.in_bags
    -> deposit(message, holds)
    source, destination
      if source != inventory.in_bags && destination == inventory.in_bags
    -> withdrawal(message, holds)
    _, _ -> Error(guild_result.UnableToProcess)
  }
}

/// The move a 0x471 asks, inside the bank, else the result it is refused with.
pub fn bank_move(
  message message: GuildBankItemMove,
  holds holds: Holds,
) -> Result(Asked, GuildResult) {
  use from <- result.try(place(message.source, holds))
  use to <- result.try(place(message.destination, holds))
  use item <- result.try(in_tab(holds, from, message.item_guid))
  asked(
    holds,
    item.item2_id,
    store.WithinBank(
      item_guid: item.item_guid,
      from:,
      to:,
      count: message.count,
      onto_guid: case message.destination_item_guid {
        0 -> None
        guid -> Some(guid)
      },
    ),
  )
}

fn deposit(
  message: GuildBankBagMove,
  holds: Holds,
) -> Result(Asked, GuildResult) {
  use held <- result.try(
    case item_lookup.held_at(items: holds.items, place: message.source) {
      Ok(item) if item.item_guid == message.bag_item_guid -> Ok(item)
      Ok(_) | Error(Nil) -> Error(guild_result.BankItemMoved)
    },
  )
  use to <- result.try(place(message.destination, holds))
  let given =
    giving.may_give(
      tables: holds.tables,
      allowed: holds.allowed,
      item2_id: held.item2_id,
      item_flags: held.words.item_flags,
      worn_bag: False,
      same_account: False,
    )
  use <- bool.guard(
    given != Ok(True)
      || held.words.expires_at_unix_ms != None
      || set.contains(holds.offered, held.item_guid),
    Error(guild_result.CannotDepositBankItem),
  )
  // A deposit's Item2 field is that of the item at the destination, 0 for none
  // (`0x14057f0b0`).
  let there =
    dict.get(holds.loaded, to.tab)
    |> result.try(fn(items) {
      item_lookup.held_at(items: dict.values(items), place: message.destination)
    })
    |> result.map(fn(item) { item.item2_id.value })
    |> result.unwrap(0)
  asked(holds, held.item2_id, store.FromBag(held:, count: message.count, to:))
  |> result.map(noted(_, message, there))
}

/// The server reads its own items, and logs a 0x473 whose Item2 field is not `expected`.
fn noted(asked: Asked, message: GuildBankBagMove, expected: Int) -> Asked {
  case message.item_id == expected {
    True -> asked
    False ->
      Asked(..asked, notes: [
        "0x0473 names the Item2 id "
        <> int.to_string(message.item_id)
        <> " where the server reads "
        <> int.to_string(expected),
      ])
  }
}

fn withdrawal(
  message: GuildBankBagMove,
  holds: Holds,
) -> Result(Asked, GuildResult) {
  use from <- result.try(place(message.source, holds))
  use bank <- result.try(in_tab(holds, from, message.bank_item_guid))
  use size <- result.try(
    inventory.size(items: holds.items, tables: holds.tables)
    |> result.replace_error(guild_result.UnableToProcess),
  )
  use #(bag_index, onto) <- result.try(case message.any_free_slot {
    0 -> named_slot(holds, bank, message.destination, size)
    _ ->
      inventory.empty_slots(
        items: holds.items,
        location: inventory.in_bags,
        size:,
      )
      |> list.first
      |> result.map(fn(slot) { #(slot, None) })
      |> result.replace_error(guild_result.CannotWithdrawBankItem)
  })
  asked(
    holds,
    bank.item2_id,
    store.ToBag(
      item_guid: bank.item_guid,
      from:,
      count: message.count,
      bag_index:,
      onto:,
    ),
  )
  |> result.map(noted(_, message, bank.item2_id.value))
}

/// The bag slot the client named, with the stack it holds: one of the same item with room,
/// which is no soulbound, refundable or expiring one, or none.
fn named_slot(
  holds: Holds,
  bank: HeldItem,
  place: ItemPlace,
  size: Int,
) -> Result(#(Int, Option(HeldItem)), GuildResult) {
  let bag_index = place.bag_index
  use <- bool.guard(
    bag_index < 0 || bag_index >= size,
    Error(guild_result.UnableToProcess),
  )
  case item_lookup.held_at(items: holds.items, place:) {
    Error(Nil) -> Ok(#(bag_index, None))
    Ok(stack) -> {
      use limit <- result.try(stack_limit(holds, bank.item2_id))
      let takes =
        stack.item2_id == bank.item2_id
        && stack.stack_count < limit
        && !item_property.is_soulbound(item_flags: stack.words.item_flags)
        && stack.words.expires_at_unix_ms == None
        && item_refund.joinable(
          first: bank.words,
          second: stack.words,
          now_unix_ms: holds.now_unix_ms,
        )
      case takes {
        True -> Ok(#(bag_index, Some(stack)))
        False -> Error(guild_result.CannotWithdrawBankItem)
      }
    }
  }
}

/// The slot of the bank a message's place names.
fn place(
  place: ItemPlace,
  holds: Holds,
) -> Result(store.BankPlace, GuildResult) {
  guild_bank_change.place(
    location: place.location,
    slot: place.bag_index,
    tabs: list.take([0, 1, 2, 3, 4], holds.tabs),
    slots: guild_bank.tab_slots(tables: holds.tables),
  )
}

/// The item `guid` of the loaded tab the place is of.
fn in_tab(
  holds: Holds,
  place: store.BankPlace,
  guid: Int,
) -> Result(HeldItem, GuildResult) {
  dict.get(holds.loaded, place.tab)
  |> result.try(dict.get(_, guid))
  |> result.replace_error(guild_result.BankItemMoved)
}

fn stack_limit(holds: Holds, item2_id: Item2Id) -> Result(Int, GuildResult) {
  item_placement.stack_limit(tables: holds.tables, item2_id:)
  |> result.replace_error(guild_result.UnableToProcess)
}

fn asked(
  holds: Holds,
  item2_id: Item2Id,
  move: store.BankItemMove,
) -> Result(Asked, GuildResult) {
  use stack <- result.map(stack_limit(holds, item2_id))
  let daily = guild_bank.daily_limits(tables: holds.tables)
  Asked(move:, limits: store.BankItemLimits(stack:, daily:), notes: [])
}
