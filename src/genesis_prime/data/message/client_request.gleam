//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// A message of the client as the server takes it: `AfterUnit` for one whose
//// entry in `schema.toml` names a feature of the character and `ForUnit` for
//// one of a feature of the unit, each given as its feature's, and a variant of
//// its own for each other. `routes` lists, for each message that names its
//// feature, the process that takes it, the feature's module and the unit facts
//// it reads.

import genesis_prime/data/message/ability_hold.{type AbilityHold}
import genesis_prime/data/message/account_item_take_request.{
  type AccountItemTakeRequest,
}
import genesis_prime/data/message/action_set_save.{type ActionSetSave}
import genesis_prime/data/message/action_set_switch_request.{
  type ActionSetSwitchRequest,
}
import genesis_prime/data/message/amp_reset_request.{type AmpResetRequest}
import genesis_prime/data/message/auction_asked.{type AuctionAsked}
import genesis_prime/data/message/bag_item_to_bank.{type BagItemToBank}
import genesis_prime/data/message/bug_report.{type BugReport}
import genesis_prime/data/message/camp_finished.{type CampFinished}
import genesis_prime/data/message/camp_request.{type CampRequest}
import genesis_prime/data/message/cancel_buff.{type CancelBuff}
import genesis_prime/data/message/cancel_cast.{type CancelCast}
import genesis_prime/data/message/cast_ability.{type CastAbility}
import genesis_prime/data/message/cast_ability_at_point.{type CastAbilityAtPoint}
import genesis_prime/data/message/cast_activate.{type CastActivate}
import genesis_prime/data/message/cast_bar_shortcut.{type CastBarShortcut}
import genesis_prime/data/message/cast_bind_point.{type CastBindPoint}
import genesis_prime/data/message/cast_objective_ability.{
  type CastObjectiveAbility,
}
import genesis_prime/data/message/chair_sit_request.{type ChairSitRequest}
import genesis_prime/data/message/challenge_choice.{type ChallengeChoice}
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/character_select_start.{
  type CharacterSelectStart,
}
import genesis_prime/data/message/chat_channel_join_request.{
  type ChatChannelJoinRequest,
}
import genesis_prime/data/message/chat_channel_kick_request.{
  type ChatChannelKickRequest,
}
import genesis_prime/data/message/chat_channel_leave_request.{
  type ChatChannelLeaveRequest,
}
import genesis_prime/data/message/chat_channel_list_request.{
  type ChatChannelListRequest,
}
import genesis_prime/data/message/chat_channel_moderator_request.{
  type ChatChannelModeratorRequest,
}
import genesis_prime/data/message/chat_channel_mute_request.{
  type ChatChannelMuteRequest,
}
import genesis_prime/data/message/chat_channel_owner_request.{
  type ChatChannelOwnerRequest,
}
import genesis_prime/data/message/chat_channel_password_request.{
  type ChatChannelPasswordRequest,
}
import genesis_prime/data/message/choose_realm.{type ChooseRealm}
import genesis_prime/data/message/choose_resurrection.{type ChooseResurrection}
import genesis_prime/data/message/client_activate_unit.{type ClientActivateUnit}
import genesis_prime/data/message/client_control_echoed.{
  type ClientControlEchoed,
}
import genesis_prime/data/message/client_default_attack.{
  type ClientDefaultAttack,
}
import genesis_prime/data/message/client_message.{type ClientMessage}
import genesis_prime/data/message/client_option.{type ClientOption}
import genesis_prime/data/message/client_set_target.{type ClientSetTarget}
import genesis_prime/data/message/client_side_interaction_result.{
  type ClientSideInteractionResult,
}
import genesis_prime/data/message/client_wrapper.{type ClientWrapper}
import genesis_prime/data/message/close_notice.{type CloseNotice}
import genesis_prime/data/message/combat_log_flag.{type CombatLogFlag}
import genesis_prime/data/message/combat_log_kinds.{type CombatLogKinds}
import genesis_prime/data/message/conversion_asked.{type ConversionAsked}
import genesis_prime/data/message/costume_asked.{type CostumeAsked}
import genesis_prime/data/message/create_character.{type CreateCharacter}
import genesis_prime/data/message/create_character_carrier.{
  type CreateCharacterCarrier,
}
import genesis_prime/data/message/daily_login_rewards_request.{
  type DailyLoginRewardsRequest,
}
import genesis_prime/data/message/dash.{type Dash}
import genesis_prime/data/message/dash_press.{type DashPress}
import genesis_prime/data/message/delete_character.{type DeleteCharacter}
import genesis_prime/data/message/dialog_responses_shown.{
  type DialogResponsesShown,
}
import genesis_prime/data/message/duel_asked.{type DuelAsked}
import genesis_prime/data/message/emote_request.{type EmoteRequest}
import genesis_prime/data/message/fell_below_floor.{type FellBelowFloor}
import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/message/flight_purchase_asked.{
  type FlightPurchaseAsked,
}
import genesis_prime/data/message/frame_time_report.{type FrameTimeReport}
import genesis_prime/data/message/friend_window_asked.{type FriendWindowAsked}
import genesis_prime/data/message/friendship_add_by_identity.{
  type FriendshipAddByIdentity,
}
import genesis_prime/data/message/friendship_add_request.{
  type FriendshipAddRequest,
}
import genesis_prime/data/message/friendship_invite_response.{
  type FriendshipInviteResponse,
}
import genesis_prime/data/message/friendship_invites_seen.{
  type FriendshipInvitesSeen,
}
import genesis_prime/data/message/friendship_remove_by_identity.{
  type FriendshipRemoveByIdentity,
}
import genesis_prime/data/message/friendship_remove_by_name.{
  type FriendshipRemoveByName,
}
import genesis_prime/data/message/friendship_set_note.{type FriendshipSetNote}
import genesis_prime/data/message/game_hello_reply.{type GameHelloReply}
import genesis_prime/data/message/generic_unlock_request.{
  type GenericUnlockRequest,
}
import genesis_prime/data/message/graphics_report.{type GraphicsReport}
import genesis_prime/data/message/group_invite.{type GroupInvite}
import genesis_prime/data/message/group_invite_response.{
  type GroupInviteResponse,
}
import genesis_prime/data/message/group_kick.{type GroupKick}
import genesis_prime/data/message/group_leave.{type GroupLeave}
import genesis_prime/data/message/group_promote.{type GroupPromote}
import genesis_prime/data/message/group_request_answer.{type GroupRequestAnswer}
import genesis_prime/data/message/group_request_join.{type GroupRequestJoin}
import genesis_prime/data/message/guild_bank_asked.{type GuildBankAsked}
import genesis_prime/data/message/guild_bank_tab_request.{
  type GuildBankTabRequest,
}
import genesis_prime/data/message/guild_invite_response.{
  type GuildInviteResponse,
}
import genesis_prime/data/message/guild_operation_request.{
  type GuildOperationRequest,
}
import genesis_prime/data/message/guild_perk_activate.{type GuildPerkActivate}
import genesis_prime/data/message/guild_register.{type GuildRegister}
import genesis_prime/data/message/guild_standard_asked.{type GuildStandardAsked}
import genesis_prime/data/message/housing_decor_asked.{type HousingDecorAsked}
import genesis_prime/data/message/housing_plug_asked.{type HousingPlugAsked}
import genesis_prime/data/message/housing_visit_asked.{type HousingVisitAsked}
import genesis_prime/data/message/impact_severity.{type ImpactSeverity}
import genesis_prime/data/message/innate_index_chosen.{type InnateIndexChosen}
import genesis_prime/data/message/input_key_set.{type InputKeySet}
import genesis_prime/data/message/input_key_set_request.{type InputKeySetRequest}
import genesis_prime/data/message/input_key_set_select.{type InputKeySetSelect}
import genesis_prime/data/message/instance_asked.{type InstanceAsked}
import genesis_prime/data/message/instance_reset_request.{
  type InstanceResetRequest,
}
import genesis_prime/data/message/instance_settings_chosen.{
  type InstanceSettingsChosen,
}
import genesis_prime/data/message/instance_settings_closed.{
  type InstanceSettingsClosed,
}
import genesis_prime/data/message/interaction_request.{type InteractionRequest}
import genesis_prime/data/message/item_delete.{type ItemDelete}
import genesis_prime/data/message/item_move.{type ItemMove}
import genesis_prime/data/message/item_salvage_request.{type ItemSalvageRequest}
import genesis_prime/data/message/item_split.{type ItemSplit}
import genesis_prime/data/message/item_store_asked.{type ItemStoreAsked}
import genesis_prime/data/message/item_use.{type ItemUse}
import genesis_prime/data/message/leave_ride_request.{type LeaveRideRequest}
import genesis_prime/data/message/login_request.{type LoginRequest}
import genesis_prime/data/message/loot_vacuum.{type LootVacuum}
import genesis_prime/data/message/mail_delete.{type MailDelete}
import genesis_prime/data/message/mail_open.{type MailOpen}
import genesis_prime/data/message/mail_pay_cod.{type MailPayCod}
import genesis_prime/data/message/mail_return.{type MailReturn}
import genesis_prime/data/message/mail_send.{type MailSend}
import genesis_prime/data/message/mail_take_all.{type MailTakeAll}
import genesis_prime/data/message/mail_take_credits.{type MailTakeCredits}
import genesis_prime/data/message/mail_take_item.{type MailTakeItem}
import genesis_prime/data/message/market_asked.{type MarketAsked}
import genesis_prime/data/message/move_speed_setting.{type MoveSpeedSetting}
import genesis_prime/data/message/network_report.{type NetworkReport}
import genesis_prime/data/message/path_change_request.{type PathChangeRequest}
import genesis_prime/data/message/path_place_request.{type PathPlaceRequest}
import genesis_prime/data/message/path_unlock_request.{type PathUnlockRequest}
import genesis_prime/data/message/pet_bar_asked.{type PetBarAsked}
import genesis_prime/data/message/ping.{type Ping}
import genesis_prime/data/message/play_character.{type PlayCharacter}
import genesis_prime/data/message/player_movement.{type PlayerMovement}
import genesis_prime/data/message/player_report.{type PlayerReport}
import genesis_prime/data/message/pong.{type Pong}
import genesis_prime/data/message/pre_game_activity.{type PreGameActivity}
import genesis_prime/data/message/premium_lockbox_key_request.{
  type PremiumLockboxKeyRequest,
}
import genesis_prime/data/message/pvp_flag_asked.{type PvpFlagAsked}
import genesis_prime/data/message/quest_abandon.{type QuestAbandon}
import genesis_prime/data/message/quest_accept.{type QuestAccept}
import genesis_prime/data/message/quest_ignore.{type QuestIgnore}
import genesis_prime/data/message/quest_mention.{type QuestMention}
import genesis_prime/data/message/quest_retry.{type QuestRetry}
import genesis_prime/data/message/quest_track.{type QuestTrack}
import genesis_prime/data/message/quest_turn_in.{type QuestTurnIn}
import genesis_prime/data/message/random_roll_request.{type RandomRollRequest}
import genesis_prime/data/message/rapid_transport_request.{
  type RapidTransportRequest,
}
import genesis_prime/data/message/realm_select_start.{type RealmSelectStart}
import genesis_prime/data/message/rename_character.{type RenameCharacter}
import genesis_prime/data/message/repair_asked.{type RepairAsked}
import genesis_prime/data/message/replay_level_up.{type ReplayLevelUp}
import genesis_prime/data/message/reward_rotation_request.{
  type RewardRotationRequest,
}
import genesis_prime/data/message/reward_track_claim_request.{
  type RewardTrackClaimRequest,
}
import genesis_prime/data/message/rune_slots_asked.{type RuneSlotsAsked}
import genesis_prime/data/message/scanbot_request.{type ScanbotRequest}
import genesis_prime/data/message/send_chat_line.{type SendChatLine}
import genesis_prime/data/message/send_whisper.{type SendWhisper}
import genesis_prime/data/message/sprint.{type Sprint}
import genesis_prime/data/message/statistic_event.{type StatisticEvent}
import genesis_prime/data/message/stuck_recall.{type StuckRecall}
import genesis_prime/data/message/stylist_asked.{type StylistAsked}
import genesis_prime/data/message/suggestion.{type Suggestion}
import genesis_prime/data/message/supply_satchel_move_in.{
  type SupplySatchelMoveIn,
}
import genesis_prime/data/message/supply_satchel_move_out.{
  type SupplySatchelMoveOut,
}
import genesis_prime/data/message/take_loot.{type TakeLoot}
import genesis_prime/data/message/terrain_loaded.{type TerrainLoaded}
import genesis_prime/data/message/title_show_request.{type TitleShowRequest}
import genesis_prime/data/message/toggle_weapons.{type ToggleWeapons}
import genesis_prime/data/message/trade_asked.{type TradeAsked}
import genesis_prime/data/message/tradeskill_additive_add.{
  type TradeskillAdditiveAdd,
}
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_craft.{type TradeskillCraft}
import genesis_prime/data/message/tradeskill_craft_abandon.{
  type TradeskillCraftAbandon,
}
import genesis_prime/data/message/tradeskill_grid_craft.{
  type TradeskillGridCraft,
}
import genesis_prime/data/message/tradeskill_grid_finish.{
  type TradeskillGridFinish,
}
import genesis_prime/data/message/tradeskill_learn.{type TradeskillLearn}
import genesis_prime/data/message/tradeskill_talent_pick.{
  type TradeskillTalentPick,
}
import genesis_prime/data/message/tradeskill_talent_reset.{
  type TradeskillTalentReset,
}
import genesis_prime/data/message/vanity_pet_request.{type VanityPetRequest}
import genesis_prime/data/message/vendor_buyback.{type VendorBuyback}
import genesis_prime/data/message/vendor_purchase.{type VendorPurchase}
import genesis_prime/data/message/vendor_sale.{type VendorSale}
import genesis_prime/data/message/vendor_sell_junk.{type VendorSellJunk}
import genesis_prime/data/message/watchdog_report.{type WatchdogReport}
import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/data/message/world_entry_options.{type WorldEntryOptions}
import genesis_prime/data/message/world_message.{type WorldMessage}
import genesis_prime/data/message/world_zone_changed.{type WorldZoneChanged}

