//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Every message the client sends, by its number: a variant for each message
//// of the schema that travels client to server or either way, `decode` to read
//// a body by its message's number, `encode` to write it back, `message_id` to
//// give its number, `name` to give its name in the schema and `inner_frame` to
//// give the whole frame it carries in its body, if any. A number no such
//// message has is reported as unknown.

import genesis_prime/data/message/ability_hold.{type AbilityHold}
import genesis_prime/data/message/account_friend_invite_answer.{
  type AccountFriendInviteAnswer,
}
import genesis_prime/data/message/account_friend_invite_by_email.{
  type AccountFriendInviteByEmail,
}
import genesis_prime/data/message/account_friend_invite_by_friend.{
  type AccountFriendInviteByFriend,
}
import genesis_prime/data/message/account_friend_invite_seen.{
  type AccountFriendInviteSeen,
}
import genesis_prime/data/message/account_friend_private_note_set.{
  type AccountFriendPrivateNoteSet,
}
import genesis_prime/data/message/account_friend_remove.{
  type AccountFriendRemove,
}
import genesis_prime/data/message/account_item_take_request.{
  type AccountItemTakeRequest,
}
import genesis_prime/data/message/account_set_auto_replies.{
  type AccountSetAutoReplies,
}
import genesis_prime/data/message/account_set_display_name.{
  type AccountSetDisplayName,
}
import genesis_prime/data/message/account_set_ignore_strangers.{
  type AccountSetIgnoreStrangers,
}
import genesis_prime/data/message/account_set_presence.{type AccountSetPresence}
import genesis_prime/data/message/account_set_public_note.{
  type AccountSetPublicNote,
}
import genesis_prime/data/message/action_set_save.{type ActionSetSave}
import genesis_prime/data/message/action_set_switch_request.{
  type ActionSetSwitchRequest,
}
import genesis_prime/data/message/amp_reset_request.{type AmpResetRequest}
import genesis_prime/data/message/bag_item_to_bank.{type BagItemToBank}
import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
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
import genesis_prime/data/message/client_option.{type ClientOption}
import genesis_prime/data/message/client_set_target.{type ClientSetTarget}
import genesis_prime/data/message/client_side_interaction_result.{
  type ClientSideInteractionResult,
}
import genesis_prime/data/message/client_wrapper.{type ClientWrapper}
import genesis_prime/data/message/close_notice.{type CloseNotice}
import genesis_prime/data/message/combat_log_flag.{type CombatLogFlag}
import genesis_prime/data/message/combat_log_kinds.{type CombatLogKinds}
import genesis_prime/data/message/commodity_info_request.{
  type CommodityInfoRequest,
}
import genesis_prime/data/message/commodity_order_cancel.{
  type CommodityOrderCancel,
}
import genesis_prime/data/message/commodity_order_post.{type CommodityOrderPost}
import genesis_prime/data/message/costume_look_forget_request.{
  type CostumeLookForgetRequest,
}
import genesis_prime/data/message/costume_look_unlock_request.{
  type CostumeLookUnlockRequest,
}
import genesis_prime/data/message/costume_save_request.{type CostumeSaveRequest}
import genesis_prime/data/message/costume_wear_request.{type CostumeWearRequest}
import genesis_prime/data/message/create_character.{type CreateCharacter}
import genesis_prime/data/message/create_character_carrier.{
  type CreateCharacterCarrier,
}
import genesis_prime/data/message/credd_exchange_request.{
  type CreddExchangeRequest,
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
import genesis_prime/data/message/duel_accept.{type DuelAccept}
import genesis_prime/data/message/duel_decline.{type DuelDecline}
import genesis_prime/data/message/duel_forfeit.{type DuelForfeit}
import genesis_prime/data/message/duel_ignore_requests.{type DuelIgnoreRequests}
import genesis_prime/data/message/duel_request.{type DuelRequest}
import genesis_prime/data/message/emote_request.{type EmoteRequest}
import genesis_prime/data/message/fell_below_floor.{type FellBelowFloor}
import genesis_prime/data/message/finder_disband_vote.{type FinderDisbandVote}
import genesis_prime/data/message/finder_disband_vote_start.{
  type FinderDisbandVoteStart,
}
import genesis_prime/data/message/finder_kick_vote.{type FinderKickVote}
import genesis_prime/data/message/finder_kick_vote_start.{
  type FinderKickVoteStart,
}
import genesis_prime/data/message/finder_leave_all_queues.{
  type FinderLeaveAllQueues,
}
import genesis_prime/data/message/finder_leave_match.{type FinderLeaveMatch}
import genesis_prime/data/message/finder_leave_queue.{type FinderLeaveQueue}
import genesis_prime/data/message/finder_leave_queue_as_group.{
  type FinderLeaveQueueAsGroup,
}
import genesis_prime/data/message/finder_queue.{type FinderQueue}
import genesis_prime/data/message/finder_queue_as_group.{type FinderQueueAsGroup}
import genesis_prime/data/message/finder_queue_random.{type FinderQueueRandom}
import genesis_prime/data/message/finder_queue_random_as_group.{
  type FinderQueueRandomAsGroup,
}
import genesis_prime/data/message/finder_ready_answer.{type FinderReadyAnswer}
import genesis_prime/data/message/finder_role_answer.{type FinderRoleAnswer}
import genesis_prime/data/message/finder_teleport.{type FinderTeleport}
import genesis_prime/data/message/flight_purchase_request.{
  type FlightPurchaseRequest,
}
import genesis_prime/data/message/frame_time_report.{type FrameTimeReport}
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
import genesis_prime/data/message/friendship_locations_request.{
  type FriendshipLocationsRequest,
}
import genesis_prime/data/message/friendship_remove_by_identity.{
  type FriendshipRemoveByIdentity,
}
import genesis_prime/data/message/friendship_remove_by_name.{
  type FriendshipRemoveByName,
}
import genesis_prime/data/message/friendship_set_lock.{type FriendshipSetLock}
import genesis_prime/data/message/friendship_set_note.{type FriendshipSetNote}
import genesis_prime/data/message/friendship_set_note_by_name.{
  type FriendshipSetNoteByName,
}
import genesis_prime/data/message/game_hello_reply.{type GameHelloReply}
import genesis_prime/data/message/generic_unlock_request.{
  type GenericUnlockRequest,
}
import genesis_prime/data/message/graphics_report.{type GraphicsReport}
import genesis_prime/data/message/group_instance_goto.{type GroupInstanceGoto}
import genesis_prime/data/message/group_invite.{type GroupInvite}
import genesis_prime/data/message/group_invite_response.{
  type GroupInviteResponse,
}
import genesis_prime/data/message/group_kick.{type GroupKick}
import genesis_prime/data/message/group_leave.{type GroupLeave}
import genesis_prime/data/message/group_promote.{type GroupPromote}
import genesis_prime/data/message/group_request_answer.{type GroupRequestAnswer}
import genesis_prime/data/message/group_request_join.{type GroupRequestJoin}
import genesis_prime/data/message/guild_bank_bag_move.{type GuildBankBagMove}
import genesis_prime/data/message/guild_bank_item_move.{type GuildBankItemMove}
import genesis_prime/data/message/guild_bank_money_request.{
  type GuildBankMoneyRequest,
}
import genesis_prime/data/message/guild_bank_tab_open.{type GuildBankTabOpen}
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
import genesis_prime/data/message/guild_standard_change.{
  type GuildStandardChange,
}
import genesis_prime/data/message/holomark_visibility.{type HolomarkVisibility}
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
import genesis_prime/data/message/housing_door_use.{type HousingDoorUse}
import genesis_prime/data/message/housing_edit_mode.{type HousingEditMode}
import genesis_prime/data/message/housing_plug_update.{type HousingPlugUpdate}
import genesis_prime/data/message/housing_vendor_list_request.{
  type HousingVendorListRequest,
}
import genesis_prime/data/message/impact_severity.{type ImpactSeverity}
import genesis_prime/data/message/innate_index_chosen.{type InnateIndexChosen}
import genesis_prime/data/message/input_key_set.{type InputKeySet}
import genesis_prime/data/message/input_key_set_request.{type InputKeySetRequest}
import genesis_prime/data/message/input_key_set_select.{type InputKeySetSelect}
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
import genesis_prime/data/message/item_auction_bid.{type ItemAuctionBid}
import genesis_prime/data/message/item_auction_cancel.{type ItemAuctionCancel}
import genesis_prime/data/message/item_auction_post.{type ItemAuctionPost}
import genesis_prime/data/message/item_auction_search.{type ItemAuctionSearch}
import genesis_prime/data/message/item_delete.{type ItemDelete}
import genesis_prime/data/message/item_move.{type ItemMove}
import genesis_prime/data/message/item_salvage_request.{type ItemSalvageRequest}
import genesis_prime/data/message/item_split.{type ItemSplit}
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
import genesis_prime/data/message/move_speed_setting.{type MoveSpeedSetting}
import genesis_prime/data/message/neighbour_evict_request.{
  type NeighbourEvictRequest,
}
import genesis_prime/data/message/neighbour_invite_answer.{
  type NeighbourInviteAnswer,
}
import genesis_prime/data/message/neighbour_invite_request.{
  type NeighbourInviteRequest,
}
import genesis_prime/data/message/neighbour_level_request.{
  type NeighbourLevelRequest,
}
import genesis_prime/data/message/network_report.{type NetworkReport}
import genesis_prime/data/message/new_look_request.{type NewLookRequest}
import genesis_prime/data/message/own_auctions_request.{type OwnAuctionsRequest}
import genesis_prime/data/message/own_commodity_orders_request.{
  type OwnCommodityOrdersRequest,
}
import genesis_prime/data/message/path_change_request.{type PathChangeRequest}
import genesis_prime/data/message/path_place_request.{type PathPlaceRequest}
import genesis_prime/data/message/path_unlock_request.{type PathUnlockRequest}
import genesis_prime/data/message/pending_removal_leave.{
  type PendingRemovalLeave,
}
import genesis_prime/data/message/pet_button_pressed.{type PetButtonPressed}
import genesis_prime/data/message/pet_command_pressed.{type PetCommandPressed}
import genesis_prime/data/message/pet_stance_chosen.{type PetStanceChosen}
import genesis_prime/data/message/ping.{type Ping}
import genesis_prime/data/message/play_character.{type PlayCharacter}
import genesis_prime/data/message/player_movement.{type PlayerMovement}
import genesis_prime/data/message/player_report.{type PlayerReport}
import genesis_prime/data/message/pong.{type Pong}
import genesis_prime/data/message/pre_game_activity.{type PreGameActivity}
import genesis_prime/data/message/premium_lockbox_key_request.{
  type PremiumLockboxKeyRequest,
}
import genesis_prime/data/message/pvp_flag_set.{type PvpFlagSet}
import genesis_prime/data/message/quest_abandon.{type QuestAbandon}
import genesis_prime/data/message/quest_accept.{type QuestAccept}
import genesis_prime/data/message/quest_ignore.{type QuestIgnore}
import genesis_prime/data/message/quest_mention.{type QuestMention}
import genesis_prime/data/message/quest_retry.{type QuestRetry}
import genesis_prime/data/message/quest_track.{type QuestTrack}
import genesis_prime/data/message/quest_turn_in.{type QuestTurnIn}
import genesis_prime/data/message/random_homes_request.{type RandomHomesRequest}
import genesis_prime/data/message/random_roll_request.{type RandomRollRequest}
import genesis_prime/data/message/rapid_transport_request.{
  type RapidTransportRequest,
}
import genesis_prime/data/message/realm_select_start.{type RealmSelectStart}
import genesis_prime/data/message/rename_character.{type RenameCharacter}
import genesis_prime/data/message/replay_level_up.{type ReplayLevelUp}
import genesis_prime/data/message/residence_privacy_request.{
  type ResidencePrivacyRequest,
}
import genesis_prime/data/message/resource_convert.{type ResourceConvert}
import genesis_prime/data/message/reward_rotation_request.{
  type RewardRotationRequest,
}
import genesis_prime/data/message/reward_track_claim_request.{
  type RewardTrackClaimRequest,
}
import genesis_prime/data/message/rune_install_request.{type RuneInstallRequest}
import genesis_prime/data/message/rune_slot_add_request.{type RuneSlotAddRequest}
import genesis_prime/data/message/rune_slot_clear_request.{
  type RuneSlotClearRequest,
}
import genesis_prime/data/message/rune_slot_reroll_request.{
  type RuneSlotRerollRequest,
}
import genesis_prime/data/message/saved_instances_request.{
  type SavedInstancesRequest,
}
import genesis_prime/data/message/saved_instances_reset_request.{
  type SavedInstancesResetRequest,
}
import genesis_prime/data/message/scanbot_request.{type ScanbotRequest}
import genesis_prime/data/message/send_chat_line.{type SendChatLine}
import genesis_prime/data/message/send_whisper.{type SendWhisper}
import genesis_prime/data/message/sprint.{type Sprint}
import genesis_prime/data/message/statistic_event.{type StatisticEvent}
import genesis_prime/data/message/store_catalog_request.{
  type StoreCatalogRequest,
}
import genesis_prime/data/message/store_history_request.{
  type StoreHistoryRequest,
}
import genesis_prime/data/message/store_purchase.{type StorePurchase}
import genesis_prime/data/message/store_purchase_for_character.{
  type StorePurchaseForCharacter,
}
import genesis_prime/data/message/stuck_recall.{type StuckRecall}
import genesis_prime/data/message/suggestion.{type Suggestion}
import genesis_prime/data/message/supply_satchel_move_in.{
  type SupplySatchelMoveIn,
}
import genesis_prime/data/message/supply_satchel_move_out.{
  type SupplySatchelMoveOut,
}
import genesis_prime/data/message/take_loot.{type TakeLoot}
import genesis_prime/data/message/take_me_home_request.{type TakeMeHomeRequest}
import genesis_prime/data/message/terrain_loaded.{type TerrainLoaded}
import genesis_prime/data/message/title_show_request.{type TitleShowRequest}
import genesis_prime/data/message/toggle_weapons.{type ToggleWeapons}
import genesis_prime/data/message/trade_accept.{type TradeAccept}
import genesis_prime/data/message/trade_cancel.{type TradeCancel}
import genesis_prime/data/message/trade_commit.{type TradeCommit}
import genesis_prime/data/message/trade_decline.{type TradeDecline}
import genesis_prime/data/message/trade_invite.{type TradeInvite}
import genesis_prime/data/message/trade_item_add.{type TradeItemAdd}
import genesis_prime/data/message/trade_item_remove.{type TradeItemRemove}
import genesis_prime/data/message/trade_money_set.{type TradeMoneySet}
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
import genesis_prime/data/message/vendor_repair.{type VendorRepair}
import genesis_prime/data/message/vendor_sale.{type VendorSale}
import genesis_prime/data/message/vendor_sell_junk.{type VendorSellJunk}
import genesis_prime/data/message/visit_home_request.{type VisitHomeRequest}
import genesis_prime/data/message/watchdog_report.{type WatchdogReport}
import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/data/message/world_entry_options.{type WorldEntryOptions}
import genesis_prime/data/message/world_message.{type WorldMessage}
import genesis_prime/data/message/world_zone_changed.{type WorldZoneChanged}
import gleam/option.{type Option, None, Some}

/// A message the client sends, decoded: one variant for each message.
pub type ClientMessage {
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
  NewLookRequest(message: NewLookRequest)
  CostumeSaveRequest(message: CostumeSaveRequest)
  CostumeWearRequest(message: CostumeWearRequest)
  CostumeLookUnlockRequest(message: CostumeLookUnlockRequest)
  CostumeLookForgetRequest(message: CostumeLookForgetRequest)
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
  PetStanceChosen(message: PetStanceChosen)
  PetCommandPressed(message: PetCommandPressed)
  PetButtonPressed(message: PetButtonPressed)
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
  OwnAuctionsRequest(message: OwnAuctionsRequest)
  OwnCommodityOrdersRequest(message: OwnCommodityOrdersRequest)
  CreddExchangeRequest(message: CreddExchangeRequest)
  CommodityOrderCancel(message: CommodityOrderCancel)
  CommodityInfoRequest(message: CommodityInfoRequest)
  CommodityOrderPost(message: CommodityOrderPost)
  ItemAuctionCancel(message: ItemAuctionCancel)
  ItemAuctionBid(message: ItemAuctionBid)
  ItemAuctionPost(message: ItemAuctionPost)
  ItemAuctionSearch(message: ItemAuctionSearch)
  TradeItemAdd(message: TradeItemAdd)
  TradeCommit(message: TradeCommit)
  TradeItemRemove(message: TradeItemRemove)
  TradeMoneySet(message: TradeMoneySet)
  TradeCancel(message: TradeCancel)
  TradeAccept(message: TradeAccept)
  TradeDecline(message: TradeDecline)
  TradeInvite(message: TradeInvite)
  InputKeySetRequest(message: InputKeySetRequest)
  InputKeySet(message: InputKeySet)
  InputKeySetSelect(message: InputKeySetSelect)
  InteractionRequest(message: InteractionRequest)
  DialogResponsesShown(message: DialogResponsesShown)
  VendorPurchase(message: VendorPurchase)
  VendorSale(message: VendorSale)
  VendorBuyback(message: VendorBuyback)
  VendorSellJunk(message: VendorSellJunk)
  VendorRepair(message: VendorRepair)
  ResourceConvert(message: ResourceConvert)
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
  FriendshipLocationsRequest(message: FriendshipLocationsRequest)
  FriendshipSetNoteByName(message: FriendshipSetNoteByName)
  FriendshipSetLock(message: FriendshipSetLock)
  AccountSetDisplayName(message: AccountSetDisplayName)
  AccountSetIgnoreStrangers(message: AccountSetIgnoreStrangers)
  AccountSetPresence(message: AccountSetPresence)
  AccountSetPublicNote(message: AccountSetPublicNote)
  AccountSetAutoReplies(message: AccountSetAutoReplies)
  TitleShowRequest(message: TitleShowRequest)
  RewardTrackClaimRequest(message: RewardTrackClaimRequest)
  RewardRotationRequest(message: RewardRotationRequest)
  CharacterInfoRequest(message: CharacterInfoRequest)
  HousingVendorListRequest(message: HousingVendorListRequest)
  HousingDoorUse(message: HousingDoorUse)
  HousingPlugUpdate(message: HousingPlugUpdate)
  HousingDecorUpdate(message: HousingDecorUpdate)
  HousingDecorItemUse(message: HousingDecorItemUse)
  HousingEditMode(message: HousingEditMode)
  HousingDecorCrateAll(message: HousingDecorCrateAll)
  HousingDecorPropReport(message: HousingDecorPropReport)
  VisitHomeRequest(message: VisitHomeRequest)
  AccountFriendInviteByEmail(message: AccountFriendInviteByEmail)
  AccountFriendInviteByFriend(message: AccountFriendInviteByFriend)
  AccountFriendInviteAnswer(message: AccountFriendInviteAnswer)
  AccountFriendInviteSeen(message: AccountFriendInviteSeen)
  AccountFriendRemove(message: AccountFriendRemove)
  AccountFriendPrivateNoteSet(message: AccountFriendPrivateNoteSet)
  NeighbourInviteRequest(message: NeighbourInviteRequest)
  NeighbourInviteAnswer(message: NeighbourInviteAnswer)
  NeighbourEvictRequest(message: NeighbourEvictRequest)
  NeighbourLevelRequest(message: NeighbourLevelRequest)
  ResidencePrivacyRequest(message: ResidencePrivacyRequest)
  RandomHomesRequest(message: RandomHomesRequest)
  TakeMeHomeRequest(message: TakeMeHomeRequest)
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
  FlightPurchaseRequest(message: FlightPurchaseRequest)
  RapidTransportRequest(message: RapidTransportRequest)
  ChairSitRequest(message: ChairSitRequest)
  EmoteRequest(message: EmoteRequest)
  InstanceSettingsChosen(message: InstanceSettingsChosen)
  InstanceSettingsClosed(message: InstanceSettingsClosed)
  InstanceResetRequest(message: InstanceResetRequest)
  GroupInstanceGoto(message: GroupInstanceGoto)
  PendingRemovalLeave(message: PendingRemovalLeave)
  SavedInstancesRequest(message: SavedInstancesRequest)
  SavedInstancesResetRequest(message: SavedInstancesResetRequest)
  FinderQueue(message: FinderQueue)
  FinderQueueAsGroup(message: FinderQueueAsGroup)
  FinderQueueRandom(message: FinderQueueRandom)
  FinderQueueRandomAsGroup(message: FinderQueueRandomAsGroup)
  FinderLeaveQueueAsGroup(message: FinderLeaveQueueAsGroup)
  FinderRoleAnswer(message: FinderRoleAnswer)
  FinderLeaveAllQueues(message: FinderLeaveAllQueues)
  FinderLeaveQueue(message: FinderLeaveQueue)
  FinderReadyAnswer(message: FinderReadyAnswer)
  FinderLeaveMatch(message: FinderLeaveMatch)
  FinderTeleport(message: FinderTeleport)
  FinderKickVoteStart(message: FinderKickVoteStart)
  FinderKickVote(message: FinderKickVote)
  FinderDisbandVoteStart(message: FinderDisbandVoteStart)
  FinderDisbandVote(message: FinderDisbandVote)
  StoreCatalogRequest(message: StoreCatalogRequest)
  StorePurchase(message: StorePurchase)
  StorePurchaseForCharacter(message: StorePurchaseForCharacter)
  StoreHistoryRequest(message: StoreHistoryRequest)
  RuneInstallRequest(message: RuneInstallRequest)
  RuneSlotAddRequest(message: RuneSlotAddRequest)
  RuneSlotClearRequest(message: RuneSlotClearRequest)
  RuneSlotRerollRequest(message: RuneSlotRerollRequest)
  GuildBankMoneyRequest(message: GuildBankMoneyRequest)
  GuildBankTabOpen(message: GuildBankTabOpen)
  GuildBankItemMove(message: GuildBankItemMove)
  GuildBankBagMove(message: GuildBankBagMove)
  DuelRequest(message: DuelRequest)
  DuelDecline(message: DuelDecline)
  DuelAccept(message: DuelAccept)
  DuelForfeit(message: DuelForfeit)
  DuelIgnoreRequests(message: DuelIgnoreRequests)
  PvpFlagSet(message: PvpFlagSet)
  GuildStandardChange(message: GuildStandardChange)
  HolomarkVisibility(message: HolomarkVisibility)
}

/// Why a body is not a message the client sends.
pub type ClientMessageError {
  /// No message the client sends has this number.
  UnknownMessage(message_id: Int)
  /// The body is not the message its number names.
  Malformed(message_id: Int, error: DecodeError)
}

/// The message a body holds, read by the decoder of the message its number
/// names.
pub fn decode(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(ClientMessage, ClientMessageError) {
  case message_id {
    0x0000 -> decoded(body, message_id, ping.decode, Ping)
    0x0001 -> decoded(body, message_id, pong.decode, Pong)
    0x0002 -> decoded(body, message_id, close_notice.decode, CloseNotice)
    0x0592 -> decoded(body, message_id, login_request.decode, LoginRequest)
    0x058F -> decoded(body, message_id, game_hello_reply.decode, GameHelloReply)
    0x07E0 ->
      decoded(
        body,
        message_id,
        character_select_start.decode,
        CharacterSelectStart,
      )
    0x07A4 ->
      decoded(body, message_id, realm_select_start.decode, RealmSelectStart)
    0x0244 -> decoded(body, message_id, client_wrapper.decode, ClientWrapper)
    0x038C -> decoded(body, message_id, world_message.decode, WorldMessage)
    0x01AF ->
      decoded(body, message_id, leave_ride_request.decode, LeaveRideRequest)
    0x082F ->
      decoded(body, message_id, vanity_pet_request.decode, VanityPetRequest)
    0x0144 -> decoded(body, message_id, new_look_request.decode, NewLookRequest)
    0x0255 ->
      decoded(body, message_id, costume_save_request.decode, CostumeSaveRequest)
    0x0256 ->
      decoded(body, message_id, costume_wear_request.decode, CostumeWearRequest)
    0x090F ->
      decoded(
        body,
        message_id,
        costume_look_unlock_request.decode,
        CostumeLookUnlockRequest,
      )
    0x038B ->
      decoded(
        body,
        message_id,
        costume_look_forget_request.decode,
        CostumeLookForgetRequest,
      )
    0x025B ->
      decoded(body, message_id, create_character.decode, CreateCharacter)
    0x025C ->
      decoded(
        body,
        message_id,
        create_character_carrier.decode,
        CreateCharacterCarrier,
      )
    0x00B6 -> decoded(body, message_id, bag_item_to_bank.decode, BagItemToBank)
    0x07DD -> decoded(body, message_id, play_character.decode, PlayCharacter)
    0x0352 ->
      decoded(body, message_id, delete_character.decode, DeleteCharacter)
    0x0786 ->
      decoded(body, message_id, rename_character.decode, RenameCharacter)
    0x07DF -> decoded(body, message_id, choose_realm.decode, ChooseRealm)
    0x0248 -> decoded(body, message_id, combat_log_flag.decode, CombatLogFlag)
    0x0249 -> decoded(body, message_id, combat_log_kinds.decode, CombatLogKinds)
    0x035B -> decoded(body, message_id, quest_accept.decode, QuestAccept)
    0x035D -> decoded(body, message_id, quest_turn_in.decode, QuestTurnIn)
    0x0365 -> decoded(body, message_id, quest_retry.decode, QuestRetry)
    0x035A -> decoded(body, message_id, quest_abandon.decode, QuestAbandon)
    0x0360 -> decoded(body, message_id, quest_mention.decode, QuestMention)
    0x035E -> decoded(body, message_id, quest_ignore.decode, QuestIgnore)
    0x0364 -> decoded(body, message_id, quest_track.decode, QuestTrack)
    0x06B2 ->
      decoded(body, message_id, path_change_request.decode, PathChangeRequest)
    0x06BD ->
      decoded(body, message_id, path_unlock_request.decode, PathUnlockRequest)
    0x0635 ->
      decoded(
        body,
        message_id,
        client_control_echoed.decode,
        ClientControlEchoed,
      )
    0x00F2 -> decoded(body, message_id, terrain_loaded.decode, TerrainLoaded)
    0x00BF -> decoded(body, message_id, camp_request.decode, CampRequest)
    0x00C0 -> decoded(body, message_id, camp_finished.decode, CampFinished)
    0x0637 -> decoded(body, message_id, player_movement.decode, PlayerMovement)
    0x063A ->
      decoded(body, message_id, world_zone_changed.decode, WorldZoneChanged)
    0x00D5 ->
      decoded(body, message_id, world_entry_options.decode, WorldEntryOptions)
    0x063B ->
      decoded(body, message_id, move_speed_setting.decode, MoveSpeedSetting)
    0x017E -> decoded(body, message_id, sprint.decode, Sprint)
    0x0177 -> decoded(body, message_id, toggle_weapons.decode, ToggleWeapons)
    0x00FB -> decoded(body, message_id, impact_severity.decode, ImpactSeverity)
    0x00FC -> decoded(body, message_id, fell_below_floor.decode, FellBelowFloor)
    0x01C3 -> decoded(body, message_id, send_chat_line.decode, SendChatLine)
    0x01D4 -> decoded(body, message_id, send_whisper.decode, SendWhisper)
    0x01BA ->
      decoded(
        body,
        message_id,
        chat_channel_join_request.decode,
        ChatChannelJoinRequest,
      )
    0x01BE ->
      decoded(
        body,
        message_id,
        chat_channel_leave_request.decode,
        ChatChannelLeaveRequest,
      )
    0x01BD ->
      decoded(
        body,
        message_id,
        chat_channel_kick_request.decode,
        ChatChannelKickRequest,
      )
    0x01CD ->
      decoded(
        body,
        message_id,
        chat_channel_moderator_request.decode,
        ChatChannelModeratorRequest,
      )
    0x01CE ->
      decoded(
        body,
        message_id,
        chat_channel_mute_request.decode,
        ChatChannelMuteRequest,
      )
    0x01CF ->
      decoded(
        body,
        message_id,
        chat_channel_owner_request.decode,
        ChatChannelOwnerRequest,
      )
    0x01D0 ->
      decoded(
        body,
        message_id,
        chat_channel_password_request.decode,
        ChatChannelPasswordRequest,
      )
    0x01D2 ->
      decoded(
        body,
        message_id,
        chat_channel_list_request.decode,
        ChatChannelListRequest,
      )
    0x0959 -> decoded(body, message_id, who_request.decode, WhoRequest)
    0x068E ->
      decoded(body, message_id, pet_stance_chosen.decode, PetStanceChosen)
    0x0073 ->
      decoded(body, message_id, pet_command_pressed.decode, PetCommandPressed)
    0x068A ->
      decoded(body, message_id, pet_button_pressed.decode, PetButtonPressed)
    0x0096 ->
      decoded(body, message_id, cast_bar_shortcut.decode, CastBarShortcut)
    0x009A -> decoded(body, message_id, cast_ability.decode, CastAbility)
    0x009B ->
      decoded(
        body,
        message_id,
        cast_ability_at_point.decode,
        CastAbilityAtPoint,
      )
    0x0097 -> decoded(body, message_id, cast_activate.decode, CastActivate)
    0x0098 -> decoded(body, message_id, cast_bind_point.decode, CastBindPoint)
    0x0943 -> decoded(body, message_id, item_use.decode, ItemUse)
    0x009D ->
      decoded(
        body,
        message_id,
        cast_objective_ability.decode,
        CastObjectiveAbility,
      )
    0x00B3 ->
      decoded(body, message_id, client_activate_unit.decode, ClientActivateUnit)
    0x0185 ->
      decoded(body, message_id, client_set_target.decode, ClientSetTarget)
    0x04DB -> decoded(body, message_id, ability_hold.decode, AbilityHold)
    0x00E3 ->
      decoded(
        body,
        message_id,
        client_default_attack.decode,
        ClientDefaultAttack,
      )
    0x0182 -> decoded(body, message_id, item_move.decode, ItemMove)
    0x017D -> decoded(body, message_id, item_split.decode, ItemSplit)
    0x0149 -> decoded(body, message_id, item_delete.decode, ItemDelete)
    0x015E ->
      decoded(body, message_id, item_salvage_request.decode, ItemSalvageRequest)
    0x012A ->
      decoded(
        body,
        message_id,
        supply_satchel_move_in.decode,
        SupplySatchelMoveIn,
      )
    0x0184 ->
      decoded(
        body,
        message_id,
        supply_satchel_move_out.decode,
        SupplySatchelMoveOut,
      )
    0x0151 ->
      decoded(body, message_id, amp_reset_request.decode, AmpResetRequest)
    0x0174 ->
      decoded(
        body,
        message_id,
        action_set_switch_request.decode,
        ActionSetSwitchRequest,
      )
    0x00B1 -> decoded(body, message_id, action_set_save.decode, ActionSetSave)
    0x015C -> decoded(body, message_id, dash.decode, Dash)
    0x00DE -> decoded(body, message_id, dash_press.decode, DashPress)
    0x016F ->
      decoded(body, message_id, innate_index_chosen.decode, InnateIndexChosen)
    0x07A5 -> decoded(body, message_id, replay_level_up.decode, ReplayLevelUp)
    0x0801 -> decoded(body, message_id, cancel_cast.decode, CancelCast)
    0x0802 -> decoded(body, message_id, cancel_buff.decode, CancelBuff)
    0x0805 ->
      decoded(
        body,
        message_id,
        client_side_interaction_result.decode,
        ClientSideInteractionResult,
      )
    0x0831 -> decoded(body, message_id, stuck_recall.decode, StuckRecall)
    0x015A ->
      decoded(body, message_id, choose_resurrection.decode, ChooseResurrection)
    0x023C -> decoded(body, message_id, watchdog_report.decode, WatchdogReport)
    0x0240 ->
      decoded(body, message_id, frame_time_report.decode, FrameTimeReport)
    0x023F -> decoded(body, message_id, network_report.decode, NetworkReport)
    0x023E -> decoded(body, message_id, graphics_report.decode, GraphicsReport)
    0x023D -> decoded(body, message_id, statistic_event.decode, StatisticEvent)
    0x0241 ->
      decoded(body, message_id, pre_game_activity.decode, PreGameActivity)
    0x012B -> decoded(body, message_id, client_option.decode, ClientOption)
    0x0180 -> decoded(body, message_id, scanbot_request.decode, ScanbotRequest)
    0x03ED ->
      decoded(body, message_id, own_auctions_request.decode, OwnAuctionsRequest)
    0x03EC ->
      decoded(
        body,
        message_id,
        own_commodity_orders_request.decode,
        OwnCommodityOrdersRequest,
      )
    0x0269 ->
      decoded(
        body,
        message_id,
        credd_exchange_request.decode,
        CreddExchangeRequest,
      )
    0x0093 ->
      decoded(
        body,
        message_id,
        commodity_order_cancel.decode,
        CommodityOrderCancel,
      )
    0x03E6 ->
      decoded(
        body,
        message_id,
        commodity_info_request.decode,
        CommodityInfoRequest,
      )
    0x06DA ->
      decoded(body, message_id, commodity_order_post.decode, CommodityOrderPost)
    0x0094 ->
      decoded(body, message_id, item_auction_cancel.decode, ItemAuctionCancel)
    0x055E -> decoded(body, message_id, item_auction_bid.decode, ItemAuctionBid)
    0x06DC ->
      decoded(body, message_id, item_auction_post.decode, ItemAuctionPost)
    0x07DC ->
      decoded(body, message_id, item_auction_search.decode, ItemAuctionSearch)
    0x018D -> decoded(body, message_id, trade_item_add.decode, TradeItemAdd)
    0x0190 -> decoded(body, message_id, trade_commit.decode, TradeCommit)
    0x0194 ->
      decoded(body, message_id, trade_item_remove.decode, TradeItemRemove)
    0x0197 -> decoded(body, message_id, trade_money_set.decode, TradeMoneySet)
    0x018F -> decoded(body, message_id, trade_cancel.decode, TradeCancel)
    0x018C -> decoded(body, message_id, trade_accept.decode, TradeAccept)
    0x0191 -> decoded(body, message_id, trade_decline.decode, TradeDecline)
    0x0192 -> decoded(body, message_id, trade_invite.decode, TradeInvite)
    0x0570 ->
      decoded(
        body,
        message_id,
        input_key_set_request.decode,
        InputKeySetRequest,
      )
    0x056F -> decoded(body, message_id, input_key_set.decode, InputKeySet)
    0x0571 ->
      decoded(body, message_id, input_key_set_select.decode, InputKeySetSelect)
    0x07EA ->
      decoded(body, message_id, interaction_request.decode, InteractionRequest)
    0x0356 ->
      decoded(
        body,
        message_id,
        dialog_responses_shown.decode,
        DialogResponsesShown,
      )
    0x00BE -> decoded(body, message_id, vendor_purchase.decode, VendorPurchase)
    0x0166 -> decoded(body, message_id, vendor_sale.decode, VendorSale)
    0x00BB -> decoded(body, message_id, vendor_buyback.decode, VendorBuyback)
    0x0167 -> decoded(body, message_id, vendor_sell_junk.decode, VendorSellJunk)
    0x014C -> decoded(body, message_id, vendor_repair.decode, VendorRepair)
    0x00D7 ->
      decoded(body, message_id, resource_convert.decode, ResourceConvert)
    0x084A ->
      decoded(
        body,
        message_id,
        tradeskill_additive_add.decode,
        TradeskillAdditiveAdd,
      )
    0x084D ->
      decoded(
        body,
        message_id,
        tradeskill_craft_abandon.decode,
        TradeskillCraftAbandon,
      )
    0x084F ->
      decoded(
        body,
        message_id,
        tradeskill_circuit_finish.decode,
        TradeskillCircuitFinish,
      )
    0x0850 ->
      decoded(
        body,
        message_id,
        tradeskill_grid_finish.decode,
        TradeskillGridFinish,
      )
    0x0851 ->
      decoded(
        body,
        message_id,
        tradeskill_grid_craft.decode,
        TradeskillGridCraft,
      )
    0x0852 ->
      decoded(body, message_id, tradeskill_craft.decode, TradeskillCraft)
    0x0857 ->
      decoded(body, message_id, tradeskill_learn.decode, TradeskillLearn)
    0x084E ->
      decoded(
        body,
        message_id,
        tradeskill_talent_pick.decode,
        TradeskillTalentPick,
      )
    0x0858 ->
      decoded(
        body,
        message_id,
        tradeskill_talent_reset.decode,
        TradeskillTalentReset,
      )
    0x00C5 ->
      decoded(body, message_id, challenge_choice.decode, ChallengeChoice)
    0x03B4 ->
      decoded(
        body,
        message_id,
        friendship_add_request.decode,
        FriendshipAddRequest,
      )
    0x03C1 ->
      decoded(
        body,
        message_id,
        friendship_remove_by_identity.decode,
        FriendshipRemoveByIdentity,
      )
    0x03C2 ->
      decoded(
        body,
        message_id,
        friendship_remove_by_name.decode,
        FriendshipRemoveByName,
      )
    0x03BC ->
      decoded(
        body,
        message_id,
        friendship_invite_response.decode,
        FriendshipInviteResponse,
      )
    0x03BD ->
      decoded(
        body,
        message_id,
        friendship_invites_seen.decode,
        FriendshipInvitesSeen,
      )
    0x03C7 ->
      decoded(body, message_id, friendship_set_note.decode, FriendshipSetNote)
    0x03B3 ->
      decoded(
        body,
        message_id,
        friendship_add_by_identity.decode,
        FriendshipAddByIdentity,
      )
    0x03BF ->
      decoded(
        body,
        message_id,
        friendship_locations_request.decode,
        FriendshipLocationsRequest,
      )
    0x03C8 ->
      decoded(
        body,
        message_id,
        friendship_set_note_by_name.decode,
        FriendshipSetNoteByName,
      )
    0x00B8 ->
      decoded(body, message_id, friendship_set_lock.decode, FriendshipSetLock)
    0x039B ->
      decoded(
        body,
        message_id,
        account_set_display_name.decode,
        AccountSetDisplayName,
      )
    0x039E ->
      decoded(
        body,
        message_id,
        account_set_ignore_strangers.decode,
        AccountSetIgnoreStrangers,
      )
    0x03A7 ->
      decoded(body, message_id, account_set_presence.decode, AccountSetPresence)
    0x03AC ->
      decoded(
        body,
        message_id,
        account_set_public_note.decode,
        AccountSetPublicNote,
      )
    0x03B7 ->
      decoded(
        body,
        message_id,
        account_set_auto_replies.decode,
        AccountSetAutoReplies,
      )
    0x078E ->
      decoded(body, message_id, title_show_request.decode, TitleShowRequest)
    0x07CE ->
      decoded(
        body,
        message_id,
        reward_track_claim_request.decode,
        RewardTrackClaimRequest,
      )
    0x07CC ->
      decoded(
        body,
        message_id,
        reward_rotation_request.decode,
        RewardRotationRequest,
      )
    0x0597 ->
      decoded(
        body,
        message_id,
        character_info_request.decode,
        CharacterInfoRequest,
      )
    0x0525 ->
      decoded(
        body,
        message_id,
        housing_vendor_list_request.decode,
        HousingVendorListRequest,
      )
    0x052F -> decoded(body, message_id, housing_door_use.decode, HousingDoorUse)
    0x0510 ->
      decoded(body, message_id, housing_plug_update.decode, HousingPlugUpdate)
    0x050B ->
      decoded(body, message_id, housing_decor_update.decode, HousingDecorUpdate)
    0x04E7 ->
      decoded(
        body,
        message_id,
        housing_decor_item_use.decode,
        HousingDecorItemUse,
      )
    0x053C ->
      decoded(body, message_id, housing_edit_mode.decode, HousingEditMode)
    0x04EC ->
      decoded(
        body,
        message_id,
        housing_decor_crate_all.decode,
        HousingDecorCrateAll,
      )
    0x04E6 ->
      decoded(
        body,
        message_id,
        housing_decor_prop_report.decode,
        HousingDecorPropReport,
      )
    0x0531 ->
      decoded(body, message_id, visit_home_request.decode, VisitHomeRequest)
    0x0397 ->
      decoded(
        body,
        message_id,
        account_friend_invite_by_email.decode,
        AccountFriendInviteByEmail,
      )
    0x0398 ->
      decoded(
        body,
        message_id,
        account_friend_invite_by_friend.decode,
        AccountFriendInviteByFriend,
      )
    0x03A1 ->
      decoded(
        body,
        message_id,
        account_friend_invite_answer.decode,
        AccountFriendInviteAnswer,
      )
    0x03A2 ->
      decoded(
        body,
        message_id,
        account_friend_invite_seen.decode,
        AccountFriendInviteSeen,
      )
    0x03AF ->
      decoded(
        body,
        message_id,
        account_friend_remove.decode,
        AccountFriendRemove,
      )
    0x039D ->
      decoded(
        body,
        message_id,
        account_friend_private_note_set.decode,
        AccountFriendPrivateNoteSet,
      )
    0x0512 ->
      decoded(
        body,
        message_id,
        neighbour_invite_request.decode,
        NeighbourInviteRequest,
      )
    0x0513 ->
      decoded(
        body,
        message_id,
        neighbour_invite_answer.decode,
        NeighbourInviteAnswer,
      )
    0x0515 ->
      decoded(
        body,
        message_id,
        neighbour_evict_request.decode,
        NeighbourEvictRequest,
      )
    0x0518 ->
      decoded(
        body,
        message_id,
        neighbour_level_request.decode,
        NeighbourLevelRequest,
      )
    0x00C9 ->
      decoded(
        body,
        message_id,
        residence_privacy_request.decode,
        ResidencePrivacyRequest,
      )
    0x052D ->
      decoded(body, message_id, random_homes_request.decode, RandomHomesRequest)
    0x052E ->
      decoded(body, message_id, take_me_home_request.decode, TakeMeHomeRequest)
    0x014F -> decoded(body, message_id, take_loot.decode, TakeLoot)
    0x01AD -> decoded(body, message_id, loot_vacuum.decode, LootVacuum)
    0x0839 ->
      decoded(
        body,
        message_id,
        account_item_take_request.decode,
        AccountItemTakeRequest,
      )
    0x078F ->
      decoded(
        body,
        message_id,
        daily_login_rewards_request.decode,
        DailyLoginRewardsRequest,
      )
    0x079E ->
      decoded(
        body,
        message_id,
        premium_lockbox_key_request.decode,
        PremiumLockboxKeyRequest,
      )
    0x0400 ->
      decoded(
        body,
        message_id,
        generic_unlock_request.decode,
        GenericUnlockRequest,
      )
    0x0416 -> decoded(body, message_id, group_invite.decode, GroupInvite)
    0x0422 ->
      decoded(body, message_id, group_request_join.decode, GroupRequestJoin)
    0x041A ->
      decoded(
        body,
        message_id,
        group_invite_response.decode,
        GroupInviteResponse,
      )
    0x042B -> decoded(body, message_id, group_leave.decode, GroupLeave)
    0x0428 -> decoded(body, message_id, group_kick.decode, GroupKick)
    0x0446 -> decoded(body, message_id, group_promote.decode, GroupPromote)
    0x0453 ->
      decoded(body, message_id, group_request_answer.decode, GroupRequestAnswer)
    0x0481 -> decoded(body, message_id, guild_register.decode, GuildRegister)
    0x0490 ->
      decoded(
        body,
        message_id,
        guild_invite_response.decode,
        GuildInviteResponse,
      )
    0x04B1 ->
      decoded(
        body,
        message_id,
        guild_operation_request.decode,
        GuildOperationRequest,
      )
    0x04B2 ->
      decoded(body, message_id, guild_perk_activate.decode, GuildPerkActivate)
    0x04B3 ->
      decoded(
        body,
        message_id,
        guild_bank_tab_request.decode,
        GuildBankTabRequest,
      )
    0x0168 -> decoded(body, message_id, mail_send.decode, MailSend)
    0x0122 -> decoded(body, message_id, mail_open.decode, MailOpen)
    0x011E -> decoded(body, message_id, mail_delete.decode, MailDelete)
    0x0123 -> decoded(body, message_id, mail_pay_cod.decode, MailPayCod)
    0x0124 -> decoded(body, message_id, mail_return.decode, MailReturn)
    0x0125 -> decoded(body, message_id, mail_take_all.decode, MailTakeAll)
    0x0126 -> decoded(body, message_id, mail_take_item.decode, MailTakeItem)
    0x0127 ->
      decoded(body, message_id, mail_take_credits.decode, MailTakeCredits)
    0x0830 -> decoded(body, message_id, bug_report.decode, BugReport)
    0x0833 -> decoded(body, message_id, suggestion.decode, Suggestion)
    0x06C5 -> decoded(body, message_id, player_report.decode, PlayerReport)
    0x071B ->
      decoded(body, message_id, random_roll_request.decode, RandomRollRequest)
    0x00F3 ->
      decoded(body, message_id, path_place_request.decode, PathPlaceRequest)
    0x00FF ->
      decoded(
        body,
        message_id,
        flight_purchase_request.decode,
        FlightPurchaseRequest,
      )
    0x0141 ->
      decoded(
        body,
        message_id,
        rapid_transport_request.decode,
        RapidTransportRequest,
      )
    0x014E ->
      decoded(body, message_id, chair_sit_request.decode, ChairSitRequest)
    0x037E -> decoded(body, message_id, emote_request.decode, EmoteRequest)
    0x0163 ->
      decoded(
        body,
        message_id,
        instance_settings_chosen.decode,
        InstanceSettingsChosen,
      )
    0x00D2 ->
      decoded(
        body,
        message_id,
        instance_settings_closed.decode,
        InstanceSettingsClosed,
      )
    0x0153 ->
      decoded(
        body,
        message_id,
        instance_reset_request.decode,
        InstanceResetRequest,
      )
    0x0411 ->
      decoded(body, message_id, group_instance_goto.decode, GroupInstanceGoto)
    0x057C ->
      decoded(
        body,
        message_id,
        pending_removal_leave.decode,
        PendingRemovalLeave,
      )
    0x0719 ->
      decoded(
        body,
        message_id,
        saved_instances_request.decode,
        SavedInstancesRequest,
      )
    0x07B4 ->
      decoded(
        body,
        message_id,
        saved_instances_reset_request.decode,
        SavedInstancesResetRequest,
      )
    0x05EF -> decoded(body, message_id, finder_queue.decode, FinderQueue)
    0x05F3 ->
      decoded(
        body,
        message_id,
        finder_queue_as_group.decode,
        FinderQueueAsGroup,
      )
    0x05F8 ->
      decoded(body, message_id, finder_queue_random.decode, FinderQueueRandom)
    0x05F9 ->
      decoded(
        body,
        message_id,
        finder_queue_random_as_group.decode,
        FinderQueueRandomAsGroup,
      )
    0x05B6 ->
      decoded(
        body,
        message_id,
        finder_leave_queue_as_group.decode,
        FinderLeaveQueueAsGroup,
      )
    0x05B2 ->
      decoded(body, message_id, finder_role_answer.decode, FinderRoleAnswer)
    0x05B4 ->
      decoded(
        body,
        message_id,
        finder_leave_all_queues.decode,
        FinderLeaveAllQueues,
      )
    0x05B5 ->
      decoded(body, message_id, finder_leave_queue.decode, FinderLeaveQueue)
    0x05C8 ->
      decoded(body, message_id, finder_ready_answer.decode, FinderReadyAnswer)
    0x05DA ->
      decoded(body, message_id, finder_leave_match.decode, FinderLeaveMatch)
    0x0606 -> decoded(body, message_id, finder_teleport.decode, FinderTeleport)
    0x05D1 ->
      decoded(
        body,
        message_id,
        finder_kick_vote_start.decode,
        FinderKickVoteStart,
      )
    0x0617 -> decoded(body, message_id, finder_kick_vote.decode, FinderKickVote)
    0x05D3 ->
      decoded(
        body,
        message_id,
        finder_disband_vote_start.decode,
        FinderDisbandVoteStart,
      )
    0x0624 ->
      decoded(body, message_id, finder_disband_vote.decode, FinderDisbandVote)
    0x082D ->
      decoded(
        body,
        message_id,
        store_catalog_request.decode,
        StoreCatalogRequest,
      )
    0x082A -> decoded(body, message_id, store_purchase.decode, StorePurchase)
    0x0828 ->
      decoded(
        body,
        message_id,
        store_purchase_for_character.decode,
        StorePurchaseForCharacter,
      )
    0x082E ->
      decoded(
        body,
        message_id,
        store_history_request.decode,
        StoreHistoryRequest,
      )
    0x085B ->
      decoded(body, message_id, rune_install_request.decode, RuneInstallRequest)
    0x0859 ->
      decoded(
        body,
        message_id,
        rune_slot_add_request.decode,
        RuneSlotAddRequest,
      )
    0x085A ->
      decoded(
        body,
        message_id,
        rune_slot_clear_request.decode,
        RuneSlotClearRequest,
      )
    0x085C ->
      decoded(
        body,
        message_id,
        rune_slot_reroll_request.decode,
        RuneSlotRerollRequest,
      )
    0x04A8 ->
      decoded(
        body,
        message_id,
        guild_bank_money_request.decode,
        GuildBankMoneyRequest,
      )
    0x0477 ->
      decoded(body, message_id, guild_bank_tab_open.decode, GuildBankTabOpen)
    0x0471 ->
      decoded(body, message_id, guild_bank_item_move.decode, GuildBankItemMove)
    0x0473 ->
      decoded(body, message_id, guild_bank_bag_move.decode, GuildBankBagMove)
    0x00EC -> decoded(body, message_id, duel_request.decode, DuelRequest)
    0x00E9 -> decoded(body, message_id, duel_decline.decode, DuelDecline)
    0x00E8 -> decoded(body, message_id, duel_accept.decode, DuelAccept)
    0x00EA -> decoded(body, message_id, duel_forfeit.decode, DuelForfeit)
    0x0170 ->
      decoded(body, message_id, duel_ignore_requests.decode, DuelIgnoreRequests)
    0x0173 -> decoded(body, message_id, pvp_flag_set.decode, PvpFlagSet)
    0x04A6 ->
      decoded(
        body,
        message_id,
        guild_standard_change.decode,
        GuildStandardChange,
      )
    0x010C ->
      decoded(body, message_id, holomark_visibility.decode, HolomarkVisibility)
    _ -> Error(UnknownMessage(message_id:))
  }
}

/// The bytes of a message's body, or the first field that cannot be written.
pub fn encode(message: ClientMessage) -> Result(BitArray, EncodeError) {
  case message {
    Ping(message:) -> ping.encode(message)
    Pong(message:) -> pong.encode(message)
    CloseNotice(message:) -> close_notice.encode(message)
    LoginRequest(message:) -> login_request.encode(message)
    GameHelloReply(message:) -> game_hello_reply.encode(message)
    CharacterSelectStart(message:) -> character_select_start.encode(message)
    RealmSelectStart(message:) -> realm_select_start.encode(message)
    ClientWrapper(message:) -> client_wrapper.encode(message)
    WorldMessage(message:) -> world_message.encode(message)
    LeaveRideRequest(message:) -> leave_ride_request.encode(message)
    VanityPetRequest(message:) -> vanity_pet_request.encode(message)
    NewLookRequest(message:) -> new_look_request.encode(message)
    CostumeSaveRequest(message:) -> costume_save_request.encode(message)
    CostumeWearRequest(message:) -> costume_wear_request.encode(message)
    CostumeLookUnlockRequest(message:) ->
      costume_look_unlock_request.encode(message)
    CostumeLookForgetRequest(message:) ->
      costume_look_forget_request.encode(message)
    CreateCharacter(message:) -> create_character.encode(message)
    CreateCharacterCarrier(message:) -> create_character_carrier.encode(message)
    BagItemToBank(message:) -> bag_item_to_bank.encode(message)
    PlayCharacter(message:) -> play_character.encode(message)
    DeleteCharacter(message:) -> delete_character.encode(message)
    RenameCharacter(message:) -> rename_character.encode(message)
    ChooseRealm(message:) -> choose_realm.encode(message)
    CombatLogFlag(message:) -> combat_log_flag.encode(message)
    CombatLogKinds(message:) -> combat_log_kinds.encode(message)
    QuestAccept(message:) -> quest_accept.encode(message)
    QuestTurnIn(message:) -> quest_turn_in.encode(message)
    QuestRetry(message:) -> quest_retry.encode(message)
    QuestAbandon(message:) -> quest_abandon.encode(message)
    QuestMention(message:) -> quest_mention.encode(message)
    QuestIgnore(message:) -> quest_ignore.encode(message)
    QuestTrack(message:) -> quest_track.encode(message)
    PathChangeRequest(message:) -> path_change_request.encode(message)
    PathUnlockRequest(message:) -> path_unlock_request.encode(message)
    ClientControlEchoed(message:) -> client_control_echoed.encode(message)
    TerrainLoaded(message:) -> terrain_loaded.encode(message)
    CampRequest(message:) -> camp_request.encode(message)
    CampFinished(message:) -> camp_finished.encode(message)
    PlayerMovement(message:) -> player_movement.encode(message)
    WorldZoneChanged(message:) -> world_zone_changed.encode(message)
    WorldEntryOptions(message:) -> world_entry_options.encode(message)
    MoveSpeedSetting(message:) -> move_speed_setting.encode(message)
    Sprint(message:) -> sprint.encode(message)
    ToggleWeapons(message:) -> toggle_weapons.encode(message)
    ImpactSeverity(message:) -> impact_severity.encode(message)
    FellBelowFloor(message:) -> fell_below_floor.encode(message)
    SendChatLine(message:) -> send_chat_line.encode(message)
    SendWhisper(message:) -> send_whisper.encode(message)
    ChatChannelJoinRequest(message:) ->
      chat_channel_join_request.encode(message)
    ChatChannelLeaveRequest(message:) ->
      chat_channel_leave_request.encode(message)
    ChatChannelKickRequest(message:) ->
      chat_channel_kick_request.encode(message)
    ChatChannelModeratorRequest(message:) ->
      chat_channel_moderator_request.encode(message)
    ChatChannelMuteRequest(message:) ->
      chat_channel_mute_request.encode(message)
    ChatChannelOwnerRequest(message:) ->
      chat_channel_owner_request.encode(message)
    ChatChannelPasswordRequest(message:) ->
      chat_channel_password_request.encode(message)
    ChatChannelListRequest(message:) ->
      chat_channel_list_request.encode(message)
    WhoRequest(message:) -> who_request.encode(message)
    PetStanceChosen(message:) -> pet_stance_chosen.encode(message)
    PetCommandPressed(message:) -> pet_command_pressed.encode(message)
    PetButtonPressed(message:) -> pet_button_pressed.encode(message)
    CastBarShortcut(message:) -> cast_bar_shortcut.encode(message)
    CastAbility(message:) -> cast_ability.encode(message)
    CastAbilityAtPoint(message:) -> cast_ability_at_point.encode(message)
    CastActivate(message:) -> cast_activate.encode(message)
    CastBindPoint(message:) -> cast_bind_point.encode(message)
    ItemUse(message:) -> item_use.encode(message)
    CastObjectiveAbility(message:) -> cast_objective_ability.encode(message)
    ClientActivateUnit(message:) -> client_activate_unit.encode(message)
    ClientSetTarget(message:) -> client_set_target.encode(message)
    AbilityHold(message:) -> ability_hold.encode(message)
    ClientDefaultAttack(message:) -> client_default_attack.encode(message)
    ItemMove(message:) -> item_move.encode(message)
    ItemSplit(message:) -> item_split.encode(message)
    ItemDelete(message:) -> item_delete.encode(message)
    ItemSalvageRequest(message:) -> item_salvage_request.encode(message)
    SupplySatchelMoveIn(message:) -> supply_satchel_move_in.encode(message)
    SupplySatchelMoveOut(message:) -> supply_satchel_move_out.encode(message)
    AmpResetRequest(message:) -> amp_reset_request.encode(message)
    ActionSetSwitchRequest(message:) ->
      action_set_switch_request.encode(message)
    ActionSetSave(message:) -> action_set_save.encode(message)
    Dash(message:) -> dash.encode(message)
    DashPress(message:) -> dash_press.encode(message)
    InnateIndexChosen(message:) -> innate_index_chosen.encode(message)
    ReplayLevelUp(message:) -> replay_level_up.encode(message)
    CancelCast(message:) -> cancel_cast.encode(message)
    CancelBuff(message:) -> cancel_buff.encode(message)
    ClientSideInteractionResult(message:) ->
      client_side_interaction_result.encode(message)
    StuckRecall(message:) -> stuck_recall.encode(message)
    ChooseResurrection(message:) -> choose_resurrection.encode(message)
    WatchdogReport(message:) -> watchdog_report.encode(message)
    FrameTimeReport(message:) -> frame_time_report.encode(message)
    NetworkReport(message:) -> network_report.encode(message)
    GraphicsReport(message:) -> graphics_report.encode(message)
    StatisticEvent(message:) -> statistic_event.encode(message)
    PreGameActivity(message:) -> pre_game_activity.encode(message)
    ClientOption(message:) -> client_option.encode(message)
    ScanbotRequest(message:) -> scanbot_request.encode(message)
    OwnAuctionsRequest(message:) -> own_auctions_request.encode(message)
    OwnCommodityOrdersRequest(message:) ->
      own_commodity_orders_request.encode(message)
    CreddExchangeRequest(message:) -> credd_exchange_request.encode(message)
    CommodityOrderCancel(message:) -> commodity_order_cancel.encode(message)
    CommodityInfoRequest(message:) -> commodity_info_request.encode(message)
    CommodityOrderPost(message:) -> commodity_order_post.encode(message)
    ItemAuctionCancel(message:) -> item_auction_cancel.encode(message)
    ItemAuctionBid(message:) -> item_auction_bid.encode(message)
    ItemAuctionPost(message:) -> item_auction_post.encode(message)
    ItemAuctionSearch(message:) -> item_auction_search.encode(message)
    TradeItemAdd(message:) -> trade_item_add.encode(message)
    TradeCommit(message:) -> trade_commit.encode(message)
    TradeItemRemove(message:) -> trade_item_remove.encode(message)
    TradeMoneySet(message:) -> trade_money_set.encode(message)
    TradeCancel(message:) -> trade_cancel.encode(message)
    TradeAccept(message:) -> trade_accept.encode(message)
    TradeDecline(message:) -> trade_decline.encode(message)
    TradeInvite(message:) -> trade_invite.encode(message)
    InputKeySetRequest(message:) -> input_key_set_request.encode(message)
    InputKeySet(message:) -> input_key_set.encode(message)
    InputKeySetSelect(message:) -> input_key_set_select.encode(message)
    InteractionRequest(message:) -> interaction_request.encode(message)
    DialogResponsesShown(message:) -> dialog_responses_shown.encode(message)
    VendorPurchase(message:) -> vendor_purchase.encode(message)
    VendorSale(message:) -> vendor_sale.encode(message)
    VendorBuyback(message:) -> vendor_buyback.encode(message)
    VendorSellJunk(message:) -> vendor_sell_junk.encode(message)
    VendorRepair(message:) -> vendor_repair.encode(message)
    ResourceConvert(message:) -> resource_convert.encode(message)
    TradeskillAdditiveAdd(message:) -> tradeskill_additive_add.encode(message)
    TradeskillCraftAbandon(message:) -> tradeskill_craft_abandon.encode(message)
    TradeskillCircuitFinish(message:) ->
      tradeskill_circuit_finish.encode(message)
    TradeskillGridFinish(message:) -> tradeskill_grid_finish.encode(message)
    TradeskillGridCraft(message:) -> tradeskill_grid_craft.encode(message)
    TradeskillCraft(message:) -> tradeskill_craft.encode(message)
    TradeskillLearn(message:) -> tradeskill_learn.encode(message)
    TradeskillTalentPick(message:) -> tradeskill_talent_pick.encode(message)
    TradeskillTalentReset(message:) -> tradeskill_talent_reset.encode(message)
    ChallengeChoice(message:) -> challenge_choice.encode(message)
    FriendshipAddRequest(message:) -> friendship_add_request.encode(message)
    FriendshipRemoveByIdentity(message:) ->
      friendship_remove_by_identity.encode(message)
    FriendshipRemoveByName(message:) ->
      friendship_remove_by_name.encode(message)
    FriendshipInviteResponse(message:) ->
      friendship_invite_response.encode(message)
    FriendshipInvitesSeen(message:) -> friendship_invites_seen.encode(message)
    FriendshipSetNote(message:) -> friendship_set_note.encode(message)
    FriendshipAddByIdentity(message:) ->
      friendship_add_by_identity.encode(message)
    FriendshipLocationsRequest(message:) ->
      friendship_locations_request.encode(message)
    FriendshipSetNoteByName(message:) ->
      friendship_set_note_by_name.encode(message)
    FriendshipSetLock(message:) -> friendship_set_lock.encode(message)
    AccountSetDisplayName(message:) -> account_set_display_name.encode(message)
    AccountSetIgnoreStrangers(message:) ->
      account_set_ignore_strangers.encode(message)
    AccountSetPresence(message:) -> account_set_presence.encode(message)
    AccountSetPublicNote(message:) -> account_set_public_note.encode(message)
    AccountSetAutoReplies(message:) -> account_set_auto_replies.encode(message)
    TitleShowRequest(message:) -> title_show_request.encode(message)
    RewardTrackClaimRequest(message:) ->
      reward_track_claim_request.encode(message)
    RewardRotationRequest(message:) -> reward_rotation_request.encode(message)
    CharacterInfoRequest(message:) -> character_info_request.encode(message)
    HousingVendorListRequest(message:) ->
      housing_vendor_list_request.encode(message)
    HousingDoorUse(message:) -> housing_door_use.encode(message)
    HousingPlugUpdate(message:) -> housing_plug_update.encode(message)
    HousingDecorUpdate(message:) -> housing_decor_update.encode(message)
    HousingDecorItemUse(message:) -> housing_decor_item_use.encode(message)
    HousingEditMode(message:) -> housing_edit_mode.encode(message)
    HousingDecorCrateAll(message:) -> housing_decor_crate_all.encode(message)
    HousingDecorPropReport(message:) ->
      housing_decor_prop_report.encode(message)
    VisitHomeRequest(message:) -> visit_home_request.encode(message)
    AccountFriendInviteByEmail(message:) ->
      account_friend_invite_by_email.encode(message)
    AccountFriendInviteByFriend(message:) ->
      account_friend_invite_by_friend.encode(message)
    AccountFriendInviteAnswer(message:) ->
      account_friend_invite_answer.encode(message)
    AccountFriendInviteSeen(message:) ->
      account_friend_invite_seen.encode(message)
    AccountFriendRemove(message:) -> account_friend_remove.encode(message)
    AccountFriendPrivateNoteSet(message:) ->
      account_friend_private_note_set.encode(message)
    NeighbourInviteRequest(message:) -> neighbour_invite_request.encode(message)
    NeighbourInviteAnswer(message:) -> neighbour_invite_answer.encode(message)
    NeighbourEvictRequest(message:) -> neighbour_evict_request.encode(message)
    NeighbourLevelRequest(message:) -> neighbour_level_request.encode(message)
    ResidencePrivacyRequest(message:) ->
      residence_privacy_request.encode(message)
    RandomHomesRequest(message:) -> random_homes_request.encode(message)
    TakeMeHomeRequest(message:) -> take_me_home_request.encode(message)
    TakeLoot(message:) -> take_loot.encode(message)
    LootVacuum(message:) -> loot_vacuum.encode(message)
    AccountItemTakeRequest(message:) ->
      account_item_take_request.encode(message)
    DailyLoginRewardsRequest(message:) ->
      daily_login_rewards_request.encode(message)
    PremiumLockboxKeyRequest(message:) ->
      premium_lockbox_key_request.encode(message)
    GenericUnlockRequest(message:) -> generic_unlock_request.encode(message)
    GroupInvite(message:) -> group_invite.encode(message)
    GroupRequestJoin(message:) -> group_request_join.encode(message)
    GroupInviteResponse(message:) -> group_invite_response.encode(message)
    GroupLeave(message:) -> group_leave.encode(message)
    GroupKick(message:) -> group_kick.encode(message)
    GroupPromote(message:) -> group_promote.encode(message)
    GroupRequestAnswer(message:) -> group_request_answer.encode(message)
    GuildRegister(message:) -> guild_register.encode(message)
    GuildInviteResponse(message:) -> guild_invite_response.encode(message)
    GuildOperationRequest(message:) -> guild_operation_request.encode(message)
    GuildPerkActivate(message:) -> guild_perk_activate.encode(message)
    GuildBankTabRequest(message:) -> guild_bank_tab_request.encode(message)
    MailSend(message:) -> mail_send.encode(message)
    MailOpen(message:) -> mail_open.encode(message)
    MailDelete(message:) -> mail_delete.encode(message)
    MailPayCod(message:) -> mail_pay_cod.encode(message)
    MailReturn(message:) -> mail_return.encode(message)
    MailTakeAll(message:) -> mail_take_all.encode(message)
    MailTakeItem(message:) -> mail_take_item.encode(message)
    MailTakeCredits(message:) -> mail_take_credits.encode(message)
    BugReport(message:) -> bug_report.encode(message)
    Suggestion(message:) -> suggestion.encode(message)
    PlayerReport(message:) -> player_report.encode(message)
    RandomRollRequest(message:) -> random_roll_request.encode(message)
    PathPlaceRequest(message:) -> path_place_request.encode(message)
    FlightPurchaseRequest(message:) -> flight_purchase_request.encode(message)
    RapidTransportRequest(message:) -> rapid_transport_request.encode(message)
    ChairSitRequest(message:) -> chair_sit_request.encode(message)
    EmoteRequest(message:) -> emote_request.encode(message)
    InstanceSettingsChosen(message:) -> instance_settings_chosen.encode(message)
    InstanceSettingsClosed(message:) -> instance_settings_closed.encode(message)
    InstanceResetRequest(message:) -> instance_reset_request.encode(message)
    GroupInstanceGoto(message:) -> group_instance_goto.encode(message)
    PendingRemovalLeave(message:) -> pending_removal_leave.encode(message)
    SavedInstancesRequest(message:) -> saved_instances_request.encode(message)
    SavedInstancesResetRequest(message:) ->
      saved_instances_reset_request.encode(message)
    FinderQueue(message:) -> finder_queue.encode(message)
    FinderQueueAsGroup(message:) -> finder_queue_as_group.encode(message)
    FinderQueueRandom(message:) -> finder_queue_random.encode(message)
    FinderQueueRandomAsGroup(message:) ->
      finder_queue_random_as_group.encode(message)
    FinderLeaveQueueAsGroup(message:) ->
      finder_leave_queue_as_group.encode(message)
    FinderRoleAnswer(message:) -> finder_role_answer.encode(message)
    FinderLeaveAllQueues(message:) -> finder_leave_all_queues.encode(message)
    FinderLeaveQueue(message:) -> finder_leave_queue.encode(message)
    FinderReadyAnswer(message:) -> finder_ready_answer.encode(message)
    FinderLeaveMatch(message:) -> finder_leave_match.encode(message)
    FinderTeleport(message:) -> finder_teleport.encode(message)
    FinderKickVoteStart(message:) -> finder_kick_vote_start.encode(message)
    FinderKickVote(message:) -> finder_kick_vote.encode(message)
    FinderDisbandVoteStart(message:) ->
      finder_disband_vote_start.encode(message)
    FinderDisbandVote(message:) -> finder_disband_vote.encode(message)
    StoreCatalogRequest(message:) -> store_catalog_request.encode(message)
    StorePurchase(message:) -> store_purchase.encode(message)
    StorePurchaseForCharacter(message:) ->
      store_purchase_for_character.encode(message)
    StoreHistoryRequest(message:) -> store_history_request.encode(message)
    RuneInstallRequest(message:) -> rune_install_request.encode(message)
    RuneSlotAddRequest(message:) -> rune_slot_add_request.encode(message)
    RuneSlotClearRequest(message:) -> rune_slot_clear_request.encode(message)
    RuneSlotRerollRequest(message:) -> rune_slot_reroll_request.encode(message)
    GuildBankMoneyRequest(message:) -> guild_bank_money_request.encode(message)
    GuildBankTabOpen(message:) -> guild_bank_tab_open.encode(message)
    GuildBankItemMove(message:) -> guild_bank_item_move.encode(message)
    GuildBankBagMove(message:) -> guild_bank_bag_move.encode(message)
    DuelRequest(message:) -> duel_request.encode(message)
    DuelDecline(message:) -> duel_decline.encode(message)
    DuelAccept(message:) -> duel_accept.encode(message)
    DuelForfeit(message:) -> duel_forfeit.encode(message)
    DuelIgnoreRequests(message:) -> duel_ignore_requests.encode(message)
    PvpFlagSet(message:) -> pvp_flag_set.encode(message)
    GuildStandardChange(message:) -> guild_standard_change.encode(message)
    HolomarkVisibility(message:) -> holomark_visibility.encode(message)
  }
}

/// The number of a message.
pub fn message_id(message: ClientMessage) -> Int {
  case message {
    Ping(..) -> ping.message_id
    Pong(..) -> pong.message_id
    CloseNotice(..) -> close_notice.message_id
    LoginRequest(..) -> login_request.message_id
    GameHelloReply(..) -> game_hello_reply.message_id
    CharacterSelectStart(..) -> character_select_start.message_id
    RealmSelectStart(..) -> realm_select_start.message_id
    ClientWrapper(..) -> client_wrapper.message_id
    WorldMessage(..) -> world_message.message_id
    LeaveRideRequest(..) -> leave_ride_request.message_id
    VanityPetRequest(..) -> vanity_pet_request.message_id
    NewLookRequest(..) -> new_look_request.message_id
    CostumeSaveRequest(..) -> costume_save_request.message_id
    CostumeWearRequest(..) -> costume_wear_request.message_id
    CostumeLookUnlockRequest(..) -> costume_look_unlock_request.message_id
    CostumeLookForgetRequest(..) -> costume_look_forget_request.message_id
    CreateCharacter(..) -> create_character.message_id
    CreateCharacterCarrier(..) -> create_character_carrier.message_id
    BagItemToBank(..) -> bag_item_to_bank.message_id
    PlayCharacter(..) -> play_character.message_id
    DeleteCharacter(..) -> delete_character.message_id
    RenameCharacter(..) -> rename_character.message_id
    ChooseRealm(..) -> choose_realm.message_id
    CombatLogFlag(..) -> combat_log_flag.message_id
    CombatLogKinds(..) -> combat_log_kinds.message_id
    QuestAccept(..) -> quest_accept.message_id
    QuestTurnIn(..) -> quest_turn_in.message_id
    QuestRetry(..) -> quest_retry.message_id
    QuestAbandon(..) -> quest_abandon.message_id
    QuestMention(..) -> quest_mention.message_id
    QuestIgnore(..) -> quest_ignore.message_id
    QuestTrack(..) -> quest_track.message_id
    PathChangeRequest(..) -> path_change_request.message_id
    PathUnlockRequest(..) -> path_unlock_request.message_id
    ClientControlEchoed(..) -> client_control_echoed.message_id
    TerrainLoaded(..) -> terrain_loaded.message_id
    CampRequest(..) -> camp_request.message_id
    CampFinished(..) -> camp_finished.message_id
    PlayerMovement(..) -> player_movement.message_id
    WorldZoneChanged(..) -> world_zone_changed.message_id
    WorldEntryOptions(..) -> world_entry_options.message_id
    MoveSpeedSetting(..) -> move_speed_setting.message_id
    Sprint(..) -> sprint.message_id
    ToggleWeapons(..) -> toggle_weapons.message_id
    ImpactSeverity(..) -> impact_severity.message_id
    FellBelowFloor(..) -> fell_below_floor.message_id
    SendChatLine(..) -> send_chat_line.message_id
    SendWhisper(..) -> send_whisper.message_id
    ChatChannelJoinRequest(..) -> chat_channel_join_request.message_id
    ChatChannelLeaveRequest(..) -> chat_channel_leave_request.message_id
    ChatChannelKickRequest(..) -> chat_channel_kick_request.message_id
    ChatChannelModeratorRequest(..) -> chat_channel_moderator_request.message_id
    ChatChannelMuteRequest(..) -> chat_channel_mute_request.message_id
    ChatChannelOwnerRequest(..) -> chat_channel_owner_request.message_id
    ChatChannelPasswordRequest(..) -> chat_channel_password_request.message_id
    ChatChannelListRequest(..) -> chat_channel_list_request.message_id
    WhoRequest(..) -> who_request.message_id
    PetStanceChosen(..) -> pet_stance_chosen.message_id
    PetCommandPressed(..) -> pet_command_pressed.message_id
    PetButtonPressed(..) -> pet_button_pressed.message_id
    CastBarShortcut(..) -> cast_bar_shortcut.message_id
    CastAbility(..) -> cast_ability.message_id
    CastAbilityAtPoint(..) -> cast_ability_at_point.message_id
    CastActivate(..) -> cast_activate.message_id
    CastBindPoint(..) -> cast_bind_point.message_id
    ItemUse(..) -> item_use.message_id
    CastObjectiveAbility(..) -> cast_objective_ability.message_id
    ClientActivateUnit(..) -> client_activate_unit.message_id
    ClientSetTarget(..) -> client_set_target.message_id
    AbilityHold(..) -> ability_hold.message_id
    ClientDefaultAttack(..) -> client_default_attack.message_id
    ItemMove(..) -> item_move.message_id
    ItemSplit(..) -> item_split.message_id
    ItemDelete(..) -> item_delete.message_id
    ItemSalvageRequest(..) -> item_salvage_request.message_id
    SupplySatchelMoveIn(..) -> supply_satchel_move_in.message_id
    SupplySatchelMoveOut(..) -> supply_satchel_move_out.message_id
    AmpResetRequest(..) -> amp_reset_request.message_id
    ActionSetSwitchRequest(..) -> action_set_switch_request.message_id
    ActionSetSave(..) -> action_set_save.message_id
    Dash(..) -> dash.message_id
    DashPress(..) -> dash_press.message_id
    InnateIndexChosen(..) -> innate_index_chosen.message_id
    ReplayLevelUp(..) -> replay_level_up.message_id
    CancelCast(..) -> cancel_cast.message_id
    CancelBuff(..) -> cancel_buff.message_id
    ClientSideInteractionResult(..) -> client_side_interaction_result.message_id
    StuckRecall(..) -> stuck_recall.message_id
    ChooseResurrection(..) -> choose_resurrection.message_id
    WatchdogReport(..) -> watchdog_report.message_id
    FrameTimeReport(..) -> frame_time_report.message_id
    NetworkReport(..) -> network_report.message_id
    GraphicsReport(..) -> graphics_report.message_id
    StatisticEvent(..) -> statistic_event.message_id
    PreGameActivity(..) -> pre_game_activity.message_id
    ClientOption(..) -> client_option.message_id
    ScanbotRequest(..) -> scanbot_request.message_id
    OwnAuctionsRequest(..) -> own_auctions_request.message_id
    OwnCommodityOrdersRequest(..) -> own_commodity_orders_request.message_id
    CreddExchangeRequest(..) -> credd_exchange_request.message_id
    CommodityOrderCancel(..) -> commodity_order_cancel.message_id
    CommodityInfoRequest(..) -> commodity_info_request.message_id
    CommodityOrderPost(..) -> commodity_order_post.message_id
    ItemAuctionCancel(..) -> item_auction_cancel.message_id
    ItemAuctionBid(..) -> item_auction_bid.message_id
    ItemAuctionPost(..) -> item_auction_post.message_id
    ItemAuctionSearch(..) -> item_auction_search.message_id
    TradeItemAdd(..) -> trade_item_add.message_id
    TradeCommit(..) -> trade_commit.message_id
    TradeItemRemove(..) -> trade_item_remove.message_id
    TradeMoneySet(..) -> trade_money_set.message_id
    TradeCancel(..) -> trade_cancel.message_id
    TradeAccept(..) -> trade_accept.message_id
    TradeDecline(..) -> trade_decline.message_id
    TradeInvite(..) -> trade_invite.message_id
    InputKeySetRequest(..) -> input_key_set_request.message_id
    InputKeySet(..) -> input_key_set.message_id
    InputKeySetSelect(..) -> input_key_set_select.message_id
    InteractionRequest(..) -> interaction_request.message_id
    DialogResponsesShown(..) -> dialog_responses_shown.message_id
    VendorPurchase(..) -> vendor_purchase.message_id
    VendorSale(..) -> vendor_sale.message_id
    VendorBuyback(..) -> vendor_buyback.message_id
    VendorSellJunk(..) -> vendor_sell_junk.message_id
    VendorRepair(..) -> vendor_repair.message_id
    ResourceConvert(..) -> resource_convert.message_id
    TradeskillAdditiveAdd(..) -> tradeskill_additive_add.message_id
    TradeskillCraftAbandon(..) -> tradeskill_craft_abandon.message_id
    TradeskillCircuitFinish(..) -> tradeskill_circuit_finish.message_id
    TradeskillGridFinish(..) -> tradeskill_grid_finish.message_id
    TradeskillGridCraft(..) -> tradeskill_grid_craft.message_id
    TradeskillCraft(..) -> tradeskill_craft.message_id
    TradeskillLearn(..) -> tradeskill_learn.message_id
    TradeskillTalentPick(..) -> tradeskill_talent_pick.message_id
    TradeskillTalentReset(..) -> tradeskill_talent_reset.message_id
    ChallengeChoice(..) -> challenge_choice.message_id
    FriendshipAddRequest(..) -> friendship_add_request.message_id
    FriendshipRemoveByIdentity(..) -> friendship_remove_by_identity.message_id
    FriendshipRemoveByName(..) -> friendship_remove_by_name.message_id
    FriendshipInviteResponse(..) -> friendship_invite_response.message_id
    FriendshipInvitesSeen(..) -> friendship_invites_seen.message_id
    FriendshipSetNote(..) -> friendship_set_note.message_id
    FriendshipAddByIdentity(..) -> friendship_add_by_identity.message_id
    FriendshipLocationsRequest(..) -> friendship_locations_request.message_id
    FriendshipSetNoteByName(..) -> friendship_set_note_by_name.message_id
    FriendshipSetLock(..) -> friendship_set_lock.message_id
    AccountSetDisplayName(..) -> account_set_display_name.message_id
    AccountSetIgnoreStrangers(..) -> account_set_ignore_strangers.message_id
    AccountSetPresence(..) -> account_set_presence.message_id
    AccountSetPublicNote(..) -> account_set_public_note.message_id
    AccountSetAutoReplies(..) -> account_set_auto_replies.message_id
    TitleShowRequest(..) -> title_show_request.message_id
    RewardTrackClaimRequest(..) -> reward_track_claim_request.message_id
    RewardRotationRequest(..) -> reward_rotation_request.message_id
    CharacterInfoRequest(..) -> character_info_request.message_id
    HousingVendorListRequest(..) -> housing_vendor_list_request.message_id
    HousingDoorUse(..) -> housing_door_use.message_id
    HousingPlugUpdate(..) -> housing_plug_update.message_id
    HousingDecorUpdate(..) -> housing_decor_update.message_id
    HousingDecorItemUse(..) -> housing_decor_item_use.message_id
    HousingEditMode(..) -> housing_edit_mode.message_id
    HousingDecorCrateAll(..) -> housing_decor_crate_all.message_id
    HousingDecorPropReport(..) -> housing_decor_prop_report.message_id
    VisitHomeRequest(..) -> visit_home_request.message_id
    AccountFriendInviteByEmail(..) -> account_friend_invite_by_email.message_id
    AccountFriendInviteByFriend(..) -> account_friend_invite_by_friend.message_id
    AccountFriendInviteAnswer(..) -> account_friend_invite_answer.message_id
    AccountFriendInviteSeen(..) -> account_friend_invite_seen.message_id
    AccountFriendRemove(..) -> account_friend_remove.message_id
    AccountFriendPrivateNoteSet(..) -> account_friend_private_note_set.message_id
    NeighbourInviteRequest(..) -> neighbour_invite_request.message_id
    NeighbourInviteAnswer(..) -> neighbour_invite_answer.message_id
    NeighbourEvictRequest(..) -> neighbour_evict_request.message_id
    NeighbourLevelRequest(..) -> neighbour_level_request.message_id
    ResidencePrivacyRequest(..) -> residence_privacy_request.message_id
    RandomHomesRequest(..) -> random_homes_request.message_id
    TakeMeHomeRequest(..) -> take_me_home_request.message_id
    TakeLoot(..) -> take_loot.message_id
    LootVacuum(..) -> loot_vacuum.message_id
    AccountItemTakeRequest(..) -> account_item_take_request.message_id
    DailyLoginRewardsRequest(..) -> daily_login_rewards_request.message_id
    PremiumLockboxKeyRequest(..) -> premium_lockbox_key_request.message_id
    GenericUnlockRequest(..) -> generic_unlock_request.message_id
    GroupInvite(..) -> group_invite.message_id
    GroupRequestJoin(..) -> group_request_join.message_id
    GroupInviteResponse(..) -> group_invite_response.message_id
    GroupLeave(..) -> group_leave.message_id
    GroupKick(..) -> group_kick.message_id
    GroupPromote(..) -> group_promote.message_id
    GroupRequestAnswer(..) -> group_request_answer.message_id
    GuildRegister(..) -> guild_register.message_id
    GuildInviteResponse(..) -> guild_invite_response.message_id
    GuildOperationRequest(..) -> guild_operation_request.message_id
    GuildPerkActivate(..) -> guild_perk_activate.message_id
    GuildBankTabRequest(..) -> guild_bank_tab_request.message_id
    MailSend(..) -> mail_send.message_id
    MailOpen(..) -> mail_open.message_id
    MailDelete(..) -> mail_delete.message_id
    MailPayCod(..) -> mail_pay_cod.message_id
    MailReturn(..) -> mail_return.message_id
    MailTakeAll(..) -> mail_take_all.message_id
    MailTakeItem(..) -> mail_take_item.message_id
    MailTakeCredits(..) -> mail_take_credits.message_id
    BugReport(..) -> bug_report.message_id
    Suggestion(..) -> suggestion.message_id
    PlayerReport(..) -> player_report.message_id
    RandomRollRequest(..) -> random_roll_request.message_id
    PathPlaceRequest(..) -> path_place_request.message_id
    FlightPurchaseRequest(..) -> flight_purchase_request.message_id
    RapidTransportRequest(..) -> rapid_transport_request.message_id
    ChairSitRequest(..) -> chair_sit_request.message_id
    EmoteRequest(..) -> emote_request.message_id
    InstanceSettingsChosen(..) -> instance_settings_chosen.message_id
    InstanceSettingsClosed(..) -> instance_settings_closed.message_id
    InstanceResetRequest(..) -> instance_reset_request.message_id
    GroupInstanceGoto(..) -> group_instance_goto.message_id
    PendingRemovalLeave(..) -> pending_removal_leave.message_id
    SavedInstancesRequest(..) -> saved_instances_request.message_id
    SavedInstancesResetRequest(..) -> saved_instances_reset_request.message_id
    FinderQueue(..) -> finder_queue.message_id
    FinderQueueAsGroup(..) -> finder_queue_as_group.message_id
    FinderQueueRandom(..) -> finder_queue_random.message_id
    FinderQueueRandomAsGroup(..) -> finder_queue_random_as_group.message_id
    FinderLeaveQueueAsGroup(..) -> finder_leave_queue_as_group.message_id
    FinderRoleAnswer(..) -> finder_role_answer.message_id
    FinderLeaveAllQueues(..) -> finder_leave_all_queues.message_id
    FinderLeaveQueue(..) -> finder_leave_queue.message_id
    FinderReadyAnswer(..) -> finder_ready_answer.message_id
    FinderLeaveMatch(..) -> finder_leave_match.message_id
    FinderTeleport(..) -> finder_teleport.message_id
    FinderKickVoteStart(..) -> finder_kick_vote_start.message_id
    FinderKickVote(..) -> finder_kick_vote.message_id
    FinderDisbandVoteStart(..) -> finder_disband_vote_start.message_id
    FinderDisbandVote(..) -> finder_disband_vote.message_id
    StoreCatalogRequest(..) -> store_catalog_request.message_id
    StorePurchase(..) -> store_purchase.message_id
    StorePurchaseForCharacter(..) -> store_purchase_for_character.message_id
    StoreHistoryRequest(..) -> store_history_request.message_id
    RuneInstallRequest(..) -> rune_install_request.message_id
    RuneSlotAddRequest(..) -> rune_slot_add_request.message_id
    RuneSlotClearRequest(..) -> rune_slot_clear_request.message_id
    RuneSlotRerollRequest(..) -> rune_slot_reroll_request.message_id
    GuildBankMoneyRequest(..) -> guild_bank_money_request.message_id
    GuildBankTabOpen(..) -> guild_bank_tab_open.message_id
    GuildBankItemMove(..) -> guild_bank_item_move.message_id
    GuildBankBagMove(..) -> guild_bank_bag_move.message_id
    DuelRequest(..) -> duel_request.message_id
    DuelDecline(..) -> duel_decline.message_id
    DuelAccept(..) -> duel_accept.message_id
    DuelForfeit(..) -> duel_forfeit.message_id
    DuelIgnoreRequests(..) -> duel_ignore_requests.message_id
    PvpFlagSet(..) -> pvp_flag_set.message_id
    GuildStandardChange(..) -> guild_standard_change.message_id
    HolomarkVisibility(..) -> holomark_visibility.message_id
  }
}

/// The whole frame a message carries in its body.
pub fn inner_frame(message: ClientMessage) -> Option(BitArray) {
  case message {
    ClientWrapper(message:) -> Some(message.inner_frame)
    WorldMessage(message:) -> Some(message.inner_frame)
    CreateCharacterCarrier(message:) -> Some(message.inner_frame)
    Ping(..)
    | Pong(..)
    | CloseNotice(..)
    | LoginRequest(..)
    | GameHelloReply(..)
    | CharacterSelectStart(..)
    | RealmSelectStart(..)
    | LeaveRideRequest(..)
    | VanityPetRequest(..)
    | NewLookRequest(..)
    | CostumeSaveRequest(..)
    | CostumeWearRequest(..)
    | CostumeLookUnlockRequest(..)
    | CostumeLookForgetRequest(..)
    | CreateCharacter(..)
    | BagItemToBank(..)
    | PlayCharacter(..)
    | DeleteCharacter(..)
    | RenameCharacter(..)
    | ChooseRealm(..)
    | CombatLogFlag(..)
    | CombatLogKinds(..)
    | QuestAccept(..)
    | QuestTurnIn(..)
    | QuestRetry(..)
    | QuestAbandon(..)
    | QuestMention(..)
    | QuestIgnore(..)
    | QuestTrack(..)
    | PathChangeRequest(..)
    | PathUnlockRequest(..)
    | ClientControlEchoed(..)
    | TerrainLoaded(..)
    | CampRequest(..)
    | CampFinished(..)
    | PlayerMovement(..)
    | WorldZoneChanged(..)
    | WorldEntryOptions(..)
    | MoveSpeedSetting(..)
    | Sprint(..)
    | ToggleWeapons(..)
    | ImpactSeverity(..)
    | FellBelowFloor(..)
    | SendChatLine(..)
    | SendWhisper(..)
    | ChatChannelJoinRequest(..)
    | ChatChannelLeaveRequest(..)
    | ChatChannelKickRequest(..)
    | ChatChannelModeratorRequest(..)
    | ChatChannelMuteRequest(..)
    | ChatChannelOwnerRequest(..)
    | ChatChannelPasswordRequest(..)
    | ChatChannelListRequest(..)
    | WhoRequest(..)
    | PetStanceChosen(..)
    | PetCommandPressed(..)
    | PetButtonPressed(..)
    | CastBarShortcut(..)
    | CastAbility(..)
    | CastAbilityAtPoint(..)
    | CastActivate(..)
    | CastBindPoint(..)
    | ItemUse(..)
    | CastObjectiveAbility(..)
    | ClientActivateUnit(..)
    | ClientSetTarget(..)
    | AbilityHold(..)
    | ClientDefaultAttack(..)
    | ItemMove(..)
    | ItemSplit(..)
    | ItemDelete(..)
    | ItemSalvageRequest(..)
    | SupplySatchelMoveIn(..)
    | SupplySatchelMoveOut(..)
    | AmpResetRequest(..)
    | ActionSetSwitchRequest(..)
    | ActionSetSave(..)
    | Dash(..)
    | DashPress(..)
    | InnateIndexChosen(..)
    | ReplayLevelUp(..)
    | CancelCast(..)
    | CancelBuff(..)
    | ClientSideInteractionResult(..)
    | StuckRecall(..)
    | ChooseResurrection(..)
    | WatchdogReport(..)
    | FrameTimeReport(..)
    | NetworkReport(..)
    | GraphicsReport(..)
    | StatisticEvent(..)
    | PreGameActivity(..)
    | ClientOption(..)
    | ScanbotRequest(..)
    | OwnAuctionsRequest(..)
    | OwnCommodityOrdersRequest(..)
    | CreddExchangeRequest(..)
    | CommodityOrderCancel(..)
    | CommodityInfoRequest(..)
    | CommodityOrderPost(..)
    | ItemAuctionCancel(..)
    | ItemAuctionBid(..)
    | ItemAuctionPost(..)
    | ItemAuctionSearch(..)
    | TradeItemAdd(..)
    | TradeCommit(..)
    | TradeItemRemove(..)
    | TradeMoneySet(..)
    | TradeCancel(..)
    | TradeAccept(..)
    | TradeDecline(..)
    | TradeInvite(..)
    | InputKeySetRequest(..)
    | InputKeySet(..)
    | InputKeySetSelect(..)
    | InteractionRequest(..)
    | DialogResponsesShown(..)
    | VendorPurchase(..)
    | VendorSale(..)
    | VendorBuyback(..)
    | VendorSellJunk(..)
    | VendorRepair(..)
    | ResourceConvert(..)
    | TradeskillAdditiveAdd(..)
    | TradeskillCraftAbandon(..)
    | TradeskillCircuitFinish(..)
    | TradeskillGridFinish(..)
    | TradeskillGridCraft(..)
    | TradeskillCraft(..)
    | TradeskillLearn(..)
    | TradeskillTalentPick(..)
    | TradeskillTalentReset(..)
    | ChallengeChoice(..)
    | FriendshipAddRequest(..)
    | FriendshipRemoveByIdentity(..)
    | FriendshipRemoveByName(..)
    | FriendshipInviteResponse(..)
    | FriendshipInvitesSeen(..)
    | FriendshipSetNote(..)
    | FriendshipAddByIdentity(..)
    | FriendshipLocationsRequest(..)
    | FriendshipSetNoteByName(..)
    | FriendshipSetLock(..)
    | AccountSetDisplayName(..)
    | AccountSetIgnoreStrangers(..)
    | AccountSetPresence(..)
    | AccountSetPublicNote(..)
    | AccountSetAutoReplies(..)
    | TitleShowRequest(..)
    | RewardTrackClaimRequest(..)
    | RewardRotationRequest(..)
    | CharacterInfoRequest(..)
    | HousingVendorListRequest(..)
    | HousingDoorUse(..)
    | HousingPlugUpdate(..)
    | HousingDecorUpdate(..)
    | HousingDecorItemUse(..)
    | HousingEditMode(..)
    | HousingDecorCrateAll(..)
    | HousingDecorPropReport(..)
    | VisitHomeRequest(..)
    | AccountFriendInviteByEmail(..)
    | AccountFriendInviteByFriend(..)
    | AccountFriendInviteAnswer(..)
    | AccountFriendInviteSeen(..)
    | AccountFriendRemove(..)
    | AccountFriendPrivateNoteSet(..)
    | NeighbourInviteRequest(..)
    | NeighbourInviteAnswer(..)
    | NeighbourEvictRequest(..)
    | NeighbourLevelRequest(..)
    | ResidencePrivacyRequest(..)
    | RandomHomesRequest(..)
    | TakeMeHomeRequest(..)
    | TakeLoot(..)
    | LootVacuum(..)
    | AccountItemTakeRequest(..)
    | DailyLoginRewardsRequest(..)
    | PremiumLockboxKeyRequest(..)
    | GenericUnlockRequest(..)
    | GroupInvite(..)
    | GroupRequestJoin(..)
    | GroupInviteResponse(..)
    | GroupLeave(..)
    | GroupKick(..)
    | GroupPromote(..)
    | GroupRequestAnswer(..)
    | GuildRegister(..)
    | GuildInviteResponse(..)
    | GuildOperationRequest(..)
    | GuildPerkActivate(..)
    | GuildBankTabRequest(..)
    | MailSend(..)
    | MailOpen(..)
    | MailDelete(..)
    | MailPayCod(..)
    | MailReturn(..)
    | MailTakeAll(..)
    | MailTakeItem(..)
    | MailTakeCredits(..)
    | BugReport(..)
    | Suggestion(..)
    | PlayerReport(..)
    | RandomRollRequest(..)
    | PathPlaceRequest(..)
    | FlightPurchaseRequest(..)
    | RapidTransportRequest(..)
    | ChairSitRequest(..)
    | EmoteRequest(..)
    | InstanceSettingsChosen(..)
    | InstanceSettingsClosed(..)
    | InstanceResetRequest(..)
    | GroupInstanceGoto(..)
    | PendingRemovalLeave(..)
    | SavedInstancesRequest(..)
    | SavedInstancesResetRequest(..)
    | FinderQueue(..)
    | FinderQueueAsGroup(..)
    | FinderQueueRandom(..)
    | FinderQueueRandomAsGroup(..)
    | FinderLeaveQueueAsGroup(..)
    | FinderRoleAnswer(..)
    | FinderLeaveAllQueues(..)
    | FinderLeaveQueue(..)
    | FinderReadyAnswer(..)
    | FinderLeaveMatch(..)
    | FinderTeleport(..)
    | FinderKickVoteStart(..)
    | FinderKickVote(..)
    | FinderDisbandVoteStart(..)
    | FinderDisbandVote(..)
    | StoreCatalogRequest(..)
    | StorePurchase(..)
    | StorePurchaseForCharacter(..)
    | StoreHistoryRequest(..)
    | RuneInstallRequest(..)
    | RuneSlotAddRequest(..)
    | RuneSlotClearRequest(..)
    | RuneSlotRerollRequest(..)
    | GuildBankMoneyRequest(..)
    | GuildBankTabOpen(..)
    | GuildBankItemMove(..)
    | GuildBankBagMove(..)
    | DuelRequest(..)
    | DuelDecline(..)
    | DuelAccept(..)
    | DuelForfeit(..)
    | DuelIgnoreRequests(..)
    | PvpFlagSet(..)
    | GuildStandardChange(..)
    | HolomarkVisibility(..) -> None
  }
}

/// The name of a message in the schema.
pub fn name(message: ClientMessage) -> String {
  case message {
    Ping(..) -> "ping"
    Pong(..) -> "pong"
    CloseNotice(..) -> "close_notice"
    LoginRequest(..) -> "login_request"
    GameHelloReply(..) -> "game_hello_reply"
    CharacterSelectStart(..) -> "character_select_start"
    RealmSelectStart(..) -> "realm_select_start"
    ClientWrapper(..) -> "client_wrapper"
    WorldMessage(..) -> "world_message"
    LeaveRideRequest(..) -> "leave_ride_request"
    VanityPetRequest(..) -> "vanity_pet_request"
    NewLookRequest(..) -> "new_look_request"
    CostumeSaveRequest(..) -> "costume_save_request"
    CostumeWearRequest(..) -> "costume_wear_request"
    CostumeLookUnlockRequest(..) -> "costume_look_unlock_request"
    CostumeLookForgetRequest(..) -> "costume_look_forget_request"
    CreateCharacter(..) -> "create_character"
    CreateCharacterCarrier(..) -> "create_character_carrier"
    BagItemToBank(..) -> "bag_item_to_bank"
    PlayCharacter(..) -> "play_character"
    DeleteCharacter(..) -> "delete_character"
    RenameCharacter(..) -> "rename_character"
    ChooseRealm(..) -> "choose_realm"
    CombatLogFlag(..) -> "combat_log_flag"
    CombatLogKinds(..) -> "combat_log_kinds"
    QuestAccept(..) -> "quest_accept"
    QuestTurnIn(..) -> "quest_turn_in"
    QuestRetry(..) -> "quest_retry"
    QuestAbandon(..) -> "quest_abandon"
    QuestMention(..) -> "quest_mention"
    QuestIgnore(..) -> "quest_ignore"
    QuestTrack(..) -> "quest_track"
    PathChangeRequest(..) -> "path_change_request"
    PathUnlockRequest(..) -> "path_unlock_request"
    ClientControlEchoed(..) -> "client_control_echoed"
    TerrainLoaded(..) -> "terrain_loaded"
    CampRequest(..) -> "camp_request"
    CampFinished(..) -> "camp_finished"
    PlayerMovement(..) -> "player_movement"
    WorldZoneChanged(..) -> "world_zone_changed"
    WorldEntryOptions(..) -> "world_entry_options"
    MoveSpeedSetting(..) -> "move_speed_setting"
    Sprint(..) -> "sprint"
    ToggleWeapons(..) -> "toggle_weapons"
    ImpactSeverity(..) -> "impact_severity"
    FellBelowFloor(..) -> "fell_below_floor"
    SendChatLine(..) -> "send_chat_line"
    SendWhisper(..) -> "send_whisper"
    ChatChannelJoinRequest(..) -> "chat_channel_join_request"
    ChatChannelLeaveRequest(..) -> "chat_channel_leave_request"
    ChatChannelKickRequest(..) -> "chat_channel_kick_request"
    ChatChannelModeratorRequest(..) -> "chat_channel_moderator_request"
    ChatChannelMuteRequest(..) -> "chat_channel_mute_request"
    ChatChannelOwnerRequest(..) -> "chat_channel_owner_request"
    ChatChannelPasswordRequest(..) -> "chat_channel_password_request"
    ChatChannelListRequest(..) -> "chat_channel_list_request"
    WhoRequest(..) -> "who_request"
    PetStanceChosen(..) -> "pet_stance_chosen"
    PetCommandPressed(..) -> "pet_command_pressed"
    PetButtonPressed(..) -> "pet_button_pressed"
    CastBarShortcut(..) -> "cast_bar_shortcut"
    CastAbility(..) -> "cast_ability"
    CastAbilityAtPoint(..) -> "cast_ability_at_point"
    CastActivate(..) -> "cast_activate"
    CastBindPoint(..) -> "cast_bind_point"
    ItemUse(..) -> "item_use"
    CastObjectiveAbility(..) -> "cast_objective_ability"
    ClientActivateUnit(..) -> "client_activate_unit"
    ClientSetTarget(..) -> "client_set_target"
    AbilityHold(..) -> "ability_hold"
    ClientDefaultAttack(..) -> "client_default_attack"
    ItemMove(..) -> "item_move"
    ItemSplit(..) -> "item_split"
    ItemDelete(..) -> "item_delete"
    ItemSalvageRequest(..) -> "item_salvage_request"
    SupplySatchelMoveIn(..) -> "supply_satchel_move_in"
    SupplySatchelMoveOut(..) -> "supply_satchel_move_out"
    AmpResetRequest(..) -> "amp_reset_request"
    ActionSetSwitchRequest(..) -> "action_set_switch_request"
    ActionSetSave(..) -> "action_set_save"
    Dash(..) -> "dash"
    DashPress(..) -> "dash_press"
    InnateIndexChosen(..) -> "innate_index_chosen"
    ReplayLevelUp(..) -> "replay_level_up"
    CancelCast(..) -> "cancel_cast"
    CancelBuff(..) -> "cancel_buff"
    ClientSideInteractionResult(..) -> "client_side_interaction_result"
    StuckRecall(..) -> "stuck_recall"
    ChooseResurrection(..) -> "choose_resurrection"
    WatchdogReport(..) -> "watchdog_report"
    FrameTimeReport(..) -> "frame_time_report"
    NetworkReport(..) -> "network_report"
    GraphicsReport(..) -> "graphics_report"
    StatisticEvent(..) -> "statistic_event"
    PreGameActivity(..) -> "pre_game_activity"
    ClientOption(..) -> "client_option"
    ScanbotRequest(..) -> "scanbot_request"
    OwnAuctionsRequest(..) -> "own_auctions_request"
    OwnCommodityOrdersRequest(..) -> "own_commodity_orders_request"
    CreddExchangeRequest(..) -> "credd_exchange_request"
    CommodityOrderCancel(..) -> "commodity_order_cancel"
    CommodityInfoRequest(..) -> "commodity_info_request"
    CommodityOrderPost(..) -> "commodity_order_post"
    ItemAuctionCancel(..) -> "item_auction_cancel"
    ItemAuctionBid(..) -> "item_auction_bid"
    ItemAuctionPost(..) -> "item_auction_post"
    ItemAuctionSearch(..) -> "item_auction_search"
    TradeItemAdd(..) -> "trade_item_add"
    TradeCommit(..) -> "trade_commit"
    TradeItemRemove(..) -> "trade_item_remove"
    TradeMoneySet(..) -> "trade_money_set"
    TradeCancel(..) -> "trade_cancel"
    TradeAccept(..) -> "trade_accept"
    TradeDecline(..) -> "trade_decline"
    TradeInvite(..) -> "trade_invite"
    InputKeySetRequest(..) -> "input_key_set_request"
    InputKeySet(..) -> "input_key_set"
    InputKeySetSelect(..) -> "input_key_set_select"
    InteractionRequest(..) -> "interaction_request"
    DialogResponsesShown(..) -> "dialog_responses_shown"
    VendorPurchase(..) -> "vendor_purchase"
    VendorSale(..) -> "vendor_sale"
    VendorBuyback(..) -> "vendor_buyback"
    VendorSellJunk(..) -> "vendor_sell_junk"
    VendorRepair(..) -> "vendor_repair"
    ResourceConvert(..) -> "resource_convert"
    TradeskillAdditiveAdd(..) -> "tradeskill_additive_add"
    TradeskillCraftAbandon(..) -> "tradeskill_craft_abandon"
    TradeskillCircuitFinish(..) -> "tradeskill_circuit_finish"
    TradeskillGridFinish(..) -> "tradeskill_grid_finish"
    TradeskillGridCraft(..) -> "tradeskill_grid_craft"
    TradeskillCraft(..) -> "tradeskill_craft"
    TradeskillLearn(..) -> "tradeskill_learn"
    TradeskillTalentPick(..) -> "tradeskill_talent_pick"
    TradeskillTalentReset(..) -> "tradeskill_talent_reset"
    ChallengeChoice(..) -> "challenge_choice"
    FriendshipAddRequest(..) -> "friendship_add_request"
    FriendshipRemoveByIdentity(..) -> "friendship_remove_by_identity"
    FriendshipRemoveByName(..) -> "friendship_remove_by_name"
    FriendshipInviteResponse(..) -> "friendship_invite_response"
    FriendshipInvitesSeen(..) -> "friendship_invites_seen"
    FriendshipSetNote(..) -> "friendship_set_note"
    FriendshipAddByIdentity(..) -> "friendship_add_by_identity"
    FriendshipLocationsRequest(..) -> "friendship_locations_request"
    FriendshipSetNoteByName(..) -> "friendship_set_note_by_name"
    FriendshipSetLock(..) -> "friendship_set_lock"
    AccountSetDisplayName(..) -> "account_set_display_name"
    AccountSetIgnoreStrangers(..) -> "account_set_ignore_strangers"
    AccountSetPresence(..) -> "account_set_presence"
    AccountSetPublicNote(..) -> "account_set_public_note"
    AccountSetAutoReplies(..) -> "account_set_auto_replies"
    TitleShowRequest(..) -> "title_show_request"
    RewardTrackClaimRequest(..) -> "reward_track_claim_request"
    RewardRotationRequest(..) -> "reward_rotation_request"
    CharacterInfoRequest(..) -> "character_info_request"
    HousingVendorListRequest(..) -> "housing_vendor_list_request"
    HousingDoorUse(..) -> "housing_door_use"
    HousingPlugUpdate(..) -> "housing_plug_update"
    HousingDecorUpdate(..) -> "housing_decor_update"
    HousingDecorItemUse(..) -> "housing_decor_item_use"
    HousingEditMode(..) -> "housing_edit_mode"
    HousingDecorCrateAll(..) -> "housing_decor_crate_all"
    HousingDecorPropReport(..) -> "housing_decor_prop_report"
    VisitHomeRequest(..) -> "visit_home_request"
    AccountFriendInviteByEmail(..) -> "account_friend_invite_by_email"
    AccountFriendInviteByFriend(..) -> "account_friend_invite_by_friend"
    AccountFriendInviteAnswer(..) -> "account_friend_invite_answer"
    AccountFriendInviteSeen(..) -> "account_friend_invite_seen"
    AccountFriendRemove(..) -> "account_friend_remove"
    AccountFriendPrivateNoteSet(..) -> "account_friend_private_note_set"
    NeighbourInviteRequest(..) -> "neighbour_invite_request"
    NeighbourInviteAnswer(..) -> "neighbour_invite_answer"
    NeighbourEvictRequest(..) -> "neighbour_evict_request"
    NeighbourLevelRequest(..) -> "neighbour_level_request"
    ResidencePrivacyRequest(..) -> "residence_privacy_request"
    RandomHomesRequest(..) -> "random_homes_request"
    TakeMeHomeRequest(..) -> "take_me_home_request"
    TakeLoot(..) -> "take_loot"
    LootVacuum(..) -> "loot_vacuum"
    AccountItemTakeRequest(..) -> "account_item_take_request"
    DailyLoginRewardsRequest(..) -> "daily_login_rewards_request"
    PremiumLockboxKeyRequest(..) -> "premium_lockbox_key_request"
    GenericUnlockRequest(..) -> "generic_unlock_request"
    GroupInvite(..) -> "group_invite"
    GroupRequestJoin(..) -> "group_request_join"
    GroupInviteResponse(..) -> "group_invite_response"
    GroupLeave(..) -> "group_leave"
    GroupKick(..) -> "group_kick"
    GroupPromote(..) -> "group_promote"
    GroupRequestAnswer(..) -> "group_request_answer"
    GuildRegister(..) -> "guild_register"
    GuildInviteResponse(..) -> "guild_invite_response"
    GuildOperationRequest(..) -> "guild_operation_request"
    GuildPerkActivate(..) -> "guild_perk_activate"
    GuildBankTabRequest(..) -> "guild_bank_tab_request"
    MailSend(..) -> "mail_send"
    MailOpen(..) -> "mail_open"
    MailDelete(..) -> "mail_delete"
    MailPayCod(..) -> "mail_pay_cod"
    MailReturn(..) -> "mail_return"
    MailTakeAll(..) -> "mail_take_all"
    MailTakeItem(..) -> "mail_take_item"
    MailTakeCredits(..) -> "mail_take_credits"
    BugReport(..) -> "bug_report"
    Suggestion(..) -> "suggestion"
    PlayerReport(..) -> "player_report"
    RandomRollRequest(..) -> "random_roll_request"
    PathPlaceRequest(..) -> "path_place_request"
    FlightPurchaseRequest(..) -> "flight_purchase_request"
    RapidTransportRequest(..) -> "rapid_transport_request"
    ChairSitRequest(..) -> "chair_sit_request"
    EmoteRequest(..) -> "emote_request"
    InstanceSettingsChosen(..) -> "instance_settings_chosen"
    InstanceSettingsClosed(..) -> "instance_settings_closed"
    InstanceResetRequest(..) -> "instance_reset_request"
    GroupInstanceGoto(..) -> "group_instance_goto"
    PendingRemovalLeave(..) -> "pending_removal_leave"
    SavedInstancesRequest(..) -> "saved_instances_request"
    SavedInstancesResetRequest(..) -> "saved_instances_reset_request"
    FinderQueue(..) -> "finder_queue"
    FinderQueueAsGroup(..) -> "finder_queue_as_group"
    FinderQueueRandom(..) -> "finder_queue_random"
    FinderQueueRandomAsGroup(..) -> "finder_queue_random_as_group"
    FinderLeaveQueueAsGroup(..) -> "finder_leave_queue_as_group"
    FinderRoleAnswer(..) -> "finder_role_answer"
    FinderLeaveAllQueues(..) -> "finder_leave_all_queues"
    FinderLeaveQueue(..) -> "finder_leave_queue"
    FinderReadyAnswer(..) -> "finder_ready_answer"
    FinderLeaveMatch(..) -> "finder_leave_match"
    FinderTeleport(..) -> "finder_teleport"
    FinderKickVoteStart(..) -> "finder_kick_vote_start"
    FinderKickVote(..) -> "finder_kick_vote"
    FinderDisbandVoteStart(..) -> "finder_disband_vote_start"
    FinderDisbandVote(..) -> "finder_disband_vote"
    StoreCatalogRequest(..) -> "store_catalog_request"
    StorePurchase(..) -> "store_purchase"
    StorePurchaseForCharacter(..) -> "store_purchase_for_character"
    StoreHistoryRequest(..) -> "store_history_request"
    RuneInstallRequest(..) -> "rune_install_request"
    RuneSlotAddRequest(..) -> "rune_slot_add_request"
    RuneSlotClearRequest(..) -> "rune_slot_clear_request"
    RuneSlotRerollRequest(..) -> "rune_slot_reroll_request"
    GuildBankMoneyRequest(..) -> "guild_bank_money_request"
    GuildBankTabOpen(..) -> "guild_bank_tab_open"
    GuildBankItemMove(..) -> "guild_bank_item_move"
    GuildBankBagMove(..) -> "guild_bank_bag_move"
    DuelRequest(..) -> "duel_request"
    DuelDecline(..) -> "duel_decline"
    DuelAccept(..) -> "duel_accept"
    DuelForfeit(..) -> "duel_forfeit"
    DuelIgnoreRequests(..) -> "duel_ignore_requests"
    PvpFlagSet(..) -> "pvp_flag_set"
    GuildStandardChange(..) -> "guild_standard_change"
    HolomarkVisibility(..) -> "holomark_visibility"
  }
}

fn decoded(
  body: BitArray,
  message_id: Int,
  decode: fn(BitArray) -> Result(message, DecodeError),
  variant: fn(message) -> ClientMessage,
) -> Result(ClientMessage, ClientMessageError) {
  case decode(body) {
    Ok(message) -> Ok(variant(message))
    Error(error) -> Error(Malformed(message_id:, error:))
  }
}
