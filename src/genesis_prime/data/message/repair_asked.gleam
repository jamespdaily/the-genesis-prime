//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `repair`: one variant for each message
//// whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/vendor_repair.{type VendorRepair}

/// A message the feature takes, with what it says.
pub type RepairAsked {
  /// 0x014C: the client repairs at the open vendor: one held item, or with the
  /// guid 0 every damaged one, paid by a guild when the guild id is not 0, up
  /// to a limit.
  VendorRepair(message: VendorRepair)
}