/// A message of the client, as the server takes it.
pub type ClientRequest {
  AfterUnit(request: AfterUnit)
  ForUnit(request: ForUnit)
  Ping(message: Ping)
  Pong(message: Pong)
  CloseNotice(message: CloseNotice)
  LoginRequest(message: LoginRequest)
  GameHelloReply(message: GameHelloReply)
  CharacterSelectStart(message: CharacterSelectStart)
  RealmSelectStart(message: RealmSelectStart)
  ClientWrapper(message: ClientWrapper)
  WorldMessage(message: WorldMessage)
  LeaveRideRequest(message: LeaveRideRequest)
  VanityPetRequest(message: VanityPetRequest)
  CreateCharacter(message: CreateCharacter)
  CreateCharacterCarrier(message: CreateCharacterCarrier)
  BagItemToBank(message: BagItemToBank)
  PlayCharacter(message: PlayCharacter)
  DeleteCharacter(message: DeleteCharacter)
  RenameCharacter(message: RenameCharacter)
  ChooseRealm(message: ChooseRealm)
  CombatLogFlag(message: CombatLogFlag)
  CombatLogKinds(message: CombatLogKinds)
  QuestAccept(message: QuestAccept)
  QuestTurnIn(message: QuestTurnIn)
  QuestRetry(message: QuestRetry)
  QuestAbandon(message: QuestAbandon)
  QuestMention(message: QuestMention)
  QuestIgnore(message: QuestIgnore)
  QuestTrack(message: QuestTrack)
  PathChangeRequest(message: PathChangeRequest)
  PathUnlockRequest(message: PathUnlockRequest)
  ClientControlEchoed(message: ClientControlEchoed)
  TerrainLoaded(message: TerrainLoaded)
  CampRequest(message: CampRequest)
  CampFinished(message: CampFinished)
  PlayerMovement(message: PlayerMovement)
  WorldZoneChanged(message: WorldZoneChanged)
  WorldEntryOptions(message: WorldEntryOptions)
  MoveSpeedSetting(message: MoveSpeedSetting)
  Sprint(message: Sprint)
  ToggleWeapons(message: ToggleWeapons)
  ImpactSeverity(message: ImpactSeverity)
  FellBelowFloor(message: FellBelowFloor)
  SendChatLine(message: SendChatLine)
  SendWhisper(message: SendWhisper)
  ChatChannelJoinRequest(message: ChatChannelJoinRequest)
  ChatChannelLeaveRequest(message: ChatChannelLeaveRequest)
  ChatChannelKickRequest(message: ChatChannelKickRequest)
  ChatChannelModeratorRequest(message: ChatChannelModeratorRequest)
  ChatChannelMuteRequest(message: ChatChannelMuteRequest)
  ChatChannelOwnerRequest(message: ChatChannelOwnerRequest)
  ChatChannelPasswordRequest(message: ChatChannelPasswordRequest)
  ChatChannelListRequest(message: ChatChannelListRequest)
  WhoRequest(message: WhoRequest)
  CastBarShortcut(message: CastBarShortcut)
  CastAbility(message: CastAbility)
  CastAbilityAtPoint(message: CastAbilityAtPoint)
  CastActivate(message: CastActivate)
  CastBindPoint(message: CastBindPoint)
  ItemUse(message: ItemUse)
  CastObjectiveAbility(message: CastObjectiveAbility)
  ClientActivateUnit(message: ClientActivateUnit)
  ClientSetTarget(message: ClientSetTarget)
  AbilityHold(message: AbilityHold)
  ClientDefaultAttack(message: ClientDefaultAttack)
  ItemMove(message: ItemMove)
  ItemSplit(message: ItemSplit)
  ItemDelete(message: ItemDelete)
  ItemSalvageRequest(message: ItemSalvageRequest)
  SupplySatchelMoveIn(message: SupplySatchelMoveIn)
  SupplySatchelMoveOut(message: SupplySatchelMoveOut)
  AmpResetRequest(message: AmpResetRequest)
  ActionSetSwitchRequest(message: ActionSetSwitchRequest)
  ActionSetSave(message: ActionSetSave)
  Dash(message: Dash)
  DashPress(message: DashPress)
  InnateIndexChosen(message: InnateIndexChosen)
  ReplayLevelUp(message: ReplayLevelUp)
  CancelCast(message: CancelCast)
  CancelBuff(message: CancelBuff)
  ClientSideInteractionResult(message: ClientSideInteractionResult)
  StuckRecall(message: StuckRecall)
  ChooseResurrection(message: ChooseResurrection)
  WatchdogReport(message: WatchdogReport)
  FrameTimeReport(message: FrameTimeReport)
  NetworkReport(message: NetworkReport)
  GraphicsReport(message: GraphicsReport)
  StatisticEvent(message: StatisticEvent)
  PreGameActivity(message: PreGameActivity)
  ClientOption(message: ClientOption)
  ScanbotRequest(message: ScanbotRequest)
  InputKeySetRequest(message: InputKeySetRequest)
  InputKeySet(message: InputKeySet)
  InputKeySetSelect(message: InputKeySetSelect)
  InteractionRequest(message: InteractionRequest)
  DialogResponsesShown(message: DialogResponsesShown)
  VendorPurchase(message: VendorPurchase)
  VendorSale(message: VendorSale)
  VendorBuyback(message: VendorBuyback)
  VendorSellJunk(message: VendorSellJunk)
  TradeskillAdditiveAdd(message: TradeskillAdditiveAdd)
  TradeskillCraftAbandon(message: TradeskillCraftAbandon)
  TradeskillCircuitFinish(message: TradeskillCircuitFinish)
  TradeskillGridFinish(message: TradeskillGridFinish)
  TradeskillGridCraft(message: TradeskillGridCraft)
  TradeskillCraft(message: TradeskillCraft)
  TradeskillLearn(message: TradeskillLearn)
  TradeskillTalentPick(message: TradeskillTalentPick)
  TradeskillTalentReset(message: TradeskillTalentReset)
  ChallengeChoice(message: ChallengeChoice)
  FriendshipAddRequest(message: FriendshipAddRequest)
  FriendshipRemoveByIdentity(message: FriendshipRemoveByIdentity)
  FriendshipRemoveByName(message: FriendshipRemoveByName)
  FriendshipInviteResponse(message: FriendshipInviteResponse)
  FriendshipInvitesSeen(message: FriendshipInvitesSeen)
  FriendshipSetNote(message: FriendshipSetNote)
  FriendshipAddByIdentity(message: FriendshipAddByIdentity)
  TitleShowRequest(message: TitleShowRequest)
  RewardTrackClaimRequest(message: RewardTrackClaimRequest)
  RewardRotationRequest(message: RewardRotationRequest)
  CharacterInfoRequest(message: CharacterInfoRequest)
  TakeLoot(message: TakeLoot)
  LootVacuum(message: LootVacuum)
  AccountItemTakeRequest(message: AccountItemTakeRequest)
  DailyLoginRewardsRequest(message: DailyLoginRewardsRequest)
  PremiumLockboxKeyRequest(message: PremiumLockboxKeyRequest)
  GenericUnlockRequest(message: GenericUnlockRequest)
  GroupInvite(message: GroupInvite)
  GroupRequestJoin(message: GroupRequestJoin)
  GroupInviteResponse(message: GroupInviteResponse)
  GroupLeave(message: GroupLeave)
  GroupKick(message: GroupKick)
  GroupPromote(message: GroupPromote)
  GroupRequestAnswer(message: GroupRequestAnswer)
  GuildRegister(message: GuildRegister)
  GuildInviteResponse(message: GuildInviteResponse)
  GuildOperationRequest(message: GuildOperationRequest)
  GuildPerkActivate(message: GuildPerkActivate)
  GuildBankTabRequest(message: GuildBankTabRequest)
  MailSend(message: MailSend)
  MailOpen(message: MailOpen)
  MailDelete(message: MailDelete)
  MailPayCod(message: MailPayCod)
  MailReturn(message: MailReturn)
  MailTakeAll(message: MailTakeAll)
  MailTakeItem(message: MailTakeItem)
  MailTakeCredits(message: MailTakeCredits)
  BugReport(message: BugReport)
  Suggestion(message: Suggestion)
  PlayerReport(message: PlayerReport)
  RandomRollRequest(message: RandomRollRequest)
  PathPlaceRequest(message: PathPlaceRequest)
  RapidTransportRequest(message: RapidTransportRequest)
  ChairSitRequest(message: ChairSitRequest)
  EmoteRequest(message: EmoteRequest)
  InstanceSettingsChosen(message: InstanceSettingsChosen)
  InstanceSettingsClosed(message: InstanceSettingsClosed)
  InstanceResetRequest(message: InstanceResetRequest)
}

