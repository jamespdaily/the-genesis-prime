//// What the client asked of the player's character in the world, read from its
//// bytes into typed values: chat and whispers, the fanfare of a level, the
//// ability builder's save, the talk to a unit, the quest messages, the turn-in,
//// the inventory messages, the moves of crafting material, the vendor's trade, the learn of a tradeskill, the info request and the
//// add of an ignore or rival entry, the group requests and the unlock of a path. The character's rules take
//// these values and never the bytes.
////
//// The values are made by `genesis_prime/connection/intent`, which reads a message's
//// bytes and holds the one list of who takes each message.

import genesis_prime/character/chat/chat
import genesis_prime/character/friendship/friendship
import genesis_prime/character/group/group
import genesis_prime/character/interaction
import genesis_prime/character/item/inventory
import genesis_prime/character/item/satchel_move
import genesis_prime/character/keys/keys
import genesis_prime/character/mail/mail
import genesis_prime/character/quest/quest
import genesis_prime/character/support/report
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/message/account_item_take_request.{
  type AccountItemTakeRequest,
}
import genesis_prime/data/message/action_set_save.{type ActionSetSave}
import genesis_prime/data/message/action_set_switch_request.{
  type ActionSetSwitchRequest,
}
import genesis_prime/data/message/amp_reset_request.{type AmpResetRequest}
import genesis_prime/data/message/auction_asked.{type AuctionAsked}
import genesis_prime/data/message/chair_sit_request.{type ChairSitRequest}
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/conversion_asked.{type ConversionAsked}
import genesis_prime/data/message/emote_request.{type EmoteRequest}
import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/message/flight_purchase_request.{
  type FlightPurchaseRequest,
}
import genesis_prime/data/message/friend_window_asked.{type FriendWindowAsked}
import genesis_prime/data/message/generic_unlock_request.{
  type GenericUnlockRequest,
}
import genesis_prime/data/message/guild_bank_asked.{type GuildBankAsked}
import genesis_prime/data/message/guild_bank_tab_request.{
  type GuildBankTabRequest,
}
import genesis_prime/data/message/guild_invite_response
import genesis_prime/data/message/guild_operation_request.{
  type GuildOperationRequest,
}
import genesis_prime/data/message/guild_register
import genesis_prime/data/message/housing_decor_asked.{type HousingDecorAsked}
import genesis_prime/data/message/housing_plug_asked.{type HousingPlugAsked}
import genesis_prime/data/message/housing_visit_asked.{type HousingVisitAsked}
import genesis_prime/data/message/instance_asked.{type InstanceAsked}
import genesis_prime/data/message/item_salvage_request.{type ItemSalvageRequest}
import genesis_prime/data/message/item_store_asked.{type ItemStoreAsked}
import genesis_prime/data/message/market_asked.{type MarketAsked}
import genesis_prime/data/message/path_change_request.{type PathChangeRequest}
import genesis_prime/data/message/path_place_request.{type PathPlaceRequest}
import genesis_prime/data/message/path_unlock_request.{type PathUnlockRequest}
import genesis_prime/data/message/quest_turn_in.{type QuestTurnIn}
import genesis_prime/data/message/random_roll_request.{type RandomRollRequest}
import genesis_prime/data/message/repair_asked.{type RepairAsked}
import genesis_prime/data/message/rune_slots_asked.{type RuneSlotsAsked}
import genesis_prime/data/message/take_loot.{type TakeLoot}
import genesis_prime/data/message/trade_asked.{type TradeAsked}
import genesis_prime/data/message/vendor_buyback.{type VendorBuyback}
import genesis_prime/data/message/vendor_purchase.{type VendorPurchase}
import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/data/table/id.{type TradeskillId}
import genesis_prime/platform/channels/channel_rule
import gleam/option.{type Option}

/// What the talent window asks.
pub type TalentAsked {
  TalentPick(tradeskill_id: TradeskillId, tier_index: Int, bonus_id: Int)
  TalentReset(tradeskill_id: TradeskillId)
}

