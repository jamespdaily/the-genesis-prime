//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `item_store`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/store_catalog_request.{
  type StoreCatalogRequest,
}
import genesis_prime/data/message/store_history_request.{
  type StoreHistoryRequest,
}
import genesis_prime/data/message/store_purchase.{type StorePurchase}
import genesis_prime/data/message/store_purchase_for_character.{
  type StorePurchaseForCharacter,
}

/// A message the feature takes, with what it says.
pub type ItemStoreAsked {
  /// 0x082D: the client asks for the store catalog, after its login and when
  /// the store window asks again, with the language number of its text file.
  StoreCatalogRequest(message: StoreCatalogRequest)
  /// 0x082A: the client buys one store offer for its own character.
  StorePurchase(message: StorePurchase)
  /// 0x0828: the client buys one store offer for another character, named by
  /// its ids or by its name.
  StorePurchaseForCharacter(message: StorePurchaseForCharacter)
  /// 0x082E: the client asks for the account's purchase history, each time the
  /// store's History opens.
  StoreHistoryRequest(message: StoreHistoryRequest)
}
