//// What the client asked of the player's character in the world, read from its
//// bytes into typed values: chat and whispers, the fanfare of a level, the
//// ability builder's save, the talk to a unit, the quest messages, the turn-in,
//// the inventory messages and the vendor's trade. The character's rules take
//// these values and never the bytes.
////
//// The values are made by `genesis_prime/game/intent`, which reads a message's
//// bytes and holds the one list of who takes each message.

import genesis_prime/game/chat
import genesis_prime/game/interaction
import genesis_prime/game/inventory
import genesis_prime/game/quest
import genesis_prime/game/vendor_sale
import genesis_prime/message/action_set_save.{type ActionSetSave}
import genesis_prime/message/quest_turn_in.{type QuestTurnIn}
import genesis_prime/message/replay_level_up.{type ReplayLevelUp}
import genesis_prime/message/vendor_buyback.{type VendorBuyback}
import genesis_prime/message/vendor_purchase.{type VendorPurchase}

/// A message the character takes, with what it says.
pub type Intent {
  /// 0x01C3 or 0x01D4.
  Chat(asked: chat.Asked)
  /// 0x07A5, the request for the fanfare of a level.
  LevelUpReplayed(asked: ReplayLevelUp)
  /// 0x00B1, the ability builder's save.
  ActionSetSaved(save: ActionSetSave)
  /// 0x07EA or 0x0356.
  Interaction(asked: interaction.Asked)
  /// One of the six quest messages.
  Quest(asked: quest.Asked)
  /// 0x035D.
  QuestTurnedIn(turn_in: QuestTurnIn)
  /// 0x0182, 0x017D or 0x0149.
  Inventory(asked: inventory.Asked)
  /// 0x00BE, the buy from the open vendor.
  Purchase(buy: VendorPurchase)
  /// 0x00BB, the buy back from the open vendor.
  BuyBack(back: VendorBuyback)
  /// 0x0166 or 0x0167, the sale to the open vendor.
  Sale(asked: vendor_sale.Asked)
}
