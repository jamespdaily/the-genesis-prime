//// What the store tests that follow a stack from place to place share: a login's read of the
//// stack at a place, a write of the items, a move, and a crafted item's values.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{type HeldItem}
import gleam/list
import platform/store/account_store_support
import support/mail_store_support.{type Cast}

/// The stack `character_id` is loaded with at this place.
pub fn loaded_at(
  cast cast: Cast,
  character_id character_id: Int,
  location location: Int,
  bag_index bag_index: Int,
) -> HeldItem {
  let held =
    account_store_support.held_by(
      store: cast.store,
      account: cast.account,
      character_id: store.character_id(character_id),
    )
  let assert Ok(item) =
    list.find(held, fn(item) {
      item.location == location && item.bag_index == bag_index
    })
    as "the stack is loaded at its place"
  item
}

/// What the store answers a write of the items that it saves.
pub fn items(
  cast cast: Cast,
  request request: store.ItemsRequest,
) -> store.ItemsAnswer {
  let assert store.ForItems(answer) =
    account_store_support.ask(store: cast.store, request: store.Items(request:))
  assert answer != store.ItemsNotSaved as "the write is saved"
  answer
}

/// The epoch of a new login of `character_id`.
pub fn epoch(
  cast cast: Cast,
  character_id character_id: Int,
) -> store.SessionEpoch {
  account_store_support.login_epoch(
    store: cast.store,
    account: cast.account,
    character_id: store.character_id(character_id),
  )
}

/// Moves the stack `item` of `mine` to the place.
pub fn moved(
  cast cast: Cast,
  item item: HeldItem,
  location location: Int,
  bag_index bag_index: Int,
) -> Nil {
  let _ =
    items(
      cast:,
      request: store.MoveItems(
        account_id: cast.account,
        character_id: store.character_id(cast.mine),
        session_epoch: epoch(cast:, character_id: cast.mine),
        moves: [
          store.ItemMove(
            item_guid: item.item_guid,
            from: store.ItemPlace(
              location: item.location,
              bag_index: item.bag_index,
            ),
            to: store.ItemPlace(location:, bag_index:),
            flags_set: 0,
          ),
        ],
      ),
    )
  Nil
}

/// The values of an item `maker` crafted, every one of them unlike its default. The store
/// reads no item table, so the core is any item's number.
pub fn crafted(maker maker: Int) -> store.Crafted {
  store.Crafted(
    core_item2_id: Item2Id(84_107),
    property_ids: [32, 5, 0, 0, 0],
    charges: [1, -4, 0, 0, 0],
    charge_step: 32,
    split: 255,
    crafter_character_id: maker,
  )
}