/// A message the character takes after its unit, as its feature's.
pub type AfterUnit {
  Stylist(asked: StylistAsked)
  Costume(asked: CostumeAsked)
  Auction(asked: AuctionAsked)
  Market(asked: MarketAsked)
  Trade(asked: TradeAsked)
  Repair(asked: RepairAsked)
  Conversion(asked: ConversionAsked)
  FriendWindow(asked: FriendWindowAsked)
  HousingPlug(asked: HousingPlugAsked)
  HousingDecor(asked: HousingDecorAsked)
  HousingVisit(asked: HousingVisitAsked)
  FlightPurchase(asked: FlightPurchaseAsked)
  Instance(asked: InstanceAsked)
  Finder(asked: FinderAsked)
  ItemStore(asked: ItemStoreAsked)
  RuneSlots(asked: RuneSlotsAsked)
  GuildBank(asked: GuildBankAsked)
  PvpFlag(asked: PvpFlagAsked)
  GuildStandard(asked: GuildStandardAsked)
}

/// Whether the unit sends this message on with the player's own facts alone,
/// with no unit of its picture: its entry says `own_facts_alone`.
pub fn own_facts_alone(request: AfterUnit) -> Bool {
  case request {
    Stylist(stylist_asked.NewLookRequest(..)) -> False
    Costume(costume_asked.CostumeSaveRequest(..)) -> False
    Costume(costume_asked.CostumeWearRequest(..)) -> False
    Costume(costume_asked.CostumeLookUnlockRequest(..)) -> False
    Costume(costume_asked.CostumeLookForgetRequest(..)) -> False
    Auction(auction_asked.OwnAuctionsRequest(..)) -> False
    Auction(auction_asked.CreddExchangeRequest(..)) -> False
    Auction(auction_asked.ItemAuctionCancel(..)) -> False
    Auction(auction_asked.ItemAuctionBid(..)) -> False
    Auction(auction_asked.ItemAuctionPost(..)) -> False
    Auction(auction_asked.ItemAuctionSearch(..)) -> False
    Market(market_asked.OwnCommodityOrdersRequest(..)) -> False
    Market(market_asked.CommodityOrderCancel(..)) -> False
    Market(market_asked.CommodityInfoRequest(..)) -> False
    Market(market_asked.CommodityOrderPost(..)) -> False
    Trade(trade_asked.TradeItemAdd(..)) -> False
    Trade(trade_asked.TradeCommit(..)) -> False
    Trade(trade_asked.TradeItemRemove(..)) -> False
    Trade(trade_asked.TradeMoneySet(..)) -> False
    Trade(trade_asked.TradeCancel(..)) -> False
    Trade(trade_asked.TradeAccept(..)) -> False
    Trade(trade_asked.TradeDecline(..)) -> False
    Trade(trade_asked.TradeInvite(..)) -> False
    Repair(repair_asked.VendorRepair(..)) -> False
    Conversion(conversion_asked.ResourceConvert(..)) -> False
    FriendWindow(friend_window_asked.FriendshipLocationsRequest(..)) -> False
    FriendWindow(friend_window_asked.FriendshipSetNoteByName(..)) -> False
    FriendWindow(friend_window_asked.FriendshipSetLock(..)) -> False
    FriendWindow(friend_window_asked.AccountSetDisplayName(..)) -> False
    FriendWindow(friend_window_asked.AccountSetIgnoreStrangers(..)) -> False
    FriendWindow(friend_window_asked.AccountSetPresence(..)) -> False
    FriendWindow(friend_window_asked.AccountSetPublicNote(..)) -> False
    FriendWindow(friend_window_asked.AccountSetAutoReplies(..)) -> False
    FriendWindow(friend_window_asked.AccountFriendInviteByEmail(..)) -> False
    FriendWindow(friend_window_asked.AccountFriendInviteByFriend(..)) -> False
    FriendWindow(friend_window_asked.AccountFriendInviteAnswer(..)) -> False
    FriendWindow(friend_window_asked.AccountFriendInviteSeen(..)) -> False
    FriendWindow(friend_window_asked.AccountFriendRemove(..)) -> False
    FriendWindow(friend_window_asked.AccountFriendPrivateNoteSet(..)) -> False
    FriendWindow(friend_window_asked.NeighbourInviteRequest(..)) -> False
    FriendWindow(friend_window_asked.NeighbourInviteAnswer(..)) -> False
    FriendWindow(friend_window_asked.NeighbourEvictRequest(..)) -> False
    FriendWindow(friend_window_asked.NeighbourLevelRequest(..)) -> False
    FriendWindow(friend_window_asked.DuelIgnoreRequests(..)) -> False
    FriendWindow(friend_window_asked.HolomarkVisibility(..)) -> False
    HousingPlug(housing_plug_asked.HousingVendorListRequest(..)) -> False
    HousingPlug(housing_plug_asked.HousingDoorUse(..)) -> False
    HousingPlug(housing_plug_asked.HousingPlugUpdate(..)) -> False
    HousingDecor(housing_decor_asked.HousingDecorUpdate(..)) -> False
    HousingDecor(housing_decor_asked.HousingDecorItemUse(..)) -> False
    HousingDecor(housing_decor_asked.HousingEditMode(..)) -> False
    HousingDecor(housing_decor_asked.HousingDecorCrateAll(..)) -> False
    HousingDecor(housing_decor_asked.HousingDecorPropReport(..)) -> True
    HousingVisit(housing_visit_asked.VisitHomeRequest(..)) -> False
    HousingVisit(housing_visit_asked.ResidencePrivacyRequest(..)) -> False
    HousingVisit(housing_visit_asked.RandomHomesRequest(..)) -> False
    HousingVisit(housing_visit_asked.TakeMeHomeRequest(..)) -> False
    FlightPurchase(flight_purchase_asked.FlightPurchaseRequest(..)) -> False
    Instance(instance_asked.GroupInstanceGoto(..)) -> False
    Instance(instance_asked.PendingRemovalLeave(..)) -> False
    Instance(instance_asked.SavedInstancesRequest(..)) -> False
    Instance(instance_asked.SavedInstancesResetRequest(..)) -> False
    Finder(finder_asked.FinderQueue(..)) -> False
    Finder(finder_asked.FinderQueueAsGroup(..)) -> False
    Finder(finder_asked.FinderQueueRandom(..)) -> False
    Finder(finder_asked.FinderQueueRandomAsGroup(..)) -> False
    Finder(finder_asked.FinderLeaveQueueAsGroup(..)) -> False
    Finder(finder_asked.FinderRoleAnswer(..)) -> False
    Finder(finder_asked.FinderLeaveAllQueues(..)) -> False
    Finder(finder_asked.FinderLeaveQueue(..)) -> False
    Finder(finder_asked.FinderReadyAnswer(..)) -> False
    Finder(finder_asked.FinderLeaveMatch(..)) -> False
    Finder(finder_asked.FinderTeleport(..)) -> False
    Finder(finder_asked.FinderKickVoteStart(..)) -> False
    Finder(finder_asked.FinderKickVote(..)) -> False
    Finder(finder_asked.FinderDisbandVoteStart(..)) -> False
    Finder(finder_asked.FinderDisbandVote(..)) -> False
    ItemStore(item_store_asked.StoreCatalogRequest(..)) -> False
    ItemStore(item_store_asked.StorePurchase(..)) -> False
    ItemStore(item_store_asked.StorePurchaseForCharacter(..)) -> False
    ItemStore(item_store_asked.StoreHistoryRequest(..)) -> False
    RuneSlots(rune_slots_asked.RuneInstallRequest(..)) -> False
    RuneSlots(rune_slots_asked.RuneSlotAddRequest(..)) -> False
    RuneSlots(rune_slots_asked.RuneSlotClearRequest(..)) -> False
    RuneSlots(rune_slots_asked.RuneSlotRerollRequest(..)) -> False
    GuildBank(guild_bank_asked.GuildBankMoneyRequest(..)) -> False
    GuildBank(guild_bank_asked.GuildBankTabOpen(..)) -> False
    GuildBank(guild_bank_asked.GuildBankItemMove(..)) -> False
    GuildBank(guild_bank_asked.GuildBankBagMove(..)) -> False
    PvpFlag(pvp_flag_asked.PvpFlagSet(..)) -> False
    GuildStandard(guild_standard_asked.GuildStandardChange(..)) -> False
  }
}

