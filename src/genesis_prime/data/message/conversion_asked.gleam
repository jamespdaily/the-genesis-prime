//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `conversion`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/resource_convert.{type ResourceConvert}

/// A message the feature takes, with what it says.
pub type ConversionAsked {
  /// 0x00D7: the client converts a resource: the ResourceConversion id, the
  /// amount of the source to spend, sent as typed, and the guid of the item
  /// sold to a turn-in vendor, 0 in every other case.
  ResourceConvert(message: ResourceConvert)
}
