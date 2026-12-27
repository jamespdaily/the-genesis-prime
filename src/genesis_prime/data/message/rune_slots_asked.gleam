//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `rune_slots`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/rune_install_request.{type RuneInstallRequest}

/// A message the feature takes, with what it says.
pub type RuneSlotsAsked {
  /// 0x085B: the client puts runes into the slots of a held item: the item and
  /// the list of its slots in order from the first, which may be shorter than
  /// they are, the rune's Item2 id for each and 0 for an empty slot.
  RuneInstallRequest(message: RuneInstallRequest)
}