/// A message the character takes, with what it says.
pub type Intent {
  /// 0x01C3 or 0x01D4.
  Chat(asked: chat.Asked)
  /// 0x00B1, the ability builder's save.
  ActionSetSaved(save: ActionSetSave)
  /// 0x0174, the ability builder's set arrows.
  ActionSetSwitched(request: ActionSetSwitchRequest)
  /// 0x0151, the ability builder's request to reset the AMPs of an action set.
  AmpReset(request: AmpResetRequest)
  /// 0x07EA or 0x0356.
  Interaction(asked: interaction.Asked)
  /// One of the six quest messages.
  Quest(asked: quest.Asked)
  /// 0x035D.
  QuestTurnedIn(turn_in: QuestTurnIn)
  /// 0x0182, 0x017D or 0x0149.
  Inventory(asked: inventory.Asked)
  /// 0x012A or 0x0184, the move of crafting material into or out of the supply satchel.
  SatchelMove(asked: satchel_move.Asked)
  /// 0x00BE, the buy from the open vendor.
  Purchase(buy: VendorPurchase)
  /// 0x014F, the take of one loot entry.
  LootTake(take: TakeLoot)
  /// 0x01AD, the take of all loot in range.
  LootVacuum
  /// 0x00BB, the buy back from the open vendor.
  BuyBack(back: VendorBuyback)
  /// 0x0166 or 0x0167, the sale to the open vendor.
  Sale(asked: vendor_sale.Asked)
  /// 0x0857, the learn of the tradeskill `learn`, dropping `replaced` (none when the client
  /// sent 0).
  TradeskillLearn(learn: TradeskillId, replaced: Option(TradeskillId))
  /// A pick or a reset of crafting talents, 0x084E or 0x0858
  /// (genesis_prime/character/tradeskill/talents).
  Talent(asked: TalentAsked)
  /// 0x0851, 0x084A or 0x084D: the start, an additive or the abandon of a grid craft.
  GridCraft(asked: grid_craft.Asked)
  /// 0x0597, the request for a character's name, faction, class, path, level and online state.
  Info(asked: CharacterInfoRequest)
  /// 0x0959, the /who search.
  Who(request: WhoRequest)
  /// 0x03B4, the add of a character to the ignore or rival list by name, and 0x03C1 and 0x03C2,
  /// the removal of an entry by identity and by name.
  Friendship(asked: friendship.Asked)
  /// What the client asks of the friends window beyond the entries, forwarded by the unit: the
  /// zones of friends, or a note set by name.
  FriendWindow(asked: FriendWindowAsked)
  /// One of the seven group requests (0x0416, 0x0422, 0x041A, 0x042B, 0x0428, 0x0446,
  /// 0x0453).
  Group(asked: group.Asked)
  /// The client's join, leave or member list of a chat channel (0x01BA, 0x01BE, 0x01D2).
  Channel(asked: channel_rule.Request)
  /// The client's request to register a guild at a registrar (0x0481).
  GuildRegister(register: guild_register.GuildRegister)
  /// The client's guild operation request (0x04B1).
  GuildOperation(request: GuildOperationRequest)
  /// The client's guild operation with a bank tab's text (0x04B3).
  GuildBankTab(request: GuildBankTabRequest)
  /// The client's answer to a guild invite (0x0490).
  GuildInviteResponse(response: guild_invite_response.GuildInviteResponse)
  /// One of the player trade's messages.
  Trade(asked: TradeAsked)
  /// The client's money move between its character and its guild's bank.
  GuildBank(asked: GuildBankAsked)
  /// 0x014C, the repair at the open vendor.
  Repair(asked: RepairAsked)
  /// 0x085B, 0x0859, 0x085A and 0x085C: runes put into an item's slots, and a slot added,
  /// emptied or rerolled.
  RuneSlots(asked: RuneSlotsAsked)
  /// 0x00D7, a resource conversion (genesis_prime/character/item/conversion).
  Conversion(asked: ConversionAsked)
  /// One of the commodity exchange's messages.
  Market(asked: MarketAsked)
  /// One of the auction house's messages.
  Auction(asked: AuctionAsked)
  /// The item store's catalog request, purchases and history request.
  ItemStore(asked: ItemStoreAsked)
  /// 0x050B, the change of decor, or 0x04E7, the use of a decor item from the bags.
  Decor(asked: HousingDecorAsked)
  /// 0x0510, the change of a plot's plug, or 0x0525, the ask for its list.
  HousingPlug(asked: HousingPlugAsked)
  /// A way to another player's home, or the way back to one's own (`opcode.0x531`,
  /// `opcode.0x52e`).
  HousingVisit(asked: HousingVisitAsked)
  Instance(asked: InstanceAsked)
  /// One of the group finder's messages.
  Finder(asked: FinderAsked)
  /// 0x0168, the send of a mail, 0x0122, the open of mails and 0x011E, the delete of mails.
  Mail(asked: mail.Asked)
  /// 0x0830, the bug report, 0x0833, the suggestion, and 0x06C5, the report of a player.
  Report(asked: report.Asked)
  /// 0x0570, the request for a key set, 0x056F, the save of one, and 0x0571, the choice of the
  /// set in use.
  Keys(asked: keys.Asked)
  /// 0x078F, the claim of the daily login rewards (its body is empty).
  DailyLogin
  /// 0x07CE, the claim of one reward track milestone: the id of the reward the track holds for it
  /// and the choice index.
  RewardTrackClaim(reward_id: Int, choice_index: Int)
  /// 0x078E, the choice of the title the player shows (0 shows none).
  TitleShowRequest(title_id: Int)
  /// 0x0400, the use of the generic unlock of the held item at a place.
  GenericUnlock(request: GenericUnlockRequest)
  /// 0x00C5, the player's choice about a challenge of the Challenge log.
  ChallengeChoice(challenge_id: Int, choice: Int)
  /// 0x015E, the salvage of the held item at a place (a loot bag opens to its recorded contents).
  ItemSalvage(request: ItemSalvageRequest)
  /// 0x06BD, the unlock of a path in the path window (the path is the message's 3 bits).
  PathUnlock(request: PathUnlockRequest)
  /// 0x06B2, the change of the active path in the path window (the path is the message's 3 bits,
  /// and the flag is 1 when the player pays to skip the cooldown).
  PathChange(request: PathChangeRequest)
  /// 0x00F3, the claim of a place of a path mission.
  PathPlace(request: PathPlaceRequest)
  /// 0x0839, the take of one entry of the account inventory (the entry's id is the message's).
  AccountItemTake(request: AccountItemTakeRequest)
  /// 0x07CC, the request for the reward rotation of one content type (0 to 6).
  RewardRotationAsked(content_type: Int)
  /// 0x071B, the random roll the slash commands random and roll ask for (the bounds are the
  /// message's, and the identity and result it carries are not taken).
  Roll(request: RandomRollRequest)
  /// 0x00FF, the purchase of a taxi flight or a shuttle ride: the ids of the TaxiRoute rows of the
  /// chain the client found.
  FlightPurchase(request: FlightPurchaseRequest)
  /// 0x014E, the request to sit in the chair a click named: the rule reads the unit's picture,
  /// its life and what the client controls.
  ChairSit(request: ChairSitRequest)
  /// 0x037E, the emote the player plays or ends (the sit emote and the stand-up are the ones the
  /// rule answers).
  Emote(request: EmoteRequest)
}
