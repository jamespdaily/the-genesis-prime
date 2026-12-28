//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `costume`: one variant for each message
//// whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/costume_look_forget_request.{
  type CostumeLookForgetRequest,
}
import genesis_prime/data/message/costume_look_unlock_request.{
  type CostumeLookUnlockRequest,
}
import genesis_prime/data/message/costume_save_request.{type CostumeSaveRequest}
import genesis_prime/data/message/costume_wear_request.{type CostumeWearRequest}

/// A message the feature takes, with what it says.
pub type CostumeAsked {
  /// 0x0255: the client's save of one costume: its index, its kind (0 the
  /// player's own, 1 a mannequin's), the mannequin's decor id, the seven
  /// pieces, the mask of the shown slots and whether to pay in service tokens.
  CostumeSaveRequest(message: CostumeSaveRequest)
  /// 0x0256: the client wears a costume: its index, -1 as 32 bits for none.
  CostumeWearRequest(message: CostumeWearRequest)
  /// 0x090F: the client unlocks the look of a held item: the item's place.
  CostumeLookUnlockRequest(message: CostumeLookUnlockRequest)
  /// 0x038B: the client forgets an unlocked look: its Item2 id.
  CostumeLookForgetRequest(message: CostumeLookForgetRequest)
}
