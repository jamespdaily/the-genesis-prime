//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `housing_decor`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/housing_decor_crate_all.{
  type HousingDecorCrateAll,
}
import genesis_prime/data/message/housing_decor_item_use.{
  type HousingDecorItemUse,
}
import genesis_prime/data/message/housing_decor_prop_report.{
  type HousingDecorPropReport,
}
import genesis_prime/data/message/housing_decor_update.{type HousingDecorUpdate}
import genesis_prime/data/message/housing_edit_mode.{type HousingEditMode}

/// A message the feature takes, with what it says.
pub type HousingDecorAsked {
  /// 0x050B: every change of decor the player makes: the operation (0 buys, 1
  /// changes, 2 destroys), a 32-bit count, the decor, then one bit for each
  /// that says whether a colour is paid with service tokens (opcode.0x50b).
  HousingDecorUpdate(message: HousingDecorUpdate)
  /// 0x04E7: the player used a decor item from the bags, to turn it into decor
  /// in the crate: the item's GUID (opcode.0x4e7).
  HousingDecorItemUse(message: HousingDecorItemUse)
  /// 0x053C: the player turned house edit mode on or off: the residence, then
  /// one bit for on; the client waits for no answer (opcode.0x53c).
  HousingEditMode(message: HousingEditMode)
  /// 0x04EC: put all placed decor of the residence in the crate (opcode.0x4ec).
  HousingDecorCrateAll(message: HousingDecorCrateAll)
  /// 0x04E6: where a decor's active prop or a house door stands, which the
  /// client reports by itself: the residence, the decor id, the
  /// HousingDecorInfo id, the state (0 loaded, 1 unloaded, 2 removed), the
  /// position and the rotation (opcode.0x4e6).
  HousingDecorPropReport(message: HousingDecorPropReport)
}
