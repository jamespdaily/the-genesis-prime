//// The store's rows of items as the items they hold, for the statements of
//// `genesis_prime/platform/store/worker`: a stack a statement made, its refund, and what a
//// crafted item keeps (the crafted_item table) and the rune slots of an item whose slots or
//// runes were changed (the item_runes table). Also a row of the account's currencies as the
//// total it holds, which `genesis_prime/platform/store/item_store_requests` reads too.

import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{type HeldItem, HeldItem, ItemWords}
import gleam/list
import gleam/option.{type Option, None, Some}

/// What a row holds of an item's runes: the columns of its item_runes row, which are all set,
/// or all NULL for an item whose slots and runes were never changed, as the left join gives
/// them.
pub fn runes(
  slot_word slot_word: Option(Int),
  rune_item_ids rune_item_ids: Option(List(Int)),
) -> Option(store.ItemRunes) {
  case slot_word, rune_item_ids {
    Some(slot_word), Some(rune_item_ids) ->
      Some(store.ItemRunes(slot_word:, rune_item_ids:))
    _, _ -> None
  }
}

/// What a row holds of a crafted item: the columns of its crafted_item row, which are all set,
/// or all NULL for an item no one crafted, as the left join gives them.
pub fn crafted(
  core_item2_id core_item2_id: Option(Int),
  property_ids property_ids: Option(List(Int)),
  charges charges: Option(List(Int)),
  charge_step charge_step: Option(Int),
  split split: Option(Int),
  crafter_character_id crafter_character_id: Option(Int),
) -> Option(store.Crafted) {
  case
    core_item2_id,
    property_ids,
    charges,
    charge_step,
    split,
    crafter_character_id
  {
    Some(core),
      Some(property_ids),
      Some(charges),
      Some(charge_step),
      Some(split),
      Some(crafter_character_id)
    ->
      Some(store.Crafted(
        core_item2_id: Item2Id(core),
        property_ids:,
        charges:,
        charge_step:,
        split:,
        crafter_character_id:,
      ))
    _, _, _, _, _, _ -> None
  }
}

/// The crafted_item rows of the stacks a statement makes, as one list for each column in the
/// stacks' order, which its parallel `unnest` lists take. `property_ids` and `charges` hold
/// five values for each stack, one stack's after the other's. A row is matched to its stack by
/// the stack's place.
pub type CraftedLists {
  CraftedLists(
    locations: List(Int),
    bag_indexes: List(Int),
    core_item2_ids: List(Int),
    property_ids: List(Int),
    charges: List(Int),
    charge_steps: List(Int),
    splits: List(Int),
    crafter_character_ids: List(Int),
  )
}

