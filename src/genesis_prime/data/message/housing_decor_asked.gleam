//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `housing_decor`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/housing_decor_item_use.{
  type HousingDecorItemUse,
}
import genesis_prime/data/message/housing_decor_update.{type HousingDecorUpdate}

/// A message the feature takes, with what it says.
pub type HousingDecorAsked {
  /// 0x050B: every change of decor the player makes: the operation (0 buys, 1
  /// changes, 2 destroys), a 32-bit count, the decor, then one bit for each
  /// that says whether a colour is paid with service tokens (opcode.0x50b).
  HousingDecorUpdate(message: HousingDecorUpdate)
  /// 0x04E7: the player used a decor item from the bags, to turn it into decor
  /// in the crate: the item's GUID (opcode.0x4e7).
  HousingDecorItemUse(message: HousingDecorItemUse)
}
