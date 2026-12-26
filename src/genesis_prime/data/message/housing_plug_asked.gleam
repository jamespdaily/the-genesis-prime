//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `housing_plug`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/housing_door_use.{type HousingDoorUse}
import genesis_prime/data/message/housing_plug_update.{type HousingPlugUpdate}
import genesis_prime/data/message/housing_vendor_list_request.{
  type HousingVendorListRequest,
}

/// A message the feature takes, with what it says.
pub type HousingPlugAsked {
  /// 0x0525: asks for a vendor list of a residence; kind 0 is the plug list the
  /// Landscape window asks for (opcode.0x525).
  HousingVendorListRequest(message: HousingVendorListRequest)
  /// 0x052F: the player used a house door: the residence the door belongs to,
  /// which does not say which of its two doors was used (opcode.0x52f).
  HousingDoorUse(message: HousingDoorUse)
  /// 0x0510: a change of a plot's plug: the residence, the plot's
  /// HousingPlotInfo id, the plug, the facing, 32 bits the client leaves 0, the
  /// operation (1 places or replaces, 2 removes, 4 pays into a plug) and five
  /// contributions of 20 bytes, whose first four are each cost row's price
  /// (opcode.0x510).
  HousingPlugUpdate(message: HousingPlugUpdate)
}
