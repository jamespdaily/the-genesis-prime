//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `rune_slots`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/rune_install_request.{type RuneInstallRequest}
import genesis_prime/data/message/rune_slot_add_request.{type RuneSlotAddRequest}
import genesis_prime/data/message/rune_slot_clear_request.{
  type RuneSlotClearRequest,
}
import genesis_prime/data/message/rune_slot_reroll_request.{
  type RuneSlotRerollRequest,
}

/// A message the feature takes, with what it says.
pub type RuneSlotsAsked {
  /// 0x085B: the client puts runes into the slots of a held item: the item and
  /// the list of its slots in order from the first, which may be shorter than
  /// they are, the rune's Item2 id for each and 0 for an empty slot.
  RuneInstallRequest(message: RuneInstallRequest)
  /// 0x0859: the client adds a rune slot to a held item: the item, whether an
  /// element was chosen and that element.
  RuneSlotAddRequest(message: RuneSlotAddRequest)
  /// 0x085A: the client takes the rune out of a slot: the item, the slot
  /// counted from 0, whether to recover the rune and whether to pay with
  /// service tokens.
  RuneSlotClearRequest(message: RuneSlotClearRequest)
  /// 0x085C: the client rerolls the type of an empty slot: the item, the slot
  /// counted from 0 and the chosen element, 0 for a random one.
  RuneSlotRerollRequest(message: RuneSlotRerollRequest)
}