/// The crafted stacks among those `placed` makes.
pub fn crafted_lists(placed placed: List(store.Placed)) -> CraftedLists {
  let made =
    list.flat_map(placed, fn(one) {
      list.filter_map(one.make, fn(stack) {
        stack.words.crafted
        |> option.map(fn(crafted) { #(stack, crafted) })
        |> option.to_result(Nil)
      })
    })
  let #(stacks, crafted) = list.unzip(made)
  CraftedLists(
    locations: list.map(stacks, fn(stack) { stack.location }),
    bag_indexes: list.map(stacks, fn(stack) { stack.bag_index }),
    core_item2_ids: list.map(crafted, fn(kept) { kept.core_item2_id.value }),
    property_ids: list.flat_map(crafted, fn(kept) { kept.property_ids }),
    charges: list.flat_map(crafted, fn(kept) { kept.charges }),
    charge_steps: list.map(crafted, fn(kept) { kept.charge_step }),
    splits: list.map(crafted, fn(kept) { kept.split }),
    crafter_character_ids: list.map(crafted, fn(kept) {
      kept.crafter_character_id
    }),
  )
}

/// The stack a statement made, from the columns it returns (a row of a statement that made none
/// has them all `None`, and is no stack).
pub fn made_item(
  item_guid item_guid: Option(Int),
  item2_id item2_id: Option(Int),
  location location: Option(Int),
  bag_index bag_index: Option(Int),
  stack_count stack_count: Option(Int),
  random_stats random_stats: Option(Int),
  charges charges: Option(Int),
  item_flags item_flags: Option(Int),
  expires_at_unix_ms expires_at_unix_ms: Option(Int),
  crafted crafted: Option(store.Crafted),
) -> Result(HeldItem, Nil) {
  case
    item_guid,
    item2_id,
    location,
    bag_index,
    stack_count,
    random_stats,
    charges,
    item_flags
  {
    Some(item_guid),
      Some(item2_id),
      Some(location),
      Some(bag_index),
      Some(stack_count),
      Some(random_stats),
      Some(charges),
      Some(item_flags)
    ->
      Ok(HeldItem(
        item_guid:,
        item2_id: Item2Id(item2_id),
        location:,
        bag_index:,
        stack_count:,
        words: ItemWords(
          random_stats:,
          charges:,
          item_flags:,
          expires_at_unix_ms:,
          refund: None,
          durability_lost: 0,
          crafted:,
          runes: None,
        ),
      ))
    _, _, _, _, _, _, _, _ -> Error(Nil)
  }
}

/// The stack of the Item2 `item2_id` a purchase or a move out made, with its refund, from the
/// columns of the row the statement returned for it; no stack when the row is the one with none
/// made. (`made_item` is for the statements whose stacks carry no refund.)
pub fn made_with_refund(
  item2_id item2_id: Item2Id,
  item_guid item_guid: Option(Int),
  location location: Option(Int),
  bag_index bag_index: Option(Int),
  stack_count stack_count: Option(Int),
  random_stats random_stats: Option(Int),
  charges charges: Option(Int),
  item_flags item_flags: Option(Int),
  expires_at_unix_ms expires_at_unix_ms: Option(Int),
  refund_until_unix_ms refund_until_unix_ms: Option(Int),
  refund_unit_price refund_unit_price: Option(Int),
  refund_currency_type_id refund_currency_type_id: Option(Int),
  durability_lost durability_lost: Int,
  crafted crafted: Option(store.Crafted),
  runes runes: Option(store.ItemRunes),
) -> Result(HeldItem, Nil) {
  case
    item_guid,
    location,
    bag_index,
    stack_count,
    random_stats,
    charges,
    item_flags
  {
    Some(item_guid),
      Some(location),
      Some(bag_index),
      Some(stack_count),
      Some(random_stats),
      Some(charges),
      Some(item_flags)
    ->
      Ok(HeldItem(
        item_guid:,
        item2_id:,
        location:,
        bag_index:,
        stack_count:,
        words: ItemWords(
          random_stats:,
          charges:,
          item_flags:,
          expires_at_unix_ms:,
          refund: refund_of(
            until_unix_ms: refund_until_unix_ms,
            unit_price: refund_unit_price,
            currency_type_id: refund_currency_type_id,
          ),
          durability_lost:,
          crafted:,
          runes:,
        ),
      ))
    _, _, _, _, _, _, _ -> Error(Nil)
  }
}

/// The refund a row holds: the three columns are all set or all empty (the table's
/// `character_item_refund_is_whole`), and a stack with none has no refund.
pub fn refund_of(
  until_unix_ms until_unix_ms: Option(Int),
  unit_price unit_price: Option(Int),
  currency_type_id currency_type_id: Option(Int),
) -> Option(store.Refund) {
  case until_unix_ms, unit_price, currency_type_id {
    Some(until_unix_ms), Some(unit_price), Some(currency_type_id) ->
      Some(store.Refund(until_unix_ms:, unit_price:, currency_type_id:))
    _, _, _ -> None
  }
}

/// The total one row of the account's currencies holds.
pub fn held_account_currency(
  row: sql.LoadAccountCurrenciesRow,
) -> store.HeldAccountCurrency {
  store.HeldAccountCurrency(
    account_currency_type_id: row.account_currency_type_id,
    amount: row.amount,
  )
}