/// A message the player's unit takes, as its feature's.
pub type ForUnit {
  PetBar(asked: PetBarAsked)
  Duel(asked: DuelAsked)
}

/// A fact about the unit that a rule of the character reads.
pub type Fact {
  /// The units the player has in view.
  PictureFact
  /// Whether the player is alive, and how.
  LifeFact
  /// Where the player is.
  PlaceFact
  /// What controls the player's own unit: whether the client moves it, and the
  /// crowd control states it is held in.
  ControlFact
}

/// The process whose feature takes a message.
pub type Process {
  /// The player's unit takes it.
  UnitProcess
  /// The character takes it, after its unit.
  CharacterProcess
}

/// One message, the process that takes it, the path of its feature's module
/// under `src/genesis_prime/` and the unit facts it reads.
pub type Route {
  Route(message_id: Int, process: Process, module: String, reads: List(Fact))
}

/// The messages that name their feature, which arrive inside 0x038C with the
/// player in the world, in the schema's order.
pub const routes = [
  Route(
    0x0144,
    CharacterProcess,
    "character/stylist/stylist",
    [PictureFact, PlaceFact],
  ),
  Route(0x0255, CharacterProcess, "character/costume/costume", [PlaceFact]),
  Route(0x0256, CharacterProcess, "character/costume/costume", [LifeFact]),
  Route(
    0x090F,
    CharacterProcess,
    "character/costume/costume",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(0x038B, CharacterProcess, "character/costume/costume", []),
  Route(0x068E, UnitProcess, "unit/summon/drive", []),
  Route(0x0073, UnitProcess, "unit/summon/drive", []),
  Route(0x068A, UnitProcess, "unit/summon/drive", []),
  Route(0x03ED, CharacterProcess, "character/market/auction", []),
  Route(0x03EC, CharacterProcess, "character/market/commodity", []),
  Route(0x0269, CharacterProcess, "character/market/auction", []),
  Route(
    0x0093,
    CharacterProcess,
    "character/market/commodity",
    [PictureFact, PlaceFact],
  ),
  Route(0x03E6, CharacterProcess, "character/market/commodity", []),
  Route(
    0x06DA,
    CharacterProcess,
    "character/market/commodity",
    [PictureFact, PlaceFact],
  ),
  Route(
    0x0094,
    CharacterProcess,
    "character/market/auction",
    [PictureFact, PlaceFact],
  ),
  Route(
    0x055E,
    CharacterProcess,
    "character/market/auction",
    [PictureFact, PlaceFact],
  ),
  Route(
    0x06DC,
    CharacterProcess,
    "character/market/auction",
    [PictureFact, PlaceFact],
  ),
  Route(0x07DC, CharacterProcess, "character/market/auction", []),
  Route(
    0x018D,
    CharacterProcess,
    "character/trade/trade",
    [PictureFact, PlaceFact, LifeFact],
  ),
  Route(
    0x0190,
    CharacterProcess,
    "character/trade/trade",
    [PictureFact, PlaceFact, LifeFact],
  ),
  Route(0x0194, CharacterProcess, "character/trade/trade", []),
  Route(
    0x0197,
    CharacterProcess,
    "character/trade/trade",
    [PictureFact, PlaceFact, LifeFact],
  ),
  Route(0x018F, CharacterProcess, "character/trade/trade", []),
  Route(0x018C, CharacterProcess, "character/trade/trade", []),
  Route(0x0191, CharacterProcess, "character/trade/trade", []),
  Route(
    0x0192,
    CharacterProcess,
    "character/trade/trade",
    [PictureFact, PlaceFact, LifeFact],
  ),
  Route(
    0x014C,
    CharacterProcess,
    "character/vendor/vendor_repair",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(
    0x00D7,
    CharacterProcess,
    "character/item/conversion",
    [PictureFact, PlaceFact],
  ),
  Route(0x03BF, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x03C8, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x00B8, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x039B, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x039E, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x03A7, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x03AC, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x03B7, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x0525, CharacterProcess, "character/residence/house", []),
  Route(
    0x052F,
    CharacterProcess,
    "character/residence/house",
    [LifeFact, PlaceFact],
  ),
  Route(
    0x0510,
    CharacterProcess,
    "character/residence/house",
    [PictureFact, PlaceFact],
  ),
  Route(
    0x050B,
    CharacterProcess,
    "character/residence/decor",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(
    0x04E7,
    CharacterProcess,
    "character/residence/decor",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(
    0x053C,
    CharacterProcess,
    "character/residence/decor",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(
    0x04EC,
    CharacterProcess,
    "character/residence/decor",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(0x04E6, CharacterProcess, "character/residence/decor", []),
  Route(
    0x0531,
    CharacterProcess,
    "character/residence/visit",
    [LifeFact, PlaceFact],
  ),
  Route(0x0397, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x0398, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x03A1, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x03A2, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x03AF, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x039D, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x0512, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x0513, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x0515, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x0518, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x00C9, CharacterProcess, "character/residence/visit", []),
  Route(0x052D, CharacterProcess, "character/residence/visit", []),
  Route(
    0x052E,
    CharacterProcess,
    "character/residence/visit",
    [LifeFact, PlaceFact],
  ),
  Route(
    0x00FF,
    CharacterProcess,
    "character/flight_purchase",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(0x0411, CharacterProcess, "character/instance", [LifeFact]),
  Route(0x057C, CharacterProcess, "character/instance", [LifeFact]),
  Route(0x0719, CharacterProcess, "character/instance", [LifeFact]),
  Route(0x07B4, CharacterProcess, "character/instance", [LifeFact]),
  Route(0x05EF, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05F3, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05F8, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05F9, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05B6, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05B2, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05B4, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05B5, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05C8, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05DA, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x0606, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05D1, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x0617, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x05D3, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x0624, CharacterProcess, "character/group/finder", [LifeFact]),
  Route(0x082D, CharacterProcess, "character/item_store/item_store", []),
  Route(0x082A, CharacterProcess, "character/item_store/item_store", []),
  Route(0x0828, CharacterProcess, "character/item_store/item_store", []),
  Route(0x082E, CharacterProcess, "character/item_store/item_store", []),
  Route(
    0x085B,
    CharacterProcess,
    "character/item/rune_edit",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(
    0x0859,
    CharacterProcess,
    "character/item/rune_edit",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(
    0x085A,
    CharacterProcess,
    "character/item/rune_edit",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(
    0x085C,
    CharacterProcess,
    "character/item/rune_edit",
    [PictureFact, LifeFact, PlaceFact],
  ),
  Route(
    0x04A8,
    CharacterProcess,
    "character/guild/guild",
    [PictureFact, PlaceFact],
  ),
  Route(
    0x0477,
    CharacterProcess,
    "character/guild/guild",
    [PictureFact, PlaceFact],
  ),
  Route(
    0x0471,
    CharacterProcess,
    "character/guild/guild",
    [PictureFact, PlaceFact],
  ),
  Route(
    0x0473,
    CharacterProcess,
    "character/guild/guild",
    [PictureFact, PlaceFact],
  ),
  Route(0x00EC, UnitProcess, "unit/player/duel", []),
  Route(0x00E9, UnitProcess, "unit/player/duel", []),
  Route(0x00E8, UnitProcess, "unit/player/duel", []),
  Route(0x00EA, UnitProcess, "unit/player/duel", []),
  Route(0x0170, CharacterProcess, "character/friendship/friend_status", []),
  Route(0x0173, CharacterProcess, "character/pvp_flag", [LifeFact]),
  Route(0x04A6, CharacterProcess, "character/guild/guild", []),
  Route(0x010C, CharacterProcess, "character/friendship/friend_status", []),
]

/// The message as the server takes it.
pub fn of(message: ClientMessage) -> ClientRequest {
  case message {
    client_message.NewLookRequest(message:) ->
      AfterUnit(Stylist(stylist_asked.NewLookRequest(message:)))
    client_message.CostumeSaveRequest(message:) ->
      AfterUnit(Costume(costume_asked.CostumeSaveRequest(message:)))
    client_message.CostumeWearRequest(message:) ->
      AfterUnit(Costume(costume_asked.CostumeWearRequest(message:)))
    client_message.CostumeLookUnlockRequest(message:) ->
      AfterUnit(Costume(costume_asked.CostumeLookUnlockRequest(message:)))
    client_message.CostumeLookForgetRequest(message:) ->
      AfterUnit(Costume(costume_asked.CostumeLookForgetRequest(message:)))
    client_message.OwnAuctionsRequest(message:) ->
      AfterUnit(Auction(auction_asked.OwnAuctionsRequest(message:)))
    client_message.CreddExchangeRequest(message:) ->
      AfterUnit(Auction(auction_asked.CreddExchangeRequest(message:)))
    client_message.ItemAuctionCancel(message:) ->
      AfterUnit(Auction(auction_asked.ItemAuctionCancel(message:)))
    client_message.ItemAuctionBid(message:) ->
      AfterUnit(Auction(auction_asked.ItemAuctionBid(message:)))
    client_message.ItemAuctionPost(message:) ->
      AfterUnit(Auction(auction_asked.ItemAuctionPost(message:)))
    client_message.ItemAuctionSearch(message:) ->
      AfterUnit(Auction(auction_asked.ItemAuctionSearch(message:)))
    client_message.OwnCommodityOrdersRequest(message:) ->
      AfterUnit(Market(market_asked.OwnCommodityOrdersRequest(message:)))
    client_message.CommodityOrderCancel(message:) ->
      AfterUnit(Market(market_asked.CommodityOrderCancel(message:)))
    client_message.CommodityInfoRequest(message:) ->
      AfterUnit(Market(market_asked.CommodityInfoRequest(message:)))
    client_message.CommodityOrderPost(message:) ->
      AfterUnit(Market(market_asked.CommodityOrderPost(message:)))
    client_message.TradeItemAdd(message:) ->
      AfterUnit(Trade(trade_asked.TradeItemAdd(message:)))
    client_message.TradeCommit(message:) ->
      AfterUnit(Trade(trade_asked.TradeCommit(message:)))
    client_message.TradeItemRemove(message:) ->
      AfterUnit(Trade(trade_asked.TradeItemRemove(message:)))
    client_message.TradeMoneySet(message:) ->
      AfterUnit(Trade(trade_asked.TradeMoneySet(message:)))
    client_message.TradeCancel(message:) ->
      AfterUnit(Trade(trade_asked.TradeCancel(message:)))
    client_message.TradeAccept(message:) ->
      AfterUnit(Trade(trade_asked.TradeAccept(message:)))
    client_message.TradeDecline(message:) ->
      AfterUnit(Trade(trade_asked.TradeDecline(message:)))
    client_message.TradeInvite(message:) ->
      AfterUnit(Trade(trade_asked.TradeInvite(message:)))
    client_message.VendorRepair(message:) ->
      AfterUnit(Repair(repair_asked.VendorRepair(message:)))
    client_message.ResourceConvert(message:) ->
      AfterUnit(Conversion(conversion_asked.ResourceConvert(message:)))
    client_message.FriendshipLocationsRequest(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.FriendshipLocationsRequest(message:)),
      )
    client_message.FriendshipSetNoteByName(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.FriendshipSetNoteByName(message:)),
      )
    client_message.FriendshipSetLock(message:) ->
      AfterUnit(FriendWindow(friend_window_asked.FriendshipSetLock(message:)))
    client_message.AccountSetDisplayName(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.AccountSetDisplayName(message:)),
      )
    client_message.AccountSetIgnoreStrangers(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.AccountSetIgnoreStrangers(message:)),
      )
    client_message.AccountSetPresence(message:) ->
      AfterUnit(FriendWindow(friend_window_asked.AccountSetPresence(message:)))
    client_message.AccountSetPublicNote(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.AccountSetPublicNote(message:)),
      )
    client_message.AccountSetAutoReplies(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.AccountSetAutoReplies(message:)),
      )
    client_message.AccountFriendInviteByEmail(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.AccountFriendInviteByEmail(message:)),
      )
    client_message.AccountFriendInviteByFriend(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.AccountFriendInviteByFriend(message:)),
      )
    client_message.AccountFriendInviteAnswer(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.AccountFriendInviteAnswer(message:)),
      )
    client_message.AccountFriendInviteSeen(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.AccountFriendInviteSeen(message:)),
      )
    client_message.AccountFriendRemove(message:) ->
      AfterUnit(FriendWindow(friend_window_asked.AccountFriendRemove(message:)))
    client_message.AccountFriendPrivateNoteSet(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.AccountFriendPrivateNoteSet(message:)),
      )
    client_message.NeighbourInviteRequest(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.NeighbourInviteRequest(message:)),
      )
    client_message.NeighbourInviteAnswer(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.NeighbourInviteAnswer(message:)),
      )
    client_message.NeighbourEvictRequest(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.NeighbourEvictRequest(message:)),
      )
    client_message.NeighbourLevelRequest(message:) ->
      AfterUnit(
        FriendWindow(friend_window_asked.NeighbourLevelRequest(message:)),
      )
    client_message.DuelIgnoreRequests(message:) ->
      AfterUnit(FriendWindow(friend_window_asked.DuelIgnoreRequests(message:)))
    client_message.HolomarkVisibility(message:) ->
      AfterUnit(FriendWindow(friend_window_asked.HolomarkVisibility(message:)))
    client_message.HousingVendorListRequest(message:) ->
      AfterUnit(
        HousingPlug(housing_plug_asked.HousingVendorListRequest(message:)),
      )
    client_message.HousingDoorUse(message:) ->
      AfterUnit(HousingPlug(housing_plug_asked.HousingDoorUse(message:)))
    client_message.HousingPlugUpdate(message:) ->
      AfterUnit(HousingPlug(housing_plug_asked.HousingPlugUpdate(message:)))
    client_message.HousingDecorUpdate(message:) ->
      AfterUnit(HousingDecor(housing_decor_asked.HousingDecorUpdate(message:)))
    client_message.HousingDecorItemUse(message:) ->
      AfterUnit(HousingDecor(housing_decor_asked.HousingDecorItemUse(message:)))
    client_message.HousingEditMode(message:) ->
      AfterUnit(HousingDecor(housing_decor_asked.HousingEditMode(message:)))
    client_message.HousingDecorCrateAll(message:) ->
      AfterUnit(
        HousingDecor(housing_decor_asked.HousingDecorCrateAll(message:)),
      )
    client_message.HousingDecorPropReport(message:) ->
      AfterUnit(
        HousingDecor(housing_decor_asked.HousingDecorPropReport(message:)),
      )
    client_message.VisitHomeRequest(message:) ->
      AfterUnit(HousingVisit(housing_visit_asked.VisitHomeRequest(message:)))
    client_message.ResidencePrivacyRequest(message:) ->
      AfterUnit(
        HousingVisit(housing_visit_asked.ResidencePrivacyRequest(message:)),
      )
    client_message.RandomHomesRequest(message:) ->
      AfterUnit(HousingVisit(housing_visit_asked.RandomHomesRequest(message:)))
    client_message.TakeMeHomeRequest(message:) ->
      AfterUnit(HousingVisit(housing_visit_asked.TakeMeHomeRequest(message:)))
    client_message.FlightPurchaseRequest(message:) ->
      AfterUnit(
        FlightPurchase(flight_purchase_asked.FlightPurchaseRequest(message:)),
      )
    client_message.GroupInstanceGoto(message:) ->
      AfterUnit(Instance(instance_asked.GroupInstanceGoto(message:)))
    client_message.PendingRemovalLeave(message:) ->
      AfterUnit(Instance(instance_asked.PendingRemovalLeave(message:)))
    client_message.SavedInstancesRequest(message:) ->
      AfterUnit(Instance(instance_asked.SavedInstancesRequest(message:)))
    client_message.SavedInstancesResetRequest(message:) ->
      AfterUnit(Instance(instance_asked.SavedInstancesResetRequest(message:)))
    client_message.FinderQueue(message:) ->
      AfterUnit(Finder(finder_asked.FinderQueue(message:)))
    client_message.FinderQueueAsGroup(message:) ->
      AfterUnit(Finder(finder_asked.FinderQueueAsGroup(message:)))
    client_message.FinderQueueRandom(message:) ->
      AfterUnit(Finder(finder_asked.FinderQueueRandom(message:)))
    client_message.FinderQueueRandomAsGroup(message:) ->
      AfterUnit(Finder(finder_asked.FinderQueueRandomAsGroup(message:)))
    client_message.FinderLeaveQueueAsGroup(message:) ->
      AfterUnit(Finder(finder_asked.FinderLeaveQueueAsGroup(message:)))
    client_message.FinderRoleAnswer(message:) ->
      AfterUnit(Finder(finder_asked.FinderRoleAnswer(message:)))
    client_message.FinderLeaveAllQueues(message:) ->
      AfterUnit(Finder(finder_asked.FinderLeaveAllQueues(message:)))
    client_message.FinderLeaveQueue(message:) ->
      AfterUnit(Finder(finder_asked.FinderLeaveQueue(message:)))
    client_message.FinderReadyAnswer(message:) ->
      AfterUnit(Finder(finder_asked.FinderReadyAnswer(message:)))
    client_message.FinderLeaveMatch(message:) ->
      AfterUnit(Finder(finder_asked.FinderLeaveMatch(message:)))
    client_message.FinderTeleport(message:) ->
      AfterUnit(Finder(finder_asked.FinderTeleport(message:)))
    client_message.FinderKickVoteStart(message:) ->
      AfterUnit(Finder(finder_asked.FinderKickVoteStart(message:)))
    client_message.FinderKickVote(message:) ->
      AfterUnit(Finder(finder_asked.FinderKickVote(message:)))
    client_message.FinderDisbandVoteStart(message:) ->
      AfterUnit(Finder(finder_asked.FinderDisbandVoteStart(message:)))
    client_message.FinderDisbandVote(message:) ->
      AfterUnit(Finder(finder_asked.FinderDisbandVote(message:)))
    client_message.StoreCatalogRequest(message:) ->
      AfterUnit(ItemStore(item_store_asked.StoreCatalogRequest(message:)))
    client_message.StorePurchase(message:) ->
      AfterUnit(ItemStore(item_store_asked.StorePurchase(message:)))
    client_message.StorePurchaseForCharacter(message:) ->
      AfterUnit(ItemStore(item_store_asked.StorePurchaseForCharacter(message:)))
    client_message.StoreHistoryRequest(message:) ->
      AfterUnit(ItemStore(item_store_asked.StoreHistoryRequest(message:)))
    client_message.RuneInstallRequest(message:) ->
      AfterUnit(RuneSlots(rune_slots_asked.RuneInstallRequest(message:)))
    client_message.RuneSlotAddRequest(message:) ->
      AfterUnit(RuneSlots(rune_slots_asked.RuneSlotAddRequest(message:)))
    client_message.RuneSlotClearRequest(message:) ->
      AfterUnit(RuneSlots(rune_slots_asked.RuneSlotClearRequest(message:)))
    client_message.RuneSlotRerollRequest(message:) ->
      AfterUnit(RuneSlots(rune_slots_asked.RuneSlotRerollRequest(message:)))
    client_message.GuildBankMoneyRequest(message:) ->
      AfterUnit(GuildBank(guild_bank_asked.GuildBankMoneyRequest(message:)))
    client_message.GuildBankTabOpen(message:) ->
      AfterUnit(GuildBank(guild_bank_asked.GuildBankTabOpen(message:)))
    client_message.GuildBankItemMove(message:) ->
      AfterUnit(GuildBank(guild_bank_asked.GuildBankItemMove(message:)))
    client_message.GuildBankBagMove(message:) ->
      AfterUnit(GuildBank(guild_bank_asked.GuildBankBagMove(message:)))
    client_message.PvpFlagSet(message:) ->
      AfterUnit(PvpFlag(pvp_flag_asked.PvpFlagSet(message:)))
    client_message.GuildStandardChange(message:) ->
      AfterUnit(
        GuildStandard(guild_standard_asked.GuildStandardChange(message:)),
      )
    client_message.PetStanceChosen(message:) ->
      ForUnit(PetBar(pet_bar_asked.PetStanceChosen(message:)))
    client_message.PetCommandPressed(message:) ->
      ForUnit(PetBar(pet_bar_asked.PetCommandPressed(message:)))
    client_message.PetButtonPressed(message:) ->
      ForUnit(PetBar(pet_bar_asked.PetButtonPressed(message:)))
    client_message.DuelRequest(message:) ->
      ForUnit(Duel(duel_asked.DuelRequest(message:)))
    client_message.DuelDecline(message:) ->
      ForUnit(Duel(duel_asked.DuelDecline(message:)))
    client_message.DuelAccept(message:) ->
      ForUnit(Duel(duel_asked.DuelAccept(message:)))
    client_message.DuelForfeit(message:) ->
      ForUnit(Duel(duel_asked.DuelForfeit(message:)))
    client_message.Ping(message:) -> Ping(message:)
    client_message.Pong(message:) -> Pong(message:)
    client_message.CloseNotice(message:) -> CloseNotice(message:)
    client_message.LoginRequest(message:) -> LoginRequest(message:)
    client_message.GameHelloReply(message:) -> GameHelloReply(message:)
    client_message.CharacterSelectStart(message:) ->
      CharacterSelectStart(message:)
    client_message.RealmSelectStart(message:) -> RealmSelectStart(message:)
    client_message.ClientWrapper(message:) -> ClientWrapper(message:)
    client_message.WorldMessage(message:) -> WorldMessage(message:)
    client_message.LeaveRideRequest(message:) -> LeaveRideRequest(message:)
    client_message.VanityPetRequest(message:) -> VanityPetRequest(message:)
    client_message.CreateCharacter(message:) -> CreateCharacter(message:)
    client_message.CreateCharacterCarrier(message:) ->
      CreateCharacterCarrier(message:)
    client_message.BagItemToBank(message:) -> BagItemToBank(message:)
    client_message.PlayCharacter(message:) -> PlayCharacter(message:)
    client_message.DeleteCharacter(message:) -> DeleteCharacter(message:)
    client_message.RenameCharacter(message:) -> RenameCharacter(message:)
    client_message.ChooseRealm(message:) -> ChooseRealm(message:)
    client_message.CombatLogFlag(message:) -> CombatLogFlag(message:)
    client_message.CombatLogKinds(message:) -> CombatLogKinds(message:)
    client_message.QuestAccept(message:) -> QuestAccept(message:)
    client_message.QuestTurnIn(message:) -> QuestTurnIn(message:)
    client_message.QuestRetry(message:) -> QuestRetry(message:)
    client_message.QuestAbandon(message:) -> QuestAbandon(message:)
    client_message.QuestMention(message:) -> QuestMention(message:)
    client_message.QuestIgnore(message:) -> QuestIgnore(message:)
    client_message.QuestTrack(message:) -> QuestTrack(message:)
    client_message.PathChangeRequest(message:) -> PathChangeRequest(message:)
    client_message.PathUnlockRequest(message:) -> PathUnlockRequest(message:)
    client_message.ClientControlEchoed(message:) ->
      ClientControlEchoed(message:)
    client_message.TerrainLoaded(message:) -> TerrainLoaded(message:)
    client_message.CampRequest(message:) -> CampRequest(message:)
    client_message.CampFinished(message:) -> CampFinished(message:)
    client_message.PlayerMovement(message:) -> PlayerMovement(message:)
    client_message.WorldZoneChanged(message:) -> WorldZoneChanged(message:)
    client_message.WorldEntryOptions(message:) -> WorldEntryOptions(message:)
    client_message.MoveSpeedSetting(message:) -> MoveSpeedSetting(message:)
    client_message.Sprint(message:) -> Sprint(message:)
    client_message.ToggleWeapons(message:) -> ToggleWeapons(message:)
    client_message.ImpactSeverity(message:) -> ImpactSeverity(message:)
    client_message.FellBelowFloor(message:) -> FellBelowFloor(message:)
    client_message.SendChatLine(message:) -> SendChatLine(message:)
    client_message.SendWhisper(message:) -> SendWhisper(message:)
    client_message.ChatChannelJoinRequest(message:) ->
      ChatChannelJoinRequest(message:)
    client_message.ChatChannelLeaveRequest(message:) ->
      ChatChannelLeaveRequest(message:)
    client_message.ChatChannelKickRequest(message:) ->
      ChatChannelKickRequest(message:)
    client_message.ChatChannelModeratorRequest(message:) ->
      ChatChannelModeratorRequest(message:)
    client_message.ChatChannelMuteRequest(message:) ->
      ChatChannelMuteRequest(message:)
    client_message.ChatChannelOwnerRequest(message:) ->
      ChatChannelOwnerRequest(message:)
    client_message.ChatChannelPasswordRequest(message:) ->
      ChatChannelPasswordRequest(message:)
    client_message.ChatChannelListRequest(message:) ->
      ChatChannelListRequest(message:)
    client_message.WhoRequest(message:) -> WhoRequest(message:)
    client_message.CastBarShortcut(message:) -> CastBarShortcut(message:)
    client_message.CastAbility(message:) -> CastAbility(message:)
    client_message.CastAbilityAtPoint(message:) -> CastAbilityAtPoint(message:)
    client_message.CastActivate(message:) -> CastActivate(message:)
    client_message.CastBindPoint(message:) -> CastBindPoint(message:)
    client_message.ItemUse(message:) -> ItemUse(message:)
    client_message.CastObjectiveAbility(message:) ->
      CastObjectiveAbility(message:)
    client_message.ClientActivateUnit(message:) -> ClientActivateUnit(message:)
    client_message.ClientSetTarget(message:) -> ClientSetTarget(message:)
    client_message.AbilityHold(message:) -> AbilityHold(message:)
    client_message.ClientDefaultAttack(message:) ->
      ClientDefaultAttack(message:)
    client_message.ItemMove(message:) -> ItemMove(message:)
    client_message.ItemSplit(message:) -> ItemSplit(message:)
    client_message.ItemDelete(message:) -> ItemDelete(message:)
    client_message.ItemSalvageRequest(message:) -> ItemSalvageRequest(message:)
    client_message.SupplySatchelMoveIn(message:) ->
      SupplySatchelMoveIn(message:)
    client_message.SupplySatchelMoveOut(message:) ->
      SupplySatchelMoveOut(message:)
    client_message.AmpResetRequest(message:) -> AmpResetRequest(message:)
    client_message.ActionSetSwitchRequest(message:) ->
      ActionSetSwitchRequest(message:)
    client_message.ActionSetSave(message:) -> ActionSetSave(message:)
    client_message.Dash(message:) -> Dash(message:)
    client_message.DashPress(message:) -> DashPress(message:)
    client_message.InnateIndexChosen(message:) -> InnateIndexChosen(message:)
    client_message.ReplayLevelUp(message:) -> ReplayLevelUp(message:)
    client_message.CancelCast(message:) -> CancelCast(message:)
    client_message.CancelBuff(message:) -> CancelBuff(message:)
    client_message.ClientSideInteractionResult(message:) ->
      ClientSideInteractionResult(message:)
    client_message.StuckRecall(message:) -> StuckRecall(message:)
    client_message.ChooseResurrection(message:) -> ChooseResurrection(message:)
    client_message.WatchdogReport(message:) -> WatchdogReport(message:)
    client_message.FrameTimeReport(message:) -> FrameTimeReport(message:)
    client_message.NetworkReport(message:) -> NetworkReport(message:)
    client_message.GraphicsReport(message:) -> GraphicsReport(message:)
    client_message.StatisticEvent(message:) -> StatisticEvent(message:)
    client_message.PreGameActivity(message:) -> PreGameActivity(message:)
    client_message.ClientOption(message:) -> ClientOption(message:)
    client_message.ScanbotRequest(message:) -> ScanbotRequest(message:)
    client_message.InputKeySetRequest(message:) -> InputKeySetRequest(message:)
    client_message.InputKeySet(message:) -> InputKeySet(message:)
    client_message.InputKeySetSelect(message:) -> InputKeySetSelect(message:)
    client_message.InteractionRequest(message:) -> InteractionRequest(message:)
    client_message.DialogResponsesShown(message:) ->
      DialogResponsesShown(message:)
    client_message.VendorPurchase(message:) -> VendorPurchase(message:)
    client_message.VendorSale(message:) -> VendorSale(message:)
    client_message.VendorBuyback(message:) -> VendorBuyback(message:)
    client_message.VendorSellJunk(message:) -> VendorSellJunk(message:)
    client_message.TradeskillAdditiveAdd(message:) ->
      TradeskillAdditiveAdd(message:)
    client_message.TradeskillCraftAbandon(message:) ->
      TradeskillCraftAbandon(message:)
    client_message.TradeskillCircuitFinish(message:) ->
      TradeskillCircuitFinish(message:)
    client_message.TradeskillGridFinish(message:) ->
      TradeskillGridFinish(message:)
    client_message.TradeskillGridCraft(message:) ->
      TradeskillGridCraft(message:)
    client_message.TradeskillCraft(message:) -> TradeskillCraft(message:)
    client_message.TradeskillLearn(message:) -> TradeskillLearn(message:)
    client_message.TradeskillTalentPick(message:) ->
      TradeskillTalentPick(message:)
    client_message.TradeskillTalentReset(message:) ->
      TradeskillTalentReset(message:)
    client_message.ChallengeChoice(message:) -> ChallengeChoice(message:)
    client_message.FriendshipAddRequest(message:) ->
      FriendshipAddRequest(message:)
    client_message.FriendshipRemoveByIdentity(message:) ->
      FriendshipRemoveByIdentity(message:)
    client_message.FriendshipRemoveByName(message:) ->
      FriendshipRemoveByName(message:)
    client_message.FriendshipInviteResponse(message:) ->
      FriendshipInviteResponse(message:)
    client_message.FriendshipInvitesSeen(message:) ->
      FriendshipInvitesSeen(message:)
    client_message.FriendshipSetNote(message:) -> FriendshipSetNote(message:)
    client_message.FriendshipAddByIdentity(message:) ->
      FriendshipAddByIdentity(message:)
    client_message.TitleShowRequest(message:) -> TitleShowRequest(message:)
    client_message.RewardTrackClaimRequest(message:) ->
      RewardTrackClaimRequest(message:)
    client_message.RewardRotationRequest(message:) ->
      RewardRotationRequest(message:)
    client_message.CharacterInfoRequest(message:) ->
      CharacterInfoRequest(message:)
    client_message.TakeLoot(message:) -> TakeLoot(message:)
    client_message.LootVacuum(message:) -> LootVacuum(message:)
    client_message.AccountItemTakeRequest(message:) ->
      AccountItemTakeRequest(message:)
    client_message.DailyLoginRewardsRequest(message:) ->
      DailyLoginRewardsRequest(message:)
    client_message.PremiumLockboxKeyRequest(message:) ->
      PremiumLockboxKeyRequest(message:)
    client_message.GenericUnlockRequest(message:) ->
      GenericUnlockRequest(message:)
    client_message.GroupInvite(message:) -> GroupInvite(message:)
    client_message.GroupRequestJoin(message:) -> GroupRequestJoin(message:)
    client_message.GroupInviteResponse(message:) ->
      GroupInviteResponse(message:)
    client_message.GroupLeave(message:) -> GroupLeave(message:)
    client_message.GroupKick(message:) -> GroupKick(message:)
    client_message.GroupPromote(message:) -> GroupPromote(message:)
    client_message.GroupRequestAnswer(message:) -> GroupRequestAnswer(message:)
    client_message.GuildRegister(message:) -> GuildRegister(message:)
    client_message.GuildInviteResponse(message:) ->
      GuildInviteResponse(message:)
    client_message.GuildOperationRequest(message:) ->
      GuildOperationRequest(message:)
    client_message.GuildPerkActivate(message:) -> GuildPerkActivate(message:)
    client_message.GuildBankTabRequest(message:) ->
      GuildBankTabRequest(message:)
    client_message.MailSend(message:) -> MailSend(message:)
    client_message.MailOpen(message:) -> MailOpen(message:)
    client_message.MailDelete(message:) -> MailDelete(message:)
    client_message.MailPayCod(message:) -> MailPayCod(message:)
    client_message.MailReturn(message:) -> MailReturn(message:)
    client_message.MailTakeAll(message:) -> MailTakeAll(message:)
    client_message.MailTakeItem(message:) -> MailTakeItem(message:)
    client_message.MailTakeCredits(message:) -> MailTakeCredits(message:)
    client_message.BugReport(message:) -> BugReport(message:)
    client_message.Suggestion(message:) -> Suggestion(message:)
    client_message.PlayerReport(message:) -> PlayerReport(message:)
    client_message.RandomRollRequest(message:) -> RandomRollRequest(message:)
    client_message.PathPlaceRequest(message:) -> PathPlaceRequest(message:)
    client_message.RapidTransportRequest(message:) ->
      RapidTransportRequest(message:)
    client_message.ChairSitRequest(message:) -> ChairSitRequest(message:)
    client_message.EmoteRequest(message:) -> EmoteRequest(message:)
    client_message.InstanceSettingsChosen(message:) ->
      InstanceSettingsChosen(message:)
    client_message.InstanceSettingsClosed(message:) ->
      InstanceSettingsClosed(message:)
    client_message.InstanceResetRequest(message:) ->
      InstanceResetRequest(message:)
  }
}
