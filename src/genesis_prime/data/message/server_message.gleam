//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// Every message the server sends, by its number, for reading back what a
//// server wrote: a variant for each message of the schema that travels server
//// to client or either way, `decode` to read a body by its message's number
//// and `name` to give its name in the schema. A number several messages share
//// is read by each in turn, the messages that fix a field of their own before
//// those that fix none and each kind in the schema's order, and the first that
//// reads the body is the message. A number no such message has is reported as
//// unknown.

import genesis_prime/data/message/ability_charges.{type AbilityCharges}
import genesis_prime/data/message/ability_points.{type AbilityPoints}
import genesis_prime/data/message/ability_tiers.{type AbilityTiers}
import genesis_prime/data/message/account_currency_list.{
  type AccountCurrencyList,
}
import genesis_prime/data/message/account_currency_set.{type AccountCurrencySet}
import genesis_prime/data/message/account_display_name.{type AccountDisplayName}
import genesis_prime/data/message/account_entitlement_changed.{
  type AccountEntitlementChanged,
}
import genesis_prime/data/message/account_entitlements.{type AccountEntitlements}
import genesis_prime/data/message/account_friend_character_offline.{
  type AccountFriendCharacterOffline,
}
import genesis_prime/data/message/account_friend_characters_online.{
  type AccountFriendCharactersOnline,
}
import genesis_prime/data/message/account_friend_invite_removed.{
  type AccountFriendInviteRemoved,
}
import genesis_prime/data/message/account_friend_invites_received.{
  type AccountFriendInvitesReceived,
}
import genesis_prime/data/message/account_friend_last_online.{
  type AccountFriendLastOnline,
}
import genesis_prime/data/message/account_friend_level_changed.{
  type AccountFriendLevelChanged,
}
import genesis_prime/data/message/account_friend_private_note.{
  type AccountFriendPrivateNote,
}
import genesis_prime/data/message/account_friend_removed.{
  type AccountFriendRemoved,
}
import genesis_prime/data/message/account_friend_zones.{type AccountFriendZones}
import genesis_prime/data/message/account_friends_received.{
  type AccountFriendsReceived,
}
import genesis_prime/data/message/account_item_added.{type AccountItemAdded}
import genesis_prime/data/message/account_item_list.{type AccountItemList}
import genesis_prime/data/message/account_item_removed.{type AccountItemRemoved}
import genesis_prime/data/message/account_operation_result.{
  type AccountOperationResult,
}
import genesis_prime/data/message/account_presence.{type AccountPresence}
import genesis_prime/data/message/account_privacy_flags.{
  type AccountPrivacyFlags,
}
import genesis_prime/data/message/account_public_note.{type AccountPublicNote}
import genesis_prime/data/message/achievement_list.{type AchievementList}
import genesis_prime/data/message/achievement_update.{type AchievementUpdate}
import genesis_prime/data/message/action_bar_shortcuts.{type ActionBarShortcuts}
import genesis_prime/data/message/action_set.{type ActionSet}
import genesis_prime/data/message/action_set_amps.{type ActionSetAmps}
import genesis_prime/data/message/action_set_saved.{type ActionSetSaved}
import genesis_prime/data/message/action_set_switch_result.{
  type ActionSetSwitchResult,
}
import genesis_prime/data/message/amp_reset_result.{type AmpResetResult}
import genesis_prime/data/message/bind_point.{type BindPoint}
import genesis_prime/data/message/bit_stream.{type DecodeError}
import genesis_prime/data/message/buyback_added.{type BuybackAdded}
import genesis_prime/data/message/buyback_list.{type BuybackList}
import genesis_prime/data/message/buyback_removed.{type BuybackRemoved}
import genesis_prime/data/message/camp_countdown.{type CampCountdown}
import genesis_prime/data/message/challenge_event.{type ChallengeEvent}
import genesis_prime/data/message/challenge_records.{type ChallengeRecords}
import genesis_prime/data/message/challenge_share_expired.{
  type ChallengeShareExpired,
}
import genesis_prime/data/message/challenge_shared.{type ChallengeShared}
import genesis_prime/data/message/character_flags.{type CharacterFlags}
import genesis_prime/data/message/character_info_full_answer.{
  type CharacterInfoFullAnswer,
}
import genesis_prime/data/message/character_info_short_answer.{
  type CharacterInfoShortAnswer,
}
import genesis_prime/data/message/character_list.{type CharacterList}
import genesis_prime/data/message/chat_channel_action_taken.{
  type ChatChannelActionTaken,
}
import genesis_prime/data/message/chat_channel_flags.{type ChatChannelFlags}
import genesis_prime/data/message/chat_channel_join_failed.{
  type ChatChannelJoinFailed,
}
import genesis_prime/data/message/chat_channel_joined.{type ChatChannelJoined}
import genesis_prime/data/message/chat_channel_left.{type ChatChannelLeft}
import genesis_prime/data/message/chat_channel_members.{type ChatChannelMembers}
import genesis_prime/data/message/chat_line.{type ChatLine}
import genesis_prime/data/message/chat_line_accepted.{type ChatLineAccepted}
import genesis_prime/data/message/chat_result.{type ChatResult}
import genesis_prime/data/message/chat_zone_named.{type ChatZoneNamed}
import genesis_prime/data/message/client_control_granted.{
  type ClientControlGranted,
}
import genesis_prime/data/message/client_control_withdrawn.{
  type ClientControlWithdrawn,
}
import genesis_prime/data/message/combat_log.{type CombatLog}
import genesis_prime/data/message/commodity_info.{type CommodityInfo}
import genesis_prime/data/message/commodity_order_filled.{
  type CommodityOrderFilled,
}
import genesis_prime/data/message/commodity_order_removed.{
  type CommodityOrderRemoved,
}
import genesis_prime/data/message/commodity_order_result.{
  type CommodityOrderResult,
}
import genesis_prime/data/message/communicator_message.{type CommunicatorMessage}
import genesis_prime/data/message/costume_changed.{type CostumeChanged}
import genesis_prime/data/message/costume_list.{type CostumeList}
import genesis_prime/data/message/costume_look_list.{type CostumeLookList}
import genesis_prime/data/message/costume_look_result.{type CostumeLookResult}
import genesis_prime/data/message/costume_save_result.{type CostumeSaveResult}
import genesis_prime/data/message/create_character_result.{
  type CreateCharacterResult,
}
import genesis_prime/data/message/credd_exchange_info.{type CreddExchangeInfo}
import genesis_prime/data/message/currency_changed.{type CurrencyChanged}
import genesis_prime/data/message/currency_gained.{type CurrencyGained}
import genesis_prime/data/message/daily_login_update.{type DailyLoginUpdate}
import genesis_prime/data/message/delete_character_result.{
  type DeleteCharacterResult,
}
import genesis_prime/data/message/disconnect_notice.{type DisconnectNotice}
import genesis_prime/data/message/duel_challenged.{type DuelChallenged}
import genesis_prime/data/message/duel_countdown.{type DuelCountdown}
import genesis_prime/data/message/duel_ended.{type DuelEnded}
import genesis_prime/data/message/duel_failed.{type DuelFailed}
import genesis_prime/data/message/duel_left_area.{type DuelLeftArea}
import genesis_prime/data/message/duel_started.{type DuelStarted}
import genesis_prime/data/message/duel_warning_cancelled.{
  type DuelWarningCancelled,
}
import genesis_prime/data/message/enter_world.{type EnterWorld}
import genesis_prime/data/message/experience_gained.{type ExperienceGained}
import genesis_prime/data/message/finder_disband_refused.{
  type FinderDisbandRefused,
}
import genesis_prime/data/message/finder_disband_vote_failed.{
  type FinderDisbandVoteFailed,
}
import genesis_prime/data/message/finder_disband_vote_started.{
  type FinderDisbandVoteStarted,
}
import genesis_prime/data/message/finder_kick_refused.{type FinderKickRefused}
import genesis_prime/data/message/finder_kick_vote_cancelled.{
  type FinderKickVoteCancelled,
}
import genesis_prime/data/message/finder_kick_vote_failed.{
  type FinderKickVoteFailed,
}
import genesis_prime/data/message/finder_kick_vote_passed.{
  type FinderKickVotePassed,
}
import genesis_prime/data/message/finder_kick_vote_started.{
  type FinderKickVoteStarted,
}
import genesis_prime/data/message/finder_match_entered.{type FinderMatchEntered}
import genesis_prime/data/message/finder_match_exited.{type FinderMatchExited}
import genesis_prime/data/message/finder_match_finished.{
  type FinderMatchFinished,
}
import genesis_prime/data/message/finder_match_joined.{type FinderMatchJoined}
import genesis_prime/data/message/finder_match_left.{type FinderMatchLeft}
import genesis_prime/data/message/finder_match_ready.{type FinderMatchReady}
import genesis_prime/data/message/finder_member_accepted.{
  type FinderMemberAccepted,
}
import genesis_prime/data/message/finder_member_roles.{type FinderMemberRoles}
import genesis_prime/data/message/finder_penalties.{type FinderPenalties}
import genesis_prime/data/message/finder_queue_joined.{type FinderQueueJoined}
import genesis_prime/data/message/finder_ready_check_off.{
  type FinderReadyCheckOff,
}
import genesis_prime/data/message/finder_result.{type FinderResult}
import genesis_prime/data/message/finder_role_check.{type FinderRoleCheck}
import genesis_prime/data/message/finder_state.{type FinderState}
import genesis_prime/data/message/friendship_added.{type FriendshipAdded}
import genesis_prime/data/message/friendship_invite_removed.{
  type FriendshipInviteRemoved,
}
import genesis_prime/data/message/friendship_invites_received.{
  type FriendshipInvitesReceived,
}
import genesis_prime/data/message/friendship_level_changed.{
  type FriendshipLevelChanged,
}
import genesis_prime/data/message/friendship_list.{type FriendshipList}
import genesis_prime/data/message/friendship_locations.{type FriendshipLocations}
import genesis_prime/data/message/friendship_note_changed.{
  type FriendshipNoteChanged,
}
import genesis_prime/data/message/friendship_online_changed.{
  type FriendshipOnlineChanged,
}
import genesis_prime/data/message/friendship_removed.{type FriendshipRemoved}
import genesis_prime/data/message/friendship_result.{type FriendshipResult}
import genesis_prime/data/message/friendship_status.{type FriendshipStatus}
import genesis_prime/data/message/friendship_type_changed.{
  type FriendshipTypeChanged,
}
import genesis_prime/data/message/game_server_handoff.{type GameServerHandoff}
import genesis_prime/data/message/generic_error.{type GenericError}
import genesis_prime/data/message/generic_unlock_added.{type GenericUnlockAdded}
import genesis_prime/data/message/generic_unlock_list.{type GenericUnlockList}
import genesis_prime/data/message/generic_unlock_result.{
  type GenericUnlockResult,
}
import genesis_prime/data/message/good_contracts.{type GoodContracts}
import genesis_prime/data/message/group_add.{type GroupAdd}
import genesis_prime/data/message/group_invite_result.{type GroupInviteResult}
import genesis_prime/data/message/group_invited.{type GroupInvited}
import genesis_prime/data/message/group_join.{type GroupJoin}
import genesis_prime/data/message/group_join_request.{type GroupJoinRequest}
import genesis_prime/data/message/group_left.{type GroupLeft}
import genesis_prime/data/message/group_member_flags_changed.{
  type GroupMemberFlagsChanged,
}
import genesis_prime/data/message/group_member_place.{type GroupMemberPlace}
import genesis_prime/data/message/group_member_positions.{
  type GroupMemberPositions,
}
import genesis_prime/data/message/group_member_promoted.{
  type GroupMemberPromoted,
}
import genesis_prime/data/message/group_member_stats.{type GroupMemberStats}
import genesis_prime/data/message/group_operation_result.{
  type GroupOperationResult,
}
import genesis_prime/data/message/group_remove.{type GroupRemove}
import genesis_prime/data/message/group_request_result.{type GroupRequestResult}
import genesis_prime/data/message/guild_bank_item_added.{type GuildBankItemAdded}
import genesis_prime/data/message/guild_bank_item_count.{type GuildBankItemCount}
import genesis_prime/data/message/guild_bank_item_removed.{
  type GuildBankItemRemoved,
}
import genesis_prime/data/message/guild_bank_tab.{type GuildBankTab}
import genesis_prime/data/message/guild_bank_tab_count.{type GuildBankTabCount}
import genesis_prime/data/message/guild_bank_tab_names.{type GuildBankTabNames}
import genesis_prime/data/message/guild_flags.{type GuildFlags}
import genesis_prime/data/message/guild_funds.{type GuildFunds}
import genesis_prime/data/message/guild_info_message.{type GuildInfoMessage}
import genesis_prime/data/message/guild_invite.{type GuildInvite}
import genesis_prime/data/message/guild_joined.{type GuildJoined}
import genesis_prime/data/message/guild_list.{type GuildList}
import genesis_prime/data/message/guild_log.{type GuildLog}
import genesis_prime/data/message/guild_log_line.{type GuildLogLine}
import genesis_prime/data/message/guild_member_change.{type GuildMemberChange}
import genesis_prime/data/message/guild_member_removed.{type GuildMemberRemoved}
import genesis_prime/data/message/guild_message_of_the_day.{
  type GuildMessageOfTheDay,
}
import genesis_prime/data/message/guild_nameplate_change.{
  type GuildNameplateChange,
}
import genesis_prime/data/message/guild_own_bank_state.{type GuildOwnBankState}
import genesis_prime/data/message/guild_perk_activated.{type GuildPerkActivated}
import genesis_prime/data/message/guild_perk_ended.{type GuildPerkEnded}
import genesis_prime/data/message/guild_perk_unlocked.{type GuildPerkUnlocked}
import genesis_prime/data/message/guild_ranks.{type GuildRanks}
import genesis_prime/data/message/guild_removed.{type GuildRemoved}
import genesis_prime/data/message/guild_result_notice.{type GuildResultNotice}
import genesis_prime/data/message/guild_result_notice_second.{
  type GuildResultNoticeSecond,
}
import genesis_prime/data/message/guild_roster.{type GuildRoster}
import genesis_prime/data/message/guild_standard_changed.{
  type GuildStandardChanged,
}
import genesis_prime/data/message/guild_unit_ids.{type GuildUnitIds}
import genesis_prime/data/message/guild_unit_name.{type GuildUnitName}
import genesis_prime/data/message/housing_basics.{type HousingBasics}
import genesis_prime/data/message/housing_decor.{type HousingDecor}
import genesis_prime/data/message/housing_decor_unit.{type HousingDecorUnit}
import genesis_prime/data/message/housing_plots.{type HousingPlots}
import genesis_prime/data/message/housing_residences.{type HousingResidences}
import genesis_prime/data/message/housing_result.{type HousingResult}
import genesis_prime/data/message/housing_vendor_list.{type HousingVendorList}
import genesis_prime/data/message/innate_index_set.{type InnateIndexSet}
import genesis_prime/data/message/input_key_set.{type InputKeySet}
import genesis_prime/data/message/instance_reset_failed.{
  type InstanceResetFailed,
}
import genesis_prime/data/message/instance_reset_result.{
  type InstanceResetResult,
}
import genesis_prime/data/message/instance_restricted_show.{
  type InstanceRestrictedShow,
}
import genesis_prime/data/message/instance_settings_hide.{
  type InstanceSettingsHide,
}
import genesis_prime/data/message/instance_settings_show.{
  type InstanceSettingsShow,
}
import genesis_prime/data/message/interaction_ended.{type InteractionEnded}
import genesis_prime/data/message/item_action_failed.{type ItemActionFailed}
import genesis_prime/data/message/item_added.{type ItemAdded}
import genesis_prime/data/message/item_auction_bid_posted.{
  type ItemAuctionBidPosted,
}
import genesis_prime/data/message/item_auction_bid_result.{
  type ItemAuctionBidResult,
}
import genesis_prime/data/message/item_auction_cancel_result.{
  type ItemAuctionCancelResult,
}
import genesis_prime/data/message/item_auction_expired.{type ItemAuctionExpired}
import genesis_prime/data/message/item_auction_outbid.{type ItemAuctionOutbid}
import genesis_prime/data/message/item_auction_post_result.{
  type ItemAuctionPostResult,
}
import genesis_prime/data/message/item_auction_search_results.{
  type ItemAuctionSearchResults,
}
import genesis_prime/data/message/item_auction_won.{type ItemAuctionWon}
import genesis_prime/data/message/item_charges_changed.{type ItemChargesChanged}
import genesis_prime/data/message/item_count_changed.{type ItemCountChanged}
import genesis_prime/data/message/item_durability_changed.{
  type ItemDurabilityChanged,
}
import genesis_prime/data/message/item_flags_changed.{type ItemFlagsChanged}
import genesis_prime/data/message/item_moved.{type ItemMoved}
import genesis_prime/data/message/item_removed.{type ItemRemoved}
import genesis_prime/data/message/item_runes_changed.{type ItemRunesChanged}
import genesis_prime/data/message/items_swapped.{type ItemsSwapped}
import genesis_prime/data/message/leave_world.{type LeaveWorld}
import genesis_prime/data/message/login_accepted.{type LoginAccepted}
import genesis_prime/data/message/login_refused.{type LoginRefused}
import genesis_prime/data/message/loot_notify.{type LootNotify}
import genesis_prime/data/message/loot_remove.{type LootRemove}
import genesis_prime/data/message/loot_taken.{type LootTaken}
import genesis_prime/data/message/mail_deleted.{type MailDeleted}
import genesis_prime/data/message/mail_inbox.{type MailInbox}
import genesis_prime/data/message/mail_item_result.{type MailItemResult}
import genesis_prime/data/message/mail_result.{type MailResult}
import genesis_prime/data/message/max_character_level.{type MaxCharacterLevel}
import genesis_prime/data/message/mount_unlocked.{type MountUnlocked}
import genesis_prime/data/message/movement_send_interval.{
  type MovementSendInterval,
}
import genesis_prime/data/message/neighbour_changed.{type NeighbourChanged}
import genesis_prime/data/message/neighbour_invited.{type NeighbourInvited}
import genesis_prime/data/message/neighbour_list.{type NeighbourList}
import genesis_prime/data/message/own_commodity_orders.{type OwnCommodityOrders}
import genesis_prime/data/message/owned_item_auctions.{type OwnedItemAuctions}
import genesis_prime/data/message/owned_title_update.{type OwnedTitleUpdate}
import genesis_prime/data/message/owned_titles.{type OwnedTitles}
import genesis_prime/data/message/path_change_result.{type PathChangeResult}
import genesis_prime/data/message/path_clear.{type PathClear}
import genesis_prime/data/message/path_current_episode.{type PathCurrentEpisode}
import genesis_prime/data/message/path_episode_progress.{
  type PathEpisodeProgress,
}
import genesis_prime/data/message/path_experience.{type PathExperience}
import genesis_prime/data/message/path_mission_update.{type PathMissionUpdate}
import genesis_prime/data/message/path_unlock_result.{type PathUnlockResult}
import genesis_prime/data/message/pending_removal_cancel.{
  type PendingRemovalCancel,
}
import genesis_prime/data/message/pending_removal_start.{
  type PendingRemovalStart,
}
import genesis_prime/data/message/pet_added.{type PetAdded}
import genesis_prime/data/message/pet_removed.{type PetRemoved}
import genesis_prime/data/message/pet_stance_changed.{type PetStanceChanged}
import genesis_prime/data/message/play_character_refused.{
  type PlayCharacterRefused,
}
import genesis_prime/data/message/player_character_state.{
  type PlayerCharacterState,
}
import genesis_prime/data/message/player_entered_world.{type PlayerEnteredWorld}
import genesis_prime/data/message/player_health.{type PlayerHealth}
import genesis_prime/data/message/player_path.{type PlayerPath}
import genesis_prime/data/message/pong.{type Pong}
import genesis_prime/data/message/premium_tier.{type PremiumTier}
import genesis_prime/data/message/professions_list.{type ProfessionsList}
import genesis_prime/data/message/public_event_end.{type PublicEventEnd}
import genesis_prime/data/message/public_event_join.{type PublicEventJoin}
import genesis_prime/data/message/public_event_leave.{type PublicEventLeave}
import genesis_prime/data/message/public_event_objective.{
  type PublicEventObjective,
}
import genesis_prime/data/message/public_event_own_stats.{
  type PublicEventOwnStats,
}
import genesis_prime/data/message/pvp_flag_timer.{type PvpFlagTimer}
import genesis_prime/data/message/pvp_flag_timer_ended.{type PvpFlagTimerEnded}
import genesis_prime/data/message/quest_log.{type QuestLog}
import genesis_prime/data/message/quest_objective_progress.{
  type QuestObjectiveProgress,
}
import genesis_prime/data/message/quest_periodic_reset.{type QuestPeriodicReset}
import genesis_prime/data/message/quest_spell_shortcut.{type QuestSpellShortcut}
import genesis_prime/data/message/quest_state.{type QuestState}
import genesis_prime/data/message/random_homes.{type RandomHomes}
import genesis_prime/data/message/random_roll_result.{type RandomRollResult}
import genesis_prime/data/message/realm_handoff.{type RealmHandoff}
import genesis_prime/data/message/realm_list.{type RealmList}
import genesis_prime/data/message/rename_character_result.{
  type RenameCharacterResult,
}
import genesis_prime/data/message/reputation_changed.{type ReputationChanged}
import genesis_prime/data/message/resurrection_window.{type ResurrectionWindow}
import genesis_prime/data/message/reward_properties.{type RewardProperties}
import genesis_prime/data/message/reward_rotation.{type RewardRotation}
import genesis_prime/data/message/reward_track_progress.{
  type RewardTrackProgress,
}
import genesis_prime/data/message/reward_track_update.{type RewardTrackUpdate}
import genesis_prime/data/message/reward_tracks_reload.{type RewardTracksReload}
import genesis_prime/data/message/rune_result.{type RuneResult}
import genesis_prime/data/message/saved_instances.{type SavedInstances}
import genesis_prime/data/message/schematic_learned.{type SchematicLearned}
import genesis_prime/data/message/server_hello.{type ServerHello}
import genesis_prime/data/message/server_tutorial.{type ServerTutorial}
import genesis_prime/data/message/soldier_event_death.{type SoldierEventDeath}
import genesis_prime/data/message/soldier_event_end.{type SoldierEventEnd}
import genesis_prime/data/message/soldier_event_next_wave.{
  type SoldierEventNextWave,
}
import genesis_prime/data/message/soldier_event_status.{type SoldierEventStatus}
import genesis_prime/data/message/spell_cast_confirmed.{type SpellCastConfirmed}
import genesis_prime/data/message/spell_cast_refused.{type SpellCastRefused}
import genesis_prime/data/message/spell_effect_tick.{type SpellEffectTick}
import genesis_prime/data/message/spell_failed.{type SpellFailed}
import genesis_prime/data/message/spell_finished.{type SpellFinished}
import genesis_prime/data/message/spell_go.{type SpellGo}
import genesis_prime/data/message/spell_missed.{type SpellMissed}
import genesis_prime/data/message/spell_stack_removed.{type SpellStackRemoved}
import genesis_prime/data/message/spell_started.{type SpellStarted}
import genesis_prime/data/message/spell_targets_removed.{
  type SpellTargetsRemoved,
}
import genesis_prime/data/message/spell_threshold_closed.{
  type SpellThresholdClosed,
}
import genesis_prime/data/message/spell_threshold_ended.{
  type SpellThresholdEnded,
}
import genesis_prime/data/message/spell_threshold_index.{
  type SpellThresholdIndex,
}
import genesis_prime/data/message/spell_threshold_opened.{
  type SpellThresholdOpened,
}
import genesis_prime/data/message/spell_update.{type SpellUpdate}
import genesis_prime/data/message/store_catalog_begin.{type StoreCatalogBegin}
import genesis_prime/data/message/store_catalog_end.{type StoreCatalogEnd}
import genesis_prime/data/message/store_catalog_offers.{type StoreCatalogOffers}
import genesis_prime/data/message/store_catalog_outdated.{
  type StoreCatalogOutdated,
}
import genesis_prime/data/message/store_error.{type StoreError}
import genesis_prime/data/message/store_purchase_history.{
  type StorePurchaseHistory,
}
import genesis_prime/data/message/store_purchase_result.{
  type StorePurchaseResult,
}
import genesis_prime/data/message/supply_satchel_update.{
  type SupplySatchelUpdate,
}
import genesis_prime/data/message/taxi_node_unlocked.{type TaxiNodeUnlocked}
import genesis_prime/data/message/taxi_nodes_unlocked.{type TaxiNodesUnlocked}
import genesis_prime/data/message/trade_invited.{type TradeInvited}
import genesis_prime/data/message/trade_item_added.{type TradeItemAdded}
import genesis_prime/data/message/trade_item_removed.{type TradeItemRemoved}
import genesis_prime/data/message/trade_money_changed.{type TradeMoneyChanged}
import genesis_prime/data/message/trade_result.{type TradeResult}
import genesis_prime/data/message/tradeskill_bonus_list.{
  type TradeskillBonusList,
}
import genesis_prime/data/message/tradeskill_craft_result.{
  type TradeskillCraftResult,
}
import genesis_prime/data/message/tradeskill_current_craft.{
  type TradeskillCurrentCraft,
}
import genesis_prime/data/message/tradeskill_update.{type TradeskillUpdate}
import genesis_prime/data/message/unit_bones_changed.{type UnitBonesChanged}
import genesis_prime/data/message/unit_cc_state_applied.{type UnitCcStateApplied}
import genesis_prime/data/message/unit_cc_state_ended.{type UnitCcStateEnded}
import genesis_prime/data/message/unit_combat_state.{type UnitCombatState}
import genesis_prime/data/message/unit_create_bind_point.{
  type UnitCreateBindPoint,
}
import genesis_prime/data/message/unit_create_creature.{type UnitCreateCreature}
import genesis_prime/data/message/unit_create_destructible.{
  type UnitCreateDestructible,
}
import genesis_prime/data/message/unit_create_door.{type UnitCreateDoor}
import genesis_prime/data/message/unit_create_ghost.{type UnitCreateGhost}
import genesis_prime/data/message/unit_create_harvest.{type UnitCreateHarvest}
import genesis_prime/data/message/unit_create_mailbox.{type UnitCreateMailbox}
import genesis_prime/data/message/unit_create_mount.{type UnitCreateMount}
import genesis_prime/data/message/unit_create_pet.{type UnitCreatePet}
import genesis_prime/data/message/unit_create_pinata.{type UnitCreatePinata}
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/data/message/unit_create_plug.{type UnitCreatePlug}
import genesis_prime/data/message/unit_create_portal.{type UnitCreatePortal}
import genesis_prime/data/message/unit_create_static.{type UnitCreateStatic}
import genesis_prime/data/message/unit_death_state.{type UnitDeathState}
import genesis_prime/data/message/unit_destroyed.{type UnitDestroyed}
import genesis_prime/data/message/unit_dialog_open.{type UnitDialogOpen}
import genesis_prime/data/message/unit_float_stat_changed.{
  type UnitFloatStatChanged,
}
import genesis_prime/data/message/unit_group_changed.{type UnitGroupChanged}
import genesis_prime/data/message/unit_health.{type UnitHealth}
import genesis_prime/data/message/unit_in_use_set.{type UnitInUseSet}
import genesis_prime/data/message/unit_is_player.{type UnitIsPlayer}
import genesis_prime/data/message/unit_item_visuals_changed.{
  type UnitItemVisualsChanged,
}
import genesis_prime/data/message/unit_movement.{type UnitMovement}
import genesis_prime/data/message/unit_properties_changed.{
  type UnitPropertiesChanged,
}
import genesis_prime/data/message/unit_public_events.{type UnitPublicEvents}
import genesis_prime/data/message/unit_pvp_flags.{type UnitPvpFlags}
import genesis_prime/data/message/unit_seat_set.{type UnitSeatSet}
import genesis_prime/data/message/unit_stand_state.{type UnitStandState}
import genesis_prime/data/message/unit_stat_changed.{type UnitStatChanged}
import genesis_prime/data/message/unit_stealth.{type UnitStealth}
import genesis_prime/data/message/unit_tag.{type UnitTag}
import genesis_prime/data/message/unit_target.{type UnitTarget}
import genesis_prime/data/message/unit_tether_anchor.{type UnitTetherAnchor}
import genesis_prime/data/message/unit_threat.{type UnitThreat}
import genesis_prime/data/message/unit_title.{type UnitTitle}
import genesis_prime/data/message/vanity_pet_unlocked.{type VanityPetUnlocked}
import genesis_prime/data/message/vehicle_seat_left.{type VehicleSeatLeft}
import genesis_prime/data/message/vehicle_seat_taken.{type VehicleSeatTaken}
import genesis_prime/data/message/vendor_items.{type VendorItems}
import genesis_prime/data/message/vendor_repair_done.{type VendorRepairDone}
import genesis_prime/data/message/whisper_failed.{type WhisperFailed}
import genesis_prime/data/message/who_response.{type WhoResponse}
import genesis_prime/data/message/world_loading_screen_shown.{
  type WorldLoadingScreenShown,
}
import gleam/result

/// A message the server sends, decoded: one variant for each message.
pub type ServerMessage {
  ServerHello(message: ServerHello)
  Pong(message: Pong)
  LoginAccepted(message: LoginAccepted)
  LoginRefused(message: LoginRefused)
  GameServerHandoff(message: GameServerHandoff)
  EnterWorld(message: EnterWorld)
  RealmList(message: RealmList)
  RealmHandoff(message: RealmHandoff)
  MovementSendInterval(message: MovementSendInterval)
  CharacterList(message: CharacterList)
  PremiumTier(message: PremiumTier)
  AccountEntitlements(message: AccountEntitlements)
  UnitCreatePet(message: UnitCreatePet)
  UnitCreateMount(message: UnitCreateMount)
  VehicleSeatTaken(message: VehicleSeatTaken)
  VehicleSeatLeft(message: VehicleSeatLeft)
  PetAdded(message: PetAdded)
  PetRemoved(message: PetRemoved)
  CostumeChanged(message: CostumeChanged)
  CostumeList(message: CostumeList)
  CostumeSaveResult(message: CostumeSaveResult)
  CostumeLookResult(message: CostumeLookResult)
  CostumeLookList(message: CostumeLookList)
  AccountCurrencyList(message: AccountCurrencyList)
  AccountCurrencySet(message: AccountCurrencySet)
  CreateCharacterResult(message: CreateCharacterResult)
  PlayCharacterRefused(message: PlayCharacterRefused)
  DeleteCharacterResult(message: DeleteCharacterResult)
  RenameCharacterResult(message: RenameCharacterResult)
  MaxCharacterLevel(message: MaxCharacterLevel)
  ServerTutorial(message: ServerTutorial)
  DisconnectNotice(message: DisconnectNotice)
  UnitCreatePlayer(message: UnitCreatePlayer)
  UnitIsPlayer(message: UnitIsPlayer)
  PlayerCharacterState(message: PlayerCharacterState)
  QuestLog(message: QuestLog)
  QuestPeriodicReset(message: QuestPeriodicReset)
  QuestState(message: QuestState)
  QuestObjectiveProgress(message: QuestObjectiveProgress)
  PlayerPath(message: PlayerPath)
  PathClear(message: PathClear)
  PathEpisodeProgress(message: PathEpisodeProgress)
  PathMissionUpdate(message: PathMissionUpdate)
  PathCurrentEpisode(message: PathCurrentEpisode)
  PathChangeResult(message: PathChangeResult)
  PathUnlockResult(message: PathUnlockResult)
  ClientControlGranted(message: ClientControlGranted)
  WorldLoadingScreenShown(message: WorldLoadingScreenShown)
  ClientControlWithdrawn(message: ClientControlWithdrawn)
  UnitMovement(message: UnitMovement)
  PlayerEnteredWorld(message: PlayerEnteredWorld)
  UnitDestroyed(message: UnitDestroyed)
  CampCountdown(message: CampCountdown)
  LeaveWorld(message: LeaveWorld)
  ChatLineAccepted(message: ChatLineAccepted)
  ChatLine(message: ChatLine)
  ChatResult(message: ChatResult)
  WhisperFailed(message: WhisperFailed)
  ChatChannelActionTaken(message: ChatChannelActionTaken)
  ChatChannelFlags(message: ChatChannelFlags)
  ChatChannelJoinFailed(message: ChatChannelJoinFailed)
  ChatChannelLeft(message: ChatChannelLeft)
  ChatChannelMembers(message: ChatChannelMembers)
  ChatChannelJoined(message: ChatChannelJoined)
  ChatZoneNamed(message: ChatZoneNamed)
  WhoResponse(message: WhoResponse)
  PetStanceChanged(message: PetStanceChanged)
  QuestSpellShortcut(message: QuestSpellShortcut)
  ItemAdded(message: ItemAdded)
  MountUnlocked(message: MountUnlocked)
  VanityPetUnlocked(message: VanityPetUnlocked)
  ItemCountChanged(message: ItemCountChanged)
  ItemRemoved(message: ItemRemoved)
  ItemChargesChanged(message: ItemChargesChanged)
  ItemFlagsChanged(message: ItemFlagsChanged)
  ItemMoved(message: ItemMoved)
  ItemsSwapped(message: ItemsSwapped)
  ItemActionFailed(message: ItemActionFailed)
  AbilityTiers(message: AbilityTiers)
  SpellUpdate(message: SpellUpdate)
  ActionSetAmps(message: ActionSetAmps)
  AmpResetResult(message: AmpResetResult)
  ActionSetSwitchResult(message: ActionSetSwitchResult)
  AbilityPoints(message: AbilityPoints)
  AbilityCharges(message: AbilityCharges)
  ActionSet(message: ActionSet)
  ActionSetSaved(message: ActionSetSaved)
  InnateIndexSet(message: InnateIndexSet)
  UnitCreateCreature(message: UnitCreateCreature)
  UnitCreateStatic(message: UnitCreateStatic)
  UnitCreateDoor(message: UnitCreateDoor)
  UnitCreateHarvest(message: UnitCreateHarvest)
  UnitCreateDestructible(message: UnitCreateDestructible)
  UnitCreatePlug(message: UnitCreatePlug)
  UnitCreateMailbox(message: UnitCreateMailbox)
  UnitCreateBindPoint(message: UnitCreateBindPoint)
  UnitCreatePortal(message: UnitCreatePortal)
  UnitCreateGhost(message: UnitCreateGhost)
  SpellCastRefused(message: SpellCastRefused)
  SpellCastConfirmed(message: SpellCastConfirmed)
  SpellStarted(message: SpellStarted)
  SpellGo(message: SpellGo)
  SpellMissed(message: SpellMissed)
  SpellEffectTick(message: SpellEffectTick)
  SpellFinished(message: SpellFinished)
  SpellFailed(message: SpellFailed)
  SpellTargetsRemoved(message: SpellTargetsRemoved)
  SpellStackRemoved(message: SpellStackRemoved)
  UnitCcStateApplied(message: UnitCcStateApplied)
  UnitCcStateEnded(message: UnitCcStateEnded)
  UnitTetherAnchor(message: UnitTetherAnchor)
  SpellThresholdClosed(message: SpellThresholdClosed)
  SpellThresholdEnded(message: SpellThresholdEnded)
  SpellThresholdOpened(message: SpellThresholdOpened)
  SpellThresholdIndex(message: SpellThresholdIndex)
  UnitHealth(message: UnitHealth)
  PlayerHealth(message: PlayerHealth)
  UnitStatChanged(message: UnitStatChanged)
  ExperienceGained(message: ExperienceGained)
  PathExperience(message: PathExperience)
  UnitFloatStatChanged(message: UnitFloatStatChanged)
  UnitPropertiesChanged(message: UnitPropertiesChanged)
  UnitDeathState(message: UnitDeathState)
  UnitTarget(message: UnitTarget)
  UnitThreat(message: UnitThreat)
  UnitTag(message: UnitTag)
  UnitCombatState(message: UnitCombatState)
  UnitStealth(message: UnitStealth)
  UnitBonesChanged(message: UnitBonesChanged)
  UnitItemVisualsChanged(message: UnitItemVisualsChanged)
  ResurrectionWindow(message: ResurrectionWindow)
  CombatLog(message: CombatLog)
  CommodityOrderFilled(message: CommodityOrderFilled)
  CommodityOrderRemoved(message: CommodityOrderRemoved)
  CommodityInfo(message: CommodityInfo)
  OwnCommodityOrders(message: OwnCommodityOrders)
  CommodityOrderResult(message: CommodityOrderResult)
  ItemAuctionSearchResults(message: ItemAuctionSearchResults)
  OwnedItemAuctions(message: OwnedItemAuctions)
  ItemAuctionPostResult(message: ItemAuctionPostResult)
  ItemAuctionBidResult(message: ItemAuctionBidResult)
  ItemAuctionCancelResult(message: ItemAuctionCancelResult)
  ItemAuctionBidPosted(message: ItemAuctionBidPosted)
  ItemAuctionExpired(message: ItemAuctionExpired)
  ItemAuctionOutbid(message: ItemAuctionOutbid)
  ItemAuctionWon(message: ItemAuctionWon)
  CreddExchangeInfo(message: CreddExchangeInfo)
  TradeItemAdded(message: TradeItemAdded)
  TradeItemRemoved(message: TradeItemRemoved)
  TradeMoneyChanged(message: TradeMoneyChanged)
  TradeInvited(message: TradeInvited)
  TradeResult(message: TradeResult)
  InputKeySet(message: InputKeySet)
  InteractionEnded(message: InteractionEnded)
  UnitDialogOpen(message: UnitDialogOpen)
  VendorItems(message: VendorItems)
  BuybackList(message: BuybackList)
  BuybackAdded(message: BuybackAdded)
  GenericError(message: GenericError)
  RewardProperties(message: RewardProperties)
  BuybackRemoved(message: BuybackRemoved)
  VendorRepairDone(message: VendorRepairDone)
  ItemDurabilityChanged(message: ItemDurabilityChanged)
  CurrencyChanged(message: CurrencyChanged)
  ReputationChanged(message: ReputationChanged)
  CurrencyGained(message: CurrencyGained)
  BindPoint(message: BindPoint)
  TradeskillCurrentCraft(message: TradeskillCurrentCraft)
  TradeskillCraftResult(message: TradeskillCraftResult)
  TradeskillBonusList(message: TradeskillBonusList)
  SchematicLearned(message: SchematicLearned)
  TradeskillUpdate(message: TradeskillUpdate)
  ProfessionsList(message: ProfessionsList)
  AchievementList(message: AchievementList)
  AchievementUpdate(message: AchievementUpdate)
  ChallengeRecords(message: ChallengeRecords)
  ChallengeEvent(message: ChallengeEvent)
  ChallengeShared(message: ChallengeShared)
  ChallengeShareExpired(message: ChallengeShareExpired)
  FriendshipList(message: FriendshipList)
  FriendshipStatus(message: FriendshipStatus)
  FriendshipAdded(message: FriendshipAdded)
  FriendshipRemoved(message: FriendshipRemoved)
  FriendshipResult(message: FriendshipResult)
  FriendshipTypeChanged(message: FriendshipTypeChanged)
  FriendshipNoteChanged(message: FriendshipNoteChanged)
  FriendshipInvitesReceived(message: FriendshipInvitesReceived)
  FriendshipInviteRemoved(message: FriendshipInviteRemoved)
  CharacterFlags(message: CharacterFlags)
  AccountDisplayName(message: AccountDisplayName)
  AccountPrivacyFlags(message: AccountPrivacyFlags)
  AccountPresence(message: AccountPresence)
  AccountPublicNote(message: AccountPublicNote)
  FriendshipLocations(message: FriendshipLocations)
  FriendshipLevelChanged(message: FriendshipLevelChanged)
  FriendshipOnlineChanged(message: FriendshipOnlineChanged)
  OwnedTitles(message: OwnedTitles)
  OwnedTitleUpdate(message: OwnedTitleUpdate)
  SupplySatchelUpdate(message: SupplySatchelUpdate)
  UnitTitle(message: UnitTitle)
  UnitGroupChanged(message: UnitGroupChanged)
  GroupMemberStats(message: GroupMemberStats)
  GroupMemberPositions(message: GroupMemberPositions)
  RewardTracksReload(message: RewardTracksReload)
  RewardTrackUpdate(message: RewardTrackUpdate)
  RewardTrackProgress(message: RewardTrackProgress)
  RewardRotation(message: RewardRotation)
  GoodContracts(message: GoodContracts)
  CharacterInfoShortAnswer(message: CharacterInfoShortAnswer)
  CharacterInfoFullAnswer(message: CharacterInfoFullAnswer)
  HousingBasics(message: HousingBasics)
  HousingResidences(message: HousingResidences)
  HousingPlots(message: HousingPlots)
  ActionBarShortcuts(message: ActionBarShortcuts)
  HousingVendorList(message: HousingVendorList)
  HousingDecor(message: HousingDecor)
  HousingDecorUnit(message: HousingDecorUnit)
  HousingResult(message: HousingResult)
  NeighbourList(message: NeighbourList)
  AccountFriendCharactersOnline(message: AccountFriendCharactersOnline)
  AccountFriendCharacterOffline(message: AccountFriendCharacterOffline)
  AccountFriendInvitesReceived(message: AccountFriendInvitesReceived)
  AccountFriendInviteRemoved(message: AccountFriendInviteRemoved)
  AccountFriendsReceived(message: AccountFriendsReceived)
  AccountFriendZones(message: AccountFriendZones)
  AccountFriendPrivateNote(message: AccountFriendPrivateNote)
  AccountFriendRemoved(message: AccountFriendRemoved)
  AccountFriendLastOnline(message: AccountFriendLastOnline)
  AccountFriendLevelChanged(message: AccountFriendLevelChanged)
  NeighbourInvited(message: NeighbourInvited)
  NeighbourChanged(message: NeighbourChanged)
  RandomHomes(message: RandomHomes)
  LootNotify(message: LootNotify)
  LootRemove(message: LootRemove)
  LootTaken(message: LootTaken)
  UnitCreatePinata(message: UnitCreatePinata)
  DailyLoginUpdate(message: DailyLoginUpdate)
  AccountOperationResult(message: AccountOperationResult)
  AccountItemList(message: AccountItemList)
  AccountItemAdded(message: AccountItemAdded)
  AccountItemRemoved(message: AccountItemRemoved)
  AccountEntitlementChanged(message: AccountEntitlementChanged)
  GenericUnlockList(message: GenericUnlockList)
  GenericUnlockAdded(message: GenericUnlockAdded)
  GenericUnlockResult(message: GenericUnlockResult)
  CommunicatorMessage(message: CommunicatorMessage)
  TaxiNodeUnlocked(message: TaxiNodeUnlocked)
  TaxiNodesUnlocked(message: TaxiNodesUnlocked)
  GroupInvited(message: GroupInvited)
  GroupInviteResult(message: GroupInviteResult)
  GroupJoinRequest(message: GroupJoinRequest)
  GroupRequestResult(message: GroupRequestResult)
  GroupJoin(message: GroupJoin)
  GroupAdd(message: GroupAdd)
  GroupRemove(message: GroupRemove)
  GroupLeft(message: GroupLeft)
  GroupMemberPromoted(message: GroupMemberPromoted)
  GroupOperationResult(message: GroupOperationResult)
  GroupMemberFlagsChanged(message: GroupMemberFlagsChanged)
  GuildInfoMessage(message: GuildInfoMessage)
  GuildInvite(message: GuildInvite)
  GuildJoined(message: GuildJoined)
  GuildList(message: GuildList)
  GuildRoster(message: GuildRoster)
  GuildMemberChange(message: GuildMemberChange)
  GuildMemberRemoved(message: GuildMemberRemoved)
  GuildRemoved(message: GuildRemoved)
  GuildMessageOfTheDay(message: GuildMessageOfTheDay)
  GuildNameplateChange(message: GuildNameplateChange)
  GuildUnitName(message: GuildUnitName)
  GuildUnitIds(message: GuildUnitIds)
  GuildResultNotice(message: GuildResultNotice)
  GuildResultNoticeSecond(message: GuildResultNoticeSecond)
  GuildRanks(message: GuildRanks)
  MailInbox(message: MailInbox)
  MailDeleted(message: MailDeleted)
  MailResult(message: MailResult)
  MailItemResult(message: MailItemResult)
  RandomRollResult(message: RandomRollResult)
  UnitSeatSet(message: UnitSeatSet)
  UnitInUseSet(message: UnitInUseSet)
  UnitStandState(message: UnitStandState)
  InstanceSettingsShow(message: InstanceSettingsShow)
  InstanceSettingsHide(message: InstanceSettingsHide)
  InstanceResetFailed(message: InstanceResetFailed)
  InstanceResetResult(message: InstanceResetResult)
  InstanceRestrictedShow(message: InstanceRestrictedShow)
  GroupMemberPlace(message: GroupMemberPlace)
  PendingRemovalCancel(message: PendingRemovalCancel)
  PendingRemovalStart(message: PendingRemovalStart)
  SavedInstances(message: SavedInstances)
  PublicEventJoin(message: PublicEventJoin)
  PublicEventLeave(message: PublicEventLeave)
  PublicEventObjective(message: PublicEventObjective)
  PublicEventOwnStats(message: PublicEventOwnStats)
  PublicEventEnd(message: PublicEventEnd)
  UnitPublicEvents(message: UnitPublicEvents)
  FinderRoleCheck(message: FinderRoleCheck)
  FinderMemberRoles(message: FinderMemberRoles)
  FinderQueueJoined(message: FinderQueueJoined)
  FinderResult(message: FinderResult)
  FinderState(message: FinderState)
  FinderMatchReady(message: FinderMatchReady)
  FinderMemberAccepted(message: FinderMemberAccepted)
  FinderReadyCheckOff(message: FinderReadyCheckOff)
  FinderMatchJoined(message: FinderMatchJoined)
  FinderMatchEntered(message: FinderMatchEntered)
  FinderMatchExited(message: FinderMatchExited)
  FinderMatchLeft(message: FinderMatchLeft)
  FinderKickVoteStarted(message: FinderKickVoteStarted)
  FinderKickVoteCancelled(message: FinderKickVoteCancelled)
  FinderKickVoteFailed(message: FinderKickVoteFailed)
  FinderKickVotePassed(message: FinderKickVotePassed)
  FinderKickRefused(message: FinderKickRefused)
  FinderDisbandRefused(message: FinderDisbandRefused)
  FinderDisbandVoteStarted(message: FinderDisbandVoteStarted)
  FinderDisbandVoteFailed(message: FinderDisbandVoteFailed)
  FinderMatchFinished(message: FinderMatchFinished)
  FinderPenalties(message: FinderPenalties)
  StoreCatalogBegin(message: StoreCatalogBegin)
  StoreCatalogOffers(message: StoreCatalogOffers)
  StoreCatalogEnd(message: StoreCatalogEnd)
  StoreError(message: StoreError)
  StorePurchaseResult(message: StorePurchaseResult)
  StoreCatalogOutdated(message: StoreCatalogOutdated)
  StorePurchaseHistory(message: StorePurchaseHistory)
  ItemRunesChanged(message: ItemRunesChanged)
  RuneResult(message: RuneResult)
  GuildBankTab(message: GuildBankTab)
  GuildBankItemAdded(message: GuildBankItemAdded)
  GuildBankItemRemoved(message: GuildBankItemRemoved)
  GuildBankItemCount(message: GuildBankItemCount)
  GuildBankTabCount(message: GuildBankTabCount)
  GuildBankTabNames(message: GuildBankTabNames)
  GuildPerkUnlocked(message: GuildPerkUnlocked)
  GuildPerkActivated(message: GuildPerkActivated)
  GuildPerkEnded(message: GuildPerkEnded)
  GuildLogLine(message: GuildLogLine)
  GuildFlags(message: GuildFlags)
  GuildFunds(message: GuildFunds)
  GuildOwnBankState(message: GuildOwnBankState)
  GuildLog(message: GuildLog)
  PvpFlagTimer(message: PvpFlagTimer)
  PvpFlagTimerEnded(message: PvpFlagTimerEnded)
  DuelFailed(message: DuelFailed)
  DuelChallenged(message: DuelChallenged)
  DuelEnded(message: DuelEnded)
  DuelLeftArea(message: DuelLeftArea)
  DuelWarningCancelled(message: DuelWarningCancelled)
  DuelCountdown(message: DuelCountdown)
  DuelStarted(message: DuelStarted)
  UnitPvpFlags(message: UnitPvpFlags)
  GuildStandardChanged(message: GuildStandardChanged)
  SoldierEventStatus(message: SoldierEventStatus)
  SoldierEventNextWave(message: SoldierEventNextWave)
  SoldierEventEnd(message: SoldierEventEnd)
  SoldierEventDeath(message: SoldierEventDeath)
}

/// Why a body is not a message the server sends.
pub type ServerMessageError {
  /// No message the server sends has this number.
  UnknownMessage(message_id: Int)
  /// The body is not the message its number names.
  Malformed(message_id: Int, error: DecodeError)
}

/// The message a body holds, read by the decoder of the message its number
/// names.
pub fn decode(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(ServerMessage, ServerMessageError) {
  case message_id {
    0x0003 -> decoded(body, message_id, server_hello.decode, ServerHello)
    0x0001 -> decoded(body, message_id, pong.decode, Pong)
    0x0591 -> decoded(body, message_id, login_accepted.decode, LoginAccepted)
    0x063D -> decoded(body, message_id, login_refused.decode, LoginRefused)
    0x03DB ->
      decoded(body, message_id, game_server_handoff.decode, GameServerHandoff)
    0x00AD -> decoded(body, message_id, enter_world.decode, EnterWorld)
    0x0761 -> decoded(body, message_id, realm_list.decode, RealmList)
    0x07A1 -> decoded(body, message_id, realm_handoff.decode, RealmHandoff)
    0x00F1 ->
      decoded(
        body,
        message_id,
        movement_send_interval.decode,
        MovementSendInterval,
      )
    0x0117 -> decoded(body, message_id, character_list.decode, CharacterList)
    0x097F -> decoded(body, message_id, premium_tier.decode, PremiumTier)
    0x0968 ->
      decoded(
        body,
        message_id,
        account_entitlements.decode,
        AccountEntitlements,
      )
    0x0262 ->
      decoded(body, message_id, unit_create_pet.decode, UnitCreatePet)
      |> result.lazy_or(fn() {
        decoded(body, message_id, unit_create_mount.decode, UnitCreateMount)
      })
      |> result.lazy_or(fn() {
        decoded(body, message_id, unit_create_player.decode, UnitCreatePlayer)
      })
      |> result.lazy_or(fn() {
        decoded(
          body,
          message_id,
          unit_create_creature.decode,
          UnitCreateCreature,
        )
      })
      |> result.lazy_or(fn() {
        decoded(body, message_id, unit_create_door.decode, UnitCreateDoor)
      })
      |> result.lazy_or(fn() {
        decoded(body, message_id, unit_create_harvest.decode, UnitCreateHarvest)
      })
      |> result.lazy_or(fn() {
        decoded(
          body,
          message_id,
          unit_create_destructible.decode,
          UnitCreateDestructible,
        )
      })
      |> result.lazy_or(fn() {
        decoded(body, message_id, unit_create_plug.decode, UnitCreatePlug)
      })
      |> result.lazy_or(fn() {
        decoded(body, message_id, unit_create_mailbox.decode, UnitCreateMailbox)
      })
      |> result.lazy_or(fn() {
        decoded(
          body,
          message_id,
          unit_create_bind_point.decode,
          UnitCreateBindPoint,
        )
      })
      |> result.lazy_or(fn() {
        decoded(body, message_id, unit_create_portal.decode, UnitCreatePortal)
      })
      |> result.lazy_or(fn() {
        decoded(body, message_id, unit_create_ghost.decode, UnitCreateGhost)
      })
      |> result.lazy_or(fn() {
        decoded(body, message_id, unit_create_pinata.decode, UnitCreatePinata)
      })
      |> result.lazy_or(fn() {
        decoded(body, message_id, unit_create_static.decode, UnitCreateStatic)
      })
    0x086F ->
      decoded(body, message_id, vehicle_seat_taken.decode, VehicleSeatTaken)
    0x08C7 ->
      decoded(body, message_id, vehicle_seat_left.decode, VehicleSeatLeft)
    0x0068 -> decoded(body, message_id, pet_added.decode, PetAdded)
    0x077F -> decoded(body, message_id, pet_removed.decode, PetRemoved)
    0x00D8 -> decoded(body, message_id, costume_changed.decode, CostumeChanged)
    0x00D9 -> decoded(body, message_id, costume_list.decode, CostumeList)
    0x0257 ->
      decoded(body, message_id, costume_save_result.decode, CostumeSaveResult)
    0x0259 ->
      decoded(body, message_id, costume_look_result.decode, CostumeLookResult)
    0x025A ->
      decoded(body, message_id, costume_look_list.decode, CostumeLookList)
    0x0966 ->
      decoded(
        body,
        message_id,
        account_currency_list.decode,
        AccountCurrencyList,
      )
    0x0967 ->
      decoded(body, message_id, account_currency_set.decode, AccountCurrencySet)
    0x00DC ->
      decoded(
        body,
        message_id,
        create_character_result.decode,
        CreateCharacterResult,
      )
    0x0162 ->
      decoded(
        body,
        message_id,
        play_character_refused.decode,
        PlayCharacterRefused,
      )
    0x00E6 ->
      decoded(
        body,
        message_id,
        delete_character_result.decode,
        DeleteCharacterResult,
      )
    0x014B ->
      decoded(
        body,
        message_id,
        rename_character_result.decode,
        RenameCharacterResult,
      )
    0x0036 ->
      decoded(body, message_id, max_character_level.decode, MaxCharacterLevel)
    0x0179 -> decoded(body, message_id, server_tutorial.decode, ServerTutorial)
    0x036A ->
      decoded(body, message_id, disconnect_notice.decode, DisconnectNotice)
    0x019B -> decoded(body, message_id, unit_is_player.decode, UnitIsPlayer)
    0x025E ->
      decoded(
        body,
        message_id,
        player_character_state.decode,
        PlayerCharacterState,
      )
    0x035F -> decoded(body, message_id, quest_log.decode, QuestLog)
    0x0362 ->
      decoded(body, message_id, quest_periodic_reset.decode, QuestPeriodicReset)
    0x035C -> decoded(body, message_id, quest_state.decode, QuestState)
    0x0361 ->
      decoded(
        body,
        message_id,
        quest_objective_progress.decode,
        QuestObjectiveProgress,
      )
    0x06BC -> decoded(body, message_id, player_path.decode, PlayerPath)
    0x06B4 -> decoded(body, message_id, path_clear.decode, PathClear)
    0x06B5 ->
      decoded(
        body,
        message_id,
        path_episode_progress.decode,
        PathEpisodeProgress,
      )
    0x06BB ->
      decoded(body, message_id, path_mission_update.decode, PathMissionUpdate)
    0x06BF ->
      decoded(body, message_id, path_current_episode.decode, PathCurrentEpisode)
    0x06B3 ->
      decoded(body, message_id, path_change_result.decode, PathChangeResult)
    0x06BE ->
      decoded(body, message_id, path_unlock_result.decode, PathUnlockResult)
    0x0636 ->
      decoded(
        body,
        message_id,
        client_control_granted.decode,
        ClientControlGranted,
      )
    0x083C ->
      decoded(
        body,
        message_id,
        world_loading_screen_shown.decode,
        WorldLoadingScreenShown,
      )
    0x0639 ->
      decoded(
        body,
        message_id,
        client_control_withdrawn.decode,
        ClientControlWithdrawn,
      )
    0x0638 -> decoded(body, message_id, unit_movement.decode, UnitMovement)
    0x0061 ->
      decoded(body, message_id, player_entered_world.decode, PlayerEnteredWorld)
    0x0355 -> decoded(body, message_id, unit_destroyed.decode, UnitDestroyed)
    0x0092 -> decoded(body, message_id, camp_countdown.decode, CampCountdown)
    0x0594 -> decoded(body, message_id, leave_world.decode, LeaveWorld)
    0x01C2 ->
      decoded(body, message_id, chat_line_accepted.decode, ChatLineAccepted)
    0x01C8 -> decoded(body, message_id, chat_line.decode, ChatLine)
    0x01D3 -> decoded(body, message_id, chat_result.decode, ChatResult)
    0x01D9 -> decoded(body, message_id, whisper_failed.decode, WhisperFailed)
    0x01B5 ->
      decoded(
        body,
        message_id,
        chat_channel_action_taken.decode,
        ChatChannelActionTaken,
      )
    0x01B7 ->
      decoded(body, message_id, chat_channel_flags.decode, ChatChannelFlags)
    0x01BB ->
      decoded(
        body,
        message_id,
        chat_channel_join_failed.decode,
        ChatChannelJoinFailed,
      )
    0x01BF ->
      decoded(body, message_id, chat_channel_left.decode, ChatChannelLeft)
    0x01C0 ->
      decoded(body, message_id, chat_channel_members.decode, ChatChannelMembers)
    0x01BC ->
      decoded(body, message_id, chat_channel_joined.decode, ChatChannelJoined)
    0x01DA -> decoded(body, message_id, chat_zone_named.decode, ChatZoneNamed)
    0x095A -> decoded(body, message_id, who_response.decode, WhoResponse)
    0x068F ->
      decoded(body, message_id, pet_stance_changed.decode, PetStanceChanged)
    0x0176 ->
      decoded(body, message_id, quest_spell_shortcut.decode, QuestSpellShortcut)
    0x0111 -> decoded(body, message_id, item_added.decode, ItemAdded)
    0x0129 -> decoded(body, message_id, mount_unlocked.decode, MountUnlocked)
    0x01AE ->
      decoded(body, message_id, vanity_pet_unlocked.decode, VanityPetUnlocked)
    0x017F ->
      decoded(body, message_id, item_count_changed.decode, ItemCountChanged)
    0x0148 -> decoded(body, message_id, item_removed.decode, ItemRemoved)
    0x00CA ->
      decoded(body, message_id, item_charges_changed.decode, ItemChargesChanged)
    0x0567 ->
      decoded(body, message_id, item_flags_changed.decode, ItemFlagsChanged)
    0x0569 -> decoded(body, message_id, item_moved.decode, ItemMoved)
    0x0568 -> decoded(body, message_id, items_swapped.decode, ItemsSwapped)
    0x056A ->
      decoded(body, message_id, item_action_failed.decode, ItemActionFailed)
    0x01A0 -> decoded(body, message_id, ability_tiers.decode, AbilityTiers)
    0x017B -> decoded(body, message_id, spell_update.decode, SpellUpdate)
    0x01A3 -> decoded(body, message_id, action_set_amps.decode, ActionSetAmps)
    0x0152 -> decoded(body, message_id, amp_reset_result.decode, AmpResetResult)
    0x0175 ->
      decoded(
        body,
        message_id,
        action_set_switch_result.decode,
        ActionSetSwitchResult,
      )
    0x0169 -> decoded(body, message_id, ability_points.decode, AbilityPoints)
    0x0914 -> decoded(body, message_id, ability_charges.decode, AbilityCharges)
    0x019D -> decoded(body, message_id, action_set.decode, ActionSet)
    0x00B2 -> decoded(body, message_id, action_set_saved.decode, ActionSetSaved)
    0x019F -> decoded(body, message_id, innate_index_set.decode, InnateIndexSet)
    0x07FC ->
      decoded(body, message_id, spell_cast_refused.decode, SpellCastRefused)
    0x07FD ->
      decoded(body, message_id, spell_cast_confirmed.decode, SpellCastConfirmed)
    0x07FF -> decoded(body, message_id, spell_started.decode, SpellStarted)
    0x07F4 -> decoded(body, message_id, spell_go.decode, SpellGo)
    0x07FB -> decoded(body, message_id, spell_missed.decode, SpellMissed)
    0x07F8 ->
      decoded(body, message_id, spell_effect_tick.decode, SpellEffectTick)
    0x07FE -> decoded(body, message_id, spell_finished.decode, SpellFinished)
    0x07F9 -> decoded(body, message_id, spell_failed.decode, SpellFailed)
    0x0811 ->
      decoded(
        body,
        message_id,
        spell_targets_removed.decode,
        SpellTargetsRemoved,
      )
    0x0813 ->
      decoded(body, message_id, spell_stack_removed.decode, SpellStackRemoved)
    0x087F ->
      decoded(
        body,
        message_id,
        unit_cc_state_applied.decode,
        UnitCcStateApplied,
      )
    0x0880 ->
      decoded(body, message_id, unit_cc_state_ended.decode, UnitCcStateEnded)
    0x0881 ->
      decoded(body, message_id, unit_tether_anchor.decode, UnitTetherAnchor)
    0x0814 ->
      decoded(
        body,
        message_id,
        spell_threshold_closed.decode,
        SpellThresholdClosed,
      )
    0x0815 ->
      decoded(
        body,
        message_id,
        spell_threshold_ended.decode,
        SpellThresholdEnded,
      )
    0x0816 ->
      decoded(
        body,
        message_id,
        spell_threshold_opened.decode,
        SpellThresholdOpened,
      )
    0x0817 ->
      decoded(
        body,
        message_id,
        spell_threshold_index.decode,
        SpellThresholdIndex,
      )
    0x0937 -> decoded(body, message_id, unit_health.decode, UnitHealth)
    0x092F -> decoded(body, message_id, player_health.decode, PlayerHealth)
    0x0938 ->
      decoded(body, message_id, unit_stat_changed.decode, UnitStatChanged)
    0x01AC ->
      decoded(body, message_id, experience_gained.decode, ExperienceGained)
    0x01AA -> decoded(body, message_id, path_experience.decode, PathExperience)
    0x0935 ->
      decoded(
        body,
        message_id,
        unit_float_stat_changed.decode,
        UnitFloatStatChanged,
      )
    0x093A ->
      decoded(
        body,
        message_id,
        unit_properties_changed.decode,
        UnitPropertiesChanged,
      )
    0x088C -> decoded(body, message_id, unit_death_state.decode, UnitDeathState)
    0x0908 -> decoded(body, message_id, unit_target.decode, UnitTarget)
    0x090A -> decoded(body, message_id, unit_threat.decode, UnitThreat)
    0x093E -> decoded(body, message_id, unit_tag.decode, UnitTag)
    0x089A ->
      decoded(body, message_id, unit_combat_state.decode, UnitCombatState)
    0x08F5 -> decoded(body, message_id, unit_stealth.decode, UnitStealth)
    0x0931 ->
      decoded(body, message_id, unit_bones_changed.decode, UnitBonesChanged)
    0x0933 ->
      decoded(
        body,
        message_id,
        unit_item_visuals_changed.decode,
        UnitItemVisualsChanged,
      )
    0x01B3 ->
      decoded(body, message_id, resurrection_window.decode, ResurrectionWindow)
    0x0247 -> decoded(body, message_id, combat_log.decode, CombatLog)
    0x024A ->
      decoded(
        body,
        message_id,
        commodity_order_filled.decode,
        CommodityOrderFilled,
      )
    0x024B ->
      decoded(
        body,
        message_id,
        commodity_order_removed.decode,
        CommodityOrderRemoved,
      )
    0x024C -> decoded(body, message_id, commodity_info.decode, CommodityInfo)
    0x064C ->
      decoded(body, message_id, own_commodity_orders.decode, OwnCommodityOrders)
    0x06DB ->
      decoded(
        body,
        message_id,
        commodity_order_result.decode,
        CommodityOrderResult,
      )
    0x0563 ->
      decoded(
        body,
        message_id,
        item_auction_search_results.decode,
        ItemAuctionSearchResults,
      )
    0x064D ->
      decoded(body, message_id, owned_item_auctions.decode, OwnedItemAuctions)
    0x06DD ->
      decoded(
        body,
        message_id,
        item_auction_post_result.decode,
        ItemAuctionPostResult,
      )
    0x0560 ->
      decoded(
        body,
        message_id,
        item_auction_bid_result.decode,
        ItemAuctionBidResult,
      )
    0x0565 ->
      decoded(
        body,
        message_id,
        item_auction_cancel_result.decode,
        ItemAuctionCancelResult,
      )
    0x055F ->
      decoded(
        body,
        message_id,
        item_auction_bid_posted.decode,
        ItemAuctionBidPosted,
      )
    0x0561 ->
      decoded(body, message_id, item_auction_expired.decode, ItemAuctionExpired)
    0x0562 ->
      decoded(body, message_id, item_auction_outbid.decode, ItemAuctionOutbid)
    0x0564 -> decoded(body, message_id, item_auction_won.decode, ItemAuctionWon)
    0x026A ->
      decoded(body, message_id, credd_exchange_info.decode, CreddExchangeInfo)
    0x018E -> decoded(body, message_id, trade_item_added.decode, TradeItemAdded)
    0x0195 ->
      decoded(body, message_id, trade_item_removed.decode, TradeItemRemoved)
    0x0198 ->
      decoded(body, message_id, trade_money_changed.decode, TradeMoneyChanged)
    0x0193 -> decoded(body, message_id, trade_invited.decode, TradeInvited)
    0x0196 -> decoded(body, message_id, trade_result.decode, TradeResult)
    0x056F -> decoded(body, message_id, input_key_set.decode, InputKeySet)
    0x0237 ->
      decoded(body, message_id, interaction_ended.decode, InteractionEnded)
    0x0357 -> decoded(body, message_id, unit_dialog_open.decode, UnitDialogOpen)
    0x090B -> decoded(body, message_id, vendor_items.decode, VendorItems)
    0x00BC -> decoded(body, message_id, buyback_list.decode, BuybackList)
    0x00BA -> decoded(body, message_id, buyback_added.decode, BuybackAdded)
    0x0106 -> decoded(body, message_id, generic_error.decode, GenericError)
    0x092C ->
      decoded(body, message_id, reward_properties.decode, RewardProperties)
    0x00BD -> decoded(body, message_id, buyback_removed.decode, BuybackRemoved)
    0x014D ->
      decoded(body, message_id, vendor_repair_done.decode, VendorRepairDone)
    0x01A7 ->
      decoded(
        body,
        message_id,
        item_durability_changed.decode,
        ItemDurabilityChanged,
      )
    0x0919 ->
      decoded(body, message_id, currency_changed.decode, CurrencyChanged)
    0x01A5 ->
      decoded(body, message_id, reputation_changed.decode, ReputationChanged)
    0x00DD -> decoded(body, message_id, currency_gained.decode, CurrencyGained)
    0x016D -> decoded(body, message_id, bind_point.decode, BindPoint)
    0x0854 ->
      decoded(
        body,
        message_id,
        tradeskill_current_craft.decode,
        TradeskillCurrentCraft,
      )
    0x0853 ->
      decoded(
        body,
        message_id,
        tradeskill_craft_result.decode,
        TradeskillCraftResult,
      )
    0x084C ->
      decoded(
        body,
        message_id,
        tradeskill_bonus_list.decode,
        TradeskillBonusList,
      )
    0x085F ->
      decoded(body, message_id, schematic_learned.decode, SchematicLearned)
    0x0860 ->
      decoded(body, message_id, tradeskill_update.decode, TradeskillUpdate)
    0x0856 ->
      decoded(body, message_id, professions_list.decode, ProfessionsList)
    0x00AE ->
      decoded(body, message_id, achievement_list.decode, AchievementList)
    0x00AF ->
      decoded(body, message_id, achievement_update.decode, AchievementUpdate)
    0x00C7 ->
      decoded(body, message_id, challenge_records.decode, ChallengeRecords)
    0x00C6 -> decoded(body, message_id, challenge_event.decode, ChallengeEvent)
    0x00A9 ->
      decoded(body, message_id, challenge_shared.decode, ChallengeShared)
    0x00AA ->
      decoded(
        body,
        message_id,
        challenge_share_expired.decode,
        ChallengeShareExpired,
      )
    0x03BE -> decoded(body, message_id, friendship_list.decode, FriendshipList)
    0x03A6 ->
      decoded(body, message_id, friendship_status.decode, FriendshipStatus)
    0x03B5 ->
      decoded(body, message_id, friendship_added.decode, FriendshipAdded)
    0x03C3 ->
      decoded(body, message_id, friendship_removed.decode, FriendshipRemoved)
    0x03C4 ->
      decoded(body, message_id, friendship_result.decode, FriendshipResult)
    0x03CB ->
      decoded(
        body,
        message_id,
        friendship_type_changed.decode,
        FriendshipTypeChanged,
      )
    0x03C9 ->
      decoded(
        body,
        message_id,
        friendship_note_changed.decode,
        FriendshipNoteChanged,
      )
    0x03BA ->
      decoded(
        body,
        message_id,
        friendship_invites_received.decode,
        FriendshipInvitesReceived,
      )
    0x03BB ->
      decoded(
        body,
        message_id,
        friendship_invite_removed.decode,
        FriendshipInviteRemoved,
      )
    0x00FE -> decoded(body, message_id, character_flags.decode, CharacterFlags)
    0x039C ->
      decoded(body, message_id, account_display_name.decode, AccountDisplayName)
    0x03A5 ->
      decoded(
        body,
        message_id,
        account_privacy_flags.decode,
        AccountPrivacyFlags,
      )
    0x03AA ->
      decoded(body, message_id, account_presence.decode, AccountPresence)
    0x03AD ->
      decoded(body, message_id, account_public_note.decode, AccountPublicNote)
    0x03C0 ->
      decoded(
        body,
        message_id,
        friendship_locations.decode,
        FriendshipLocations,
      )
    0x03C6 ->
      decoded(
        body,
        message_id,
        friendship_level_changed.decode,
        FriendshipLevelChanged,
      )
    0x03CA ->
      decoded(
        body,
        message_id,
        friendship_online_changed.decode,
        FriendshipOnlineChanged,
      )
    0x018B -> decoded(body, message_id, owned_titles.decode, OwnedTitles)
    0x018A ->
      decoded(body, message_id, owned_title_update.decode, OwnedTitleUpdate)
    0x0199 ->
      decoded(
        body,
        message_id,
        supply_satchel_update.decode,
        SupplySatchelUpdate,
      )
    0x0189 -> decoded(body, message_id, unit_title.decode, UnitTitle)
    0x0936 ->
      decoded(body, message_id, unit_group_changed.decode, UnitGroupChanged)
    0x0466 ->
      decoded(body, message_id, group_member_stats.decode, GroupMemberStats)
    0x0469 ->
      decoded(
        body,
        message_id,
        group_member_positions.decode,
        GroupMemberPositions,
      )
    0x07D3 ->
      decoded(body, message_id, reward_tracks_reload.decode, RewardTracksReload)
    0x07CD ->
      decoded(body, message_id, reward_track_update.decode, RewardTrackUpdate)
    0x07D5 ->
      decoded(
        body,
        message_id,
        reward_track_progress.decode,
        RewardTrackProgress,
      )
    0x07CA -> decoded(body, message_id, reward_rotation.decode, RewardRotation)
    0x0252 -> decoded(body, message_id, good_contracts.decode, GoodContracts)
    0x0598 ->
      decoded(
        body,
        message_id,
        character_info_short_answer.decode,
        CharacterInfoShortAnswer,
      )
    0x0599 ->
      decoded(
        body,
        message_id,
        character_info_full_answer.decode,
        CharacterInfoFullAnswer,
      )
    0x010E -> decoded(body, message_id, housing_basics.decode, HousingBasics)
    0x04DF ->
      decoded(body, message_id, housing_residences.decode, HousingResidences)
    0x04E1 -> decoded(body, message_id, housing_plots.decode, HousingPlots)
    0x016C ->
      decoded(body, message_id, action_bar_shortcuts.decode, ActionBarShortcuts)
    0x0508 ->
      decoded(body, message_id, housing_vendor_list.decode, HousingVendorList)
    0x04DE -> decoded(body, message_id, housing_decor.decode, HousingDecor)
    0x053A ->
      decoded(body, message_id, housing_decor_unit.decode, HousingDecorUnit)
    0x0536 -> decoded(body, message_id, housing_result.decode, HousingResult)
    0x0507 -> decoded(body, message_id, neighbour_list.decode, NeighbourList)
    0x0399 ->
      decoded(
        body,
        message_id,
        account_friend_characters_online.decode,
        AccountFriendCharactersOnline,
      )
    0x039A ->
      decoded(
        body,
        message_id,
        account_friend_character_offline.decode,
        AccountFriendCharacterOffline,
      )
    0x039F ->
      decoded(
        body,
        message_id,
        account_friend_invites_received.decode,
        AccountFriendInvitesReceived,
      )
    0x03A0 ->
      decoded(
        body,
        message_id,
        account_friend_invite_removed.decode,
        AccountFriendInviteRemoved,
      )
    0x03A3 ->
      decoded(
        body,
        message_id,
        account_friends_received.decode,
        AccountFriendsReceived,
      )
    0x03A4 ->
      decoded(body, message_id, account_friend_zones.decode, AccountFriendZones)
    0x03AE ->
      decoded(
        body,
        message_id,
        account_friend_private_note.decode,
        AccountFriendPrivateNote,
      )
    0x03B0 ->
      decoded(
        body,
        message_id,
        account_friend_removed.decode,
        AccountFriendRemoved,
      )
    0x03B1 ->
      decoded(
        body,
        message_id,
        account_friend_last_online.decode,
        AccountFriendLastOnline,
      )
    0x03B2 ->
      decoded(
        body,
        message_id,
        account_friend_level_changed.decode,
        AccountFriendLevelChanged,
      )
    0x0514 ->
      decoded(body, message_id, neighbour_invited.decode, NeighbourInvited)
    0x0519 ->
      decoded(body, message_id, neighbour_changed.decode, NeighbourChanged)
    0x0527 -> decoded(body, message_id, random_homes.decode, RandomHomes)
    0x07F2 -> decoded(body, message_id, loot_notify.decode, LootNotify)
    0x08A1 -> decoded(body, message_id, loot_remove.decode, LootRemove)
    0x08A5 -> decoded(body, message_id, loot_taken.decode, LootTaken)
    0x096E ->
      decoded(body, message_id, daily_login_update.decode, DailyLoginUpdate)
    0x0970 ->
      decoded(
        body,
        message_id,
        account_operation_result.decode,
        AccountOperationResult,
      )
    0x096D ->
      decoded(body, message_id, account_item_list.decode, AccountItemList)
    0x0975 ->
      decoded(body, message_id, account_item_added.decode, AccountItemAdded)
    0x097C ->
      decoded(body, message_id, account_item_removed.decode, AccountItemRemoved)
    0x0973 ->
      decoded(
        body,
        message_id,
        account_entitlement_changed.decode,
        AccountEntitlementChanged,
      )
    0x0981 ->
      decoded(body, message_id, generic_unlock_list.decode, GenericUnlockList)
    0x0982 ->
      decoded(body, message_id, generic_unlock_added.decode, GenericUnlockAdded)
    0x0985 ->
      decoded(
        body,
        message_id,
        generic_unlock_result.decode,
        GenericUnlockResult,
      )
    0x0757 ->
      decoded(
        body,
        message_id,
        communicator_message.decode,
        CommunicatorMessage,
      )
    0x0186 ->
      decoded(body, message_id, taxi_node_unlocked.decode, TaxiNodeUnlocked)
    0x0188 ->
      decoded(body, message_id, taxi_nodes_unlocked.decode, TaxiNodesUnlocked)
    0x041F -> decoded(body, message_id, group_invited.decode, GroupInvited)
    0x041D ->
      decoded(body, message_id, group_invite_result.decode, GroupInviteResult)
    0x0424 ->
      decoded(body, message_id, group_join_request.decode, GroupJoinRequest)
    0x0456 ->
      decoded(body, message_id, group_request_result.decode, GroupRequestResult)
    0x0427 -> decoded(body, message_id, group_join.decode, GroupJoin)
    0x0405 -> decoded(body, message_id, group_add.decode, GroupAdd)
    0x0450 -> decoded(body, message_id, group_remove.decode, GroupRemove)
    0x042D -> decoded(body, message_id, group_left.decode, GroupLeft)
    0x0447 ->
      decoded(
        body,
        message_id,
        group_member_promoted.decode,
        GroupMemberPromoted,
      )
    0x0443 ->
      decoded(
        body,
        message_id,
        group_operation_result.decode,
        GroupOperationResult,
      )
    0x0437 ->
      decoded(
        body,
        message_id,
        group_member_flags_changed.decode,
        GroupMemberFlagsChanged,
      )
    0x048F ->
      decoded(body, message_id, guild_info_message.decode, GuildInfoMessage)
    0x0491 -> decoded(body, message_id, guild_invite.decode, GuildInvite)
    0x0493 -> decoded(body, message_id, guild_joined.decode, GuildJoined)
    0x0497 -> decoded(body, message_id, guild_list.decode, GuildList)
    0x04A0 -> decoded(body, message_id, guild_roster.decode, GuildRoster)
    0x04A3 ->
      decoded(body, message_id, guild_member_change.decode, GuildMemberChange)
    0x04A2 ->
      decoded(body, message_id, guild_member_removed.decode, GuildMemberRemoved)
    0x0495 -> decoded(body, message_id, guild_removed.decode, GuildRemoved)
    0x04A5 ->
      decoded(
        body,
        message_id,
        guild_message_of_the_day.decode,
        GuildMessageOfTheDay,
      )
    0x04AC ->
      decoded(
        body,
        message_id,
        guild_nameplate_change.decode,
        GuildNameplateChange,
      )
    0x04AE -> decoded(body, message_id, guild_unit_name.decode, GuildUnitName)
    0x04D4 -> decoded(body, message_id, guild_unit_ids.decode, GuildUnitIds)
    0x04C9 ->
      decoded(body, message_id, guild_result_notice.decode, GuildResultNotice)
    0x04CA ->
      decoded(
        body,
        message_id,
        guild_result_notice_second.decode,
        GuildResultNoticeSecond,
      )
    0x04C5 -> decoded(body, message_id, guild_ranks.decode, GuildRanks)
    0x05A3 -> decoded(body, message_id, mail_inbox.decode, MailInbox)
    0x05A7 -> decoded(body, message_id, mail_deleted.decode, MailDeleted)
    0x05A2 -> decoded(body, message_id, mail_result.decode, MailResult)
    0x05A8 -> decoded(body, message_id, mail_item_result.decode, MailItemResult)
    0x071C ->
      decoded(body, message_id, random_roll_result.decode, RandomRollResult)
    0x08CF -> decoded(body, message_id, unit_seat_set.decode, UnitSeatSet)
    0x0755 -> decoded(body, message_id, unit_in_use_set.decode, UnitInUseSet)
    0x093C -> decoded(body, message_id, unit_stand_state.decode, UnitStandState)
    0x0164 ->
      decoded(
        body,
        message_id,
        instance_settings_show.decode,
        InstanceSettingsShow,
      )
    0x00D3 ->
      decoded(
        body,
        message_id,
        instance_settings_hide.decode,
        InstanceSettingsHide,
      )
    0x0154 ->
      decoded(
        body,
        message_id,
        instance_reset_failed.decode,
        InstanceResetFailed,
      )
    0x0155 ->
      decoded(
        body,
        message_id,
        instance_reset_result.decode,
        InstanceResetResult,
      )
    0x0158 ->
      decoded(
        body,
        message_id,
        instance_restricted_show.decode,
        InstanceRestrictedShow,
      )
    0x0467 ->
      decoded(body, message_id, group_member_place.decode, GroupMemberPlace)
    0x0688 ->
      decoded(
        body,
        message_id,
        pending_removal_cancel.decode,
        PendingRemovalCancel,
      )
    0x0689 ->
      decoded(
        body,
        message_id,
        pending_removal_start.decode,
        PendingRemovalStart,
      )
    0x071A -> decoded(body, message_id, saved_instances.decode, SavedInstances)
    0x0112 ->
      decoded(body, message_id, public_event_join.decode, PublicEventJoin)
    0x0113 ->
      decoded(body, message_id, public_event_leave.decode, PublicEventLeave)
    0x0132 ->
      decoded(
        body,
        message_id,
        public_event_objective.decode,
        PublicEventObjective,
      )
    0x0137 ->
      decoded(
        body,
        message_id,
        public_event_own_stats.decode,
        PublicEventOwnStats,
      )
    0x00D6 -> decoded(body, message_id, public_event_end.decode, PublicEventEnd)
    0x08BB ->
      decoded(body, message_id, unit_public_events.decode, UnitPublicEvents)
    0x05F1 ->
      decoded(body, message_id, finder_role_check.decode, FinderRoleCheck)
    0x0600 ->
      decoded(body, message_id, finder_member_roles.decode, FinderMemberRoles)
    0x05DF ->
      decoded(body, message_id, finder_queue_joined.decode, FinderQueueJoined)
    0x05E1 -> decoded(body, message_id, finder_result.decode, FinderResult)
    0x05E3 -> decoded(body, message_id, finder_state.decode, FinderState)
    0x05CA ->
      decoded(body, message_id, finder_match_ready.decode, FinderMatchReady)
    0x05CC ->
      decoded(
        body,
        message_id,
        finder_member_accepted.decode,
        FinderMemberAccepted,
      )
    0x05BC ->
      decoded(
        body,
        message_id,
        finder_ready_check_off.decode,
        FinderReadyCheckOff,
      )
    0x05C6 ->
      decoded(body, message_id, finder_match_joined.decode, FinderMatchJoined)
    0x05BF ->
      decoded(body, message_id, finder_match_entered.decode, FinderMatchEntered)
    0x05C0 ->
      decoded(body, message_id, finder_match_exited.decode, FinderMatchExited)
    0x05DC ->
      decoded(body, message_id, finder_match_left.decode, FinderMatchLeft)
    0x0614 ->
      decoded(
        body,
        message_id,
        finder_kick_vote_started.decode,
        FinderKickVoteStarted,
      )
    0x060D ->
      decoded(
        body,
        message_id,
        finder_kick_vote_cancelled.decode,
        FinderKickVoteCancelled,
      )
    0x0612 ->
      decoded(
        body,
        message_id,
        finder_kick_vote_failed.decode,
        FinderKickVoteFailed,
      )
    0x061A ->
      decoded(
        body,
        message_id,
        finder_kick_vote_passed.decode,
        FinderKickVotePassed,
      )
    0x0616 ->
      decoded(body, message_id, finder_kick_refused.decode, FinderKickRefused)
    0x0623 ->
      decoded(
        body,
        message_id,
        finder_disband_refused.decode,
        FinderDisbandRefused,
      )
    0x0621 ->
      decoded(
        body,
        message_id,
        finder_disband_vote_started.decode,
        FinderDisbandVoteStarted,
      )
    0x061F ->
      decoded(
        body,
        message_id,
        finder_disband_vote_failed.decode,
        FinderDisbandVoteFailed,
      )
    0x05BE ->
      decoded(
        body,
        message_id,
        finder_match_finished.decode,
        FinderMatchFinished,
      )
    0x05D9 ->
      decoded(body, message_id, finder_penalties.decode, FinderPenalties)
    0x0988 ->
      decoded(body, message_id, store_catalog_begin.decode, StoreCatalogBegin)
    0x098B ->
      decoded(body, message_id, store_catalog_offers.decode, StoreCatalogOffers)
    0x0987 ->
      decoded(body, message_id, store_catalog_end.decode, StoreCatalogEnd)
    0x098A -> decoded(body, message_id, store_error.decode, StoreError)
    0x098C ->
      decoded(
        body,
        message_id,
        store_purchase_result.decode,
        StorePurchaseResult,
      )
    0x0989 ->
      decoded(
        body,
        message_id,
        store_catalog_outdated.decode,
        StoreCatalogOutdated,
      )
    0x098E ->
      decoded(
        body,
        message_id,
        store_purchase_history.decode,
        StorePurchaseHistory,
      )
    0x056D ->
      decoded(body, message_id, item_runes_changed.decode, ItemRunesChanged)
    0x085D -> decoded(body, message_id, rune_result.decode, RuneResult)
    0x047A -> decoded(body, message_id, guild_bank_tab.decode, GuildBankTab)
    0x046F ->
      decoded(
        body,
        message_id,
        guild_bank_item_added.decode,
        GuildBankItemAdded,
      )
    0x0470 ->
      decoded(
        body,
        message_id,
        guild_bank_item_removed.decode,
        GuildBankItemRemoved,
      )
    0x0476 ->
      decoded(
        body,
        message_id,
        guild_bank_item_count.decode,
        GuildBankItemCount,
      )
    0x0478 ->
      decoded(body, message_id, guild_bank_tab_count.decode, GuildBankTabCount)
    0x0479 ->
      decoded(body, message_id, guild_bank_tab_names.decode, GuildBankTabNames)
    0x04BD ->
      decoded(body, message_id, guild_perk_unlocked.decode, GuildPerkUnlocked)
    0x04B6 ->
      decoded(body, message_id, guild_perk_activated.decode, GuildPerkActivated)
    0x04BA -> decoded(body, message_id, guild_perk_ended.decode, GuildPerkEnded)
    0x0487 -> decoded(body, message_id, guild_log_line.decode, GuildLogLine)
    0x048B -> decoded(body, message_id, guild_flags.decode, GuildFlags)
    0x048D -> decoded(body, message_id, guild_funds.decode, GuildFunds)
    0x04A1 ->
      decoded(body, message_id, guild_own_bank_state.decode, GuildOwnBankState)
    0x0489 -> decoded(body, message_id, guild_log.decode, GuildLog)
    0x013E -> decoded(body, message_id, pvp_flag_timer.decode, PvpFlagTimer)
    0x013D ->
      decoded(body, message_id, pvp_flag_timer_ended.decode, PvpFlagTimerEnded)
    0x00EB -> decoded(body, message_id, duel_failed.decode, DuelFailed)
    0x0896 -> decoded(body, message_id, duel_challenged.decode, DuelChallenged)
    0x0894 -> decoded(body, message_id, duel_ended.decode, DuelEnded)
    0x0114 -> decoded(body, message_id, duel_left_area.decode, DuelLeftArea)
    0x00C1 ->
      decoded(
        body,
        message_id,
        duel_warning_cancelled.decode,
        DuelWarningCancelled,
      )
    0x0893 -> decoded(body, message_id, duel_countdown.decode, DuelCountdown)
    0x0895 -> decoded(body, message_id, duel_started.decode, DuelStarted)
    0x08BD -> decoded(body, message_id, unit_pvp_flags.decode, UnitPvpFlags)
    0x04D0 ->
      decoded(
        body,
        message_id,
        guild_standard_changed.decode,
        GuildStandardChanged,
      )
    0x067B ->
      decoded(body, message_id, soldier_event_status.decode, SoldierEventStatus)
    0x0679 ->
      decoded(
        body,
        message_id,
        soldier_event_next_wave.decode,
        SoldierEventNextWave,
      )
    0x067C ->
      decoded(body, message_id, soldier_event_end.decode, SoldierEventEnd)
    0x067F ->
      decoded(body, message_id, soldier_event_death.decode, SoldierEventDeath)
    _ -> Error(UnknownMessage(message_id:))
  }
}

/// The name of a message in the schema.
pub fn name(message: ServerMessage) -> String {
  case message {
    ServerHello(..) -> "server_hello"
    Pong(..) -> "pong"
    LoginAccepted(..) -> "login_accepted"
    LoginRefused(..) -> "login_refused"
    GameServerHandoff(..) -> "game_server_handoff"
    EnterWorld(..) -> "enter_world"
    RealmList(..) -> "realm_list"
    RealmHandoff(..) -> "realm_handoff"
    MovementSendInterval(..) -> "movement_send_interval"
    CharacterList(..) -> "character_list"
    PremiumTier(..) -> "premium_tier"
    AccountEntitlements(..) -> "account_entitlements"
    UnitCreatePet(..) -> "unit_create_pet"
    UnitCreateMount(..) -> "unit_create_mount"
    VehicleSeatTaken(..) -> "vehicle_seat_taken"
    VehicleSeatLeft(..) -> "vehicle_seat_left"
    PetAdded(..) -> "pet_added"
    PetRemoved(..) -> "pet_removed"
    CostumeChanged(..) -> "costume_changed"
    CostumeList(..) -> "costume_list"
    CostumeSaveResult(..) -> "costume_save_result"
    CostumeLookResult(..) -> "costume_look_result"
    CostumeLookList(..) -> "costume_look_list"
    AccountCurrencyList(..) -> "account_currency_list"
    AccountCurrencySet(..) -> "account_currency_set"
    CreateCharacterResult(..) -> "create_character_result"
    PlayCharacterRefused(..) -> "play_character_refused"
    DeleteCharacterResult(..) -> "delete_character_result"
    RenameCharacterResult(..) -> "rename_character_result"
    MaxCharacterLevel(..) -> "max_character_level"
    ServerTutorial(..) -> "server_tutorial"
    DisconnectNotice(..) -> "disconnect_notice"
    UnitCreatePlayer(..) -> "unit_create_player"
    UnitIsPlayer(..) -> "unit_is_player"
    PlayerCharacterState(..) -> "player_character_state"
    QuestLog(..) -> "quest_log"
    QuestPeriodicReset(..) -> "quest_periodic_reset"
    QuestState(..) -> "quest_state"
    QuestObjectiveProgress(..) -> "quest_objective_progress"
    PlayerPath(..) -> "player_path"
    PathClear(..) -> "path_clear"
    PathEpisodeProgress(..) -> "path_episode_progress"
    PathMissionUpdate(..) -> "path_mission_update"
    PathCurrentEpisode(..) -> "path_current_episode"
    PathChangeResult(..) -> "path_change_result"
    PathUnlockResult(..) -> "path_unlock_result"
    ClientControlGranted(..) -> "client_control_granted"
    WorldLoadingScreenShown(..) -> "world_loading_screen_shown"
    ClientControlWithdrawn(..) -> "client_control_withdrawn"
    UnitMovement(..) -> "unit_movement"
    PlayerEnteredWorld(..) -> "player_entered_world"
    UnitDestroyed(..) -> "unit_destroyed"
    CampCountdown(..) -> "camp_countdown"
    LeaveWorld(..) -> "leave_world"
    ChatLineAccepted(..) -> "chat_line_accepted"
    ChatLine(..) -> "chat_line"
    ChatResult(..) -> "chat_result"
    WhisperFailed(..) -> "whisper_failed"
    ChatChannelActionTaken(..) -> "chat_channel_action_taken"
    ChatChannelFlags(..) -> "chat_channel_flags"
    ChatChannelJoinFailed(..) -> "chat_channel_join_failed"
    ChatChannelLeft(..) -> "chat_channel_left"
    ChatChannelMembers(..) -> "chat_channel_members"
    ChatChannelJoined(..) -> "chat_channel_joined"
    ChatZoneNamed(..) -> "chat_zone_named"
    WhoResponse(..) -> "who_response"
    PetStanceChanged(..) -> "pet_stance_changed"
    QuestSpellShortcut(..) -> "quest_spell_shortcut"
    ItemAdded(..) -> "item_added"
    MountUnlocked(..) -> "mount_unlocked"
    VanityPetUnlocked(..) -> "vanity_pet_unlocked"
    ItemCountChanged(..) -> "item_count_changed"
    ItemRemoved(..) -> "item_removed"
    ItemChargesChanged(..) -> "item_charges_changed"
    ItemFlagsChanged(..) -> "item_flags_changed"
    ItemMoved(..) -> "item_moved"
    ItemsSwapped(..) -> "items_swapped"
    ItemActionFailed(..) -> "item_action_failed"
    AbilityTiers(..) -> "ability_tiers"
    SpellUpdate(..) -> "spell_update"
    ActionSetAmps(..) -> "action_set_amps"
    AmpResetResult(..) -> "amp_reset_result"
    ActionSetSwitchResult(..) -> "action_set_switch_result"
    AbilityPoints(..) -> "ability_points"
    AbilityCharges(..) -> "ability_charges"
    ActionSet(..) -> "action_set"
    ActionSetSaved(..) -> "action_set_saved"
    InnateIndexSet(..) -> "innate_index_set"
    UnitCreateCreature(..) -> "unit_create_creature"
    UnitCreateStatic(..) -> "unit_create_static"
    UnitCreateDoor(..) -> "unit_create_door"
    UnitCreateHarvest(..) -> "unit_create_harvest"
    UnitCreateDestructible(..) -> "unit_create_destructible"
    UnitCreatePlug(..) -> "unit_create_plug"
    UnitCreateMailbox(..) -> "unit_create_mailbox"
    UnitCreateBindPoint(..) -> "unit_create_bind_point"
    UnitCreatePortal(..) -> "unit_create_portal"
    UnitCreateGhost(..) -> "unit_create_ghost"
    SpellCastRefused(..) -> "spell_cast_refused"
    SpellCastConfirmed(..) -> "spell_cast_confirmed"
    SpellStarted(..) -> "spell_started"
    SpellGo(..) -> "spell_go"
    SpellMissed(..) -> "spell_missed"
    SpellEffectTick(..) -> "spell_effect_tick"
    SpellFinished(..) -> "spell_finished"
    SpellFailed(..) -> "spell_failed"
    SpellTargetsRemoved(..) -> "spell_targets_removed"
    SpellStackRemoved(..) -> "spell_stack_removed"
    UnitCcStateApplied(..) -> "unit_cc_state_applied"
    UnitCcStateEnded(..) -> "unit_cc_state_ended"
    UnitTetherAnchor(..) -> "unit_tether_anchor"
    SpellThresholdClosed(..) -> "spell_threshold_closed"
    SpellThresholdEnded(..) -> "spell_threshold_ended"
    SpellThresholdOpened(..) -> "spell_threshold_opened"
    SpellThresholdIndex(..) -> "spell_threshold_index"
    UnitHealth(..) -> "unit_health"
    PlayerHealth(..) -> "player_health"
    UnitStatChanged(..) -> "unit_stat_changed"
    ExperienceGained(..) -> "experience_gained"
    PathExperience(..) -> "path_experience"
    UnitFloatStatChanged(..) -> "unit_float_stat_changed"
    UnitPropertiesChanged(..) -> "unit_properties_changed"
    UnitDeathState(..) -> "unit_death_state"
    UnitTarget(..) -> "unit_target"
    UnitThreat(..) -> "unit_threat"
    UnitTag(..) -> "unit_tag"
    UnitCombatState(..) -> "unit_combat_state"
    UnitStealth(..) -> "unit_stealth"
    UnitBonesChanged(..) -> "unit_bones_changed"
    UnitItemVisualsChanged(..) -> "unit_item_visuals_changed"
    ResurrectionWindow(..) -> "resurrection_window"
    CombatLog(..) -> "combat_log"
    CommodityOrderFilled(..) -> "commodity_order_filled"
    CommodityOrderRemoved(..) -> "commodity_order_removed"
    CommodityInfo(..) -> "commodity_info"
    OwnCommodityOrders(..) -> "own_commodity_orders"
    CommodityOrderResult(..) -> "commodity_order_result"
    ItemAuctionSearchResults(..) -> "item_auction_search_results"
    OwnedItemAuctions(..) -> "owned_item_auctions"
    ItemAuctionPostResult(..) -> "item_auction_post_result"
    ItemAuctionBidResult(..) -> "item_auction_bid_result"
    ItemAuctionCancelResult(..) -> "item_auction_cancel_result"
    ItemAuctionBidPosted(..) -> "item_auction_bid_posted"
    ItemAuctionExpired(..) -> "item_auction_expired"
    ItemAuctionOutbid(..) -> "item_auction_outbid"
    ItemAuctionWon(..) -> "item_auction_won"
    CreddExchangeInfo(..) -> "credd_exchange_info"
    TradeItemAdded(..) -> "trade_item_added"
    TradeItemRemoved(..) -> "trade_item_removed"
    TradeMoneyChanged(..) -> "trade_money_changed"
    TradeInvited(..) -> "trade_invited"
    TradeResult(..) -> "trade_result"
    InputKeySet(..) -> "input_key_set"
    InteractionEnded(..) -> "interaction_ended"
    UnitDialogOpen(..) -> "unit_dialog_open"
    VendorItems(..) -> "vendor_items"
    BuybackList(..) -> "buyback_list"
    BuybackAdded(..) -> "buyback_added"
    GenericError(..) -> "generic_error"
    RewardProperties(..) -> "reward_properties"
    BuybackRemoved(..) -> "buyback_removed"
    VendorRepairDone(..) -> "vendor_repair_done"
    ItemDurabilityChanged(..) -> "item_durability_changed"
    CurrencyChanged(..) -> "currency_changed"
    ReputationChanged(..) -> "reputation_changed"
    CurrencyGained(..) -> "currency_gained"
    BindPoint(..) -> "bind_point"
    TradeskillCurrentCraft(..) -> "tradeskill_current_craft"
    TradeskillCraftResult(..) -> "tradeskill_craft_result"
    TradeskillBonusList(..) -> "tradeskill_bonus_list"
    SchematicLearned(..) -> "schematic_learned"
    TradeskillUpdate(..) -> "tradeskill_update"
    ProfessionsList(..) -> "professions_list"
    AchievementList(..) -> "achievement_list"
    AchievementUpdate(..) -> "achievement_update"
    ChallengeRecords(..) -> "challenge_records"
    ChallengeEvent(..) -> "challenge_event"
    ChallengeShared(..) -> "challenge_shared"
    ChallengeShareExpired(..) -> "challenge_share_expired"
    FriendshipList(..) -> "friendship_list"
    FriendshipStatus(..) -> "friendship_status"
    FriendshipAdded(..) -> "friendship_added"
    FriendshipRemoved(..) -> "friendship_removed"
    FriendshipResult(..) -> "friendship_result"
    FriendshipTypeChanged(..) -> "friendship_type_changed"
    FriendshipNoteChanged(..) -> "friendship_note_changed"
    FriendshipInvitesReceived(..) -> "friendship_invites_received"
    FriendshipInviteRemoved(..) -> "friendship_invite_removed"
    CharacterFlags(..) -> "character_flags"
    AccountDisplayName(..) -> "account_display_name"
    AccountPrivacyFlags(..) -> "account_privacy_flags"
    AccountPresence(..) -> "account_presence"
    AccountPublicNote(..) -> "account_public_note"
    FriendshipLocations(..) -> "friendship_locations"
    FriendshipLevelChanged(..) -> "friendship_level_changed"
    FriendshipOnlineChanged(..) -> "friendship_online_changed"
    OwnedTitles(..) -> "owned_titles"
    OwnedTitleUpdate(..) -> "owned_title_update"
    SupplySatchelUpdate(..) -> "supply_satchel_update"
    UnitTitle(..) -> "unit_title"
    UnitGroupChanged(..) -> "unit_group_changed"
    GroupMemberStats(..) -> "group_member_stats"
    GroupMemberPositions(..) -> "group_member_positions"
    RewardTracksReload(..) -> "reward_tracks_reload"
    RewardTrackUpdate(..) -> "reward_track_update"
    RewardTrackProgress(..) -> "reward_track_progress"
    RewardRotation(..) -> "reward_rotation"
    GoodContracts(..) -> "good_contracts"
    CharacterInfoShortAnswer(..) -> "character_info_short_answer"
    CharacterInfoFullAnswer(..) -> "character_info_full_answer"
    HousingBasics(..) -> "housing_basics"
    HousingResidences(..) -> "housing_residences"
    HousingPlots(..) -> "housing_plots"
    ActionBarShortcuts(..) -> "action_bar_shortcuts"
    HousingVendorList(..) -> "housing_vendor_list"
    HousingDecor(..) -> "housing_decor"
    HousingDecorUnit(..) -> "housing_decor_unit"
    HousingResult(..) -> "housing_result"
    NeighbourList(..) -> "neighbour_list"
    AccountFriendCharactersOnline(..) -> "account_friend_characters_online"
    AccountFriendCharacterOffline(..) -> "account_friend_character_offline"
    AccountFriendInvitesReceived(..) -> "account_friend_invites_received"
    AccountFriendInviteRemoved(..) -> "account_friend_invite_removed"
    AccountFriendsReceived(..) -> "account_friends_received"
    AccountFriendZones(..) -> "account_friend_zones"
    AccountFriendPrivateNote(..) -> "account_friend_private_note"
    AccountFriendRemoved(..) -> "account_friend_removed"
    AccountFriendLastOnline(..) -> "account_friend_last_online"
    AccountFriendLevelChanged(..) -> "account_friend_level_changed"
    NeighbourInvited(..) -> "neighbour_invited"
    NeighbourChanged(..) -> "neighbour_changed"
    RandomHomes(..) -> "random_homes"
    LootNotify(..) -> "loot_notify"
    LootRemove(..) -> "loot_remove"
    LootTaken(..) -> "loot_taken"
    UnitCreatePinata(..) -> "unit_create_pinata"
    DailyLoginUpdate(..) -> "daily_login_update"
    AccountOperationResult(..) -> "account_operation_result"
    AccountItemList(..) -> "account_item_list"
    AccountItemAdded(..) -> "account_item_added"
    AccountItemRemoved(..) -> "account_item_removed"
    AccountEntitlementChanged(..) -> "account_entitlement_changed"
    GenericUnlockList(..) -> "generic_unlock_list"
    GenericUnlockAdded(..) -> "generic_unlock_added"
    GenericUnlockResult(..) -> "generic_unlock_result"
    CommunicatorMessage(..) -> "communicator_message"
    TaxiNodeUnlocked(..) -> "taxi_node_unlocked"
    TaxiNodesUnlocked(..) -> "taxi_nodes_unlocked"
    GroupInvited(..) -> "group_invited"
    GroupInviteResult(..) -> "group_invite_result"
    GroupJoinRequest(..) -> "group_join_request"
    GroupRequestResult(..) -> "group_request_result"
    GroupJoin(..) -> "group_join"
    GroupAdd(..) -> "group_add"
    GroupRemove(..) -> "group_remove"
    GroupLeft(..) -> "group_left"
    GroupMemberPromoted(..) -> "group_member_promoted"
    GroupOperationResult(..) -> "group_operation_result"
    GroupMemberFlagsChanged(..) -> "group_member_flags_changed"
    GuildInfoMessage(..) -> "guild_info_message"
    GuildInvite(..) -> "guild_invite"
    GuildJoined(..) -> "guild_joined"
    GuildList(..) -> "guild_list"
    GuildRoster(..) -> "guild_roster"
    GuildMemberChange(..) -> "guild_member_change"
    GuildMemberRemoved(..) -> "guild_member_removed"
    GuildRemoved(..) -> "guild_removed"
    GuildMessageOfTheDay(..) -> "guild_message_of_the_day"
    GuildNameplateChange(..) -> "guild_nameplate_change"
    GuildUnitName(..) -> "guild_unit_name"
    GuildUnitIds(..) -> "guild_unit_ids"
    GuildResultNotice(..) -> "guild_result_notice"
    GuildResultNoticeSecond(..) -> "guild_result_notice_second"
    GuildRanks(..) -> "guild_ranks"
    MailInbox(..) -> "mail_inbox"
    MailDeleted(..) -> "mail_deleted"
    MailResult(..) -> "mail_result"
    MailItemResult(..) -> "mail_item_result"
    RandomRollResult(..) -> "random_roll_result"
    UnitSeatSet(..) -> "unit_seat_set"
    UnitInUseSet(..) -> "unit_in_use_set"
    UnitStandState(..) -> "unit_stand_state"
    InstanceSettingsShow(..) -> "instance_settings_show"
    InstanceSettingsHide(..) -> "instance_settings_hide"
    InstanceResetFailed(..) -> "instance_reset_failed"
    InstanceResetResult(..) -> "instance_reset_result"
    InstanceRestrictedShow(..) -> "instance_restricted_show"
    GroupMemberPlace(..) -> "group_member_place"
    PendingRemovalCancel(..) -> "pending_removal_cancel"
    PendingRemovalStart(..) -> "pending_removal_start"
    SavedInstances(..) -> "saved_instances"
    PublicEventJoin(..) -> "public_event_join"
    PublicEventLeave(..) -> "public_event_leave"
    PublicEventObjective(..) -> "public_event_objective"
    PublicEventOwnStats(..) -> "public_event_own_stats"
    PublicEventEnd(..) -> "public_event_end"
    UnitPublicEvents(..) -> "unit_public_events"
    FinderRoleCheck(..) -> "finder_role_check"
    FinderMemberRoles(..) -> "finder_member_roles"
    FinderQueueJoined(..) -> "finder_queue_joined"
    FinderResult(..) -> "finder_result"
    FinderState(..) -> "finder_state"
    FinderMatchReady(..) -> "finder_match_ready"
    FinderMemberAccepted(..) -> "finder_member_accepted"
    FinderReadyCheckOff(..) -> "finder_ready_check_off"
    FinderMatchJoined(..) -> "finder_match_joined"
    FinderMatchEntered(..) -> "finder_match_entered"
    FinderMatchExited(..) -> "finder_match_exited"
    FinderMatchLeft(..) -> "finder_match_left"
    FinderKickVoteStarted(..) -> "finder_kick_vote_started"
    FinderKickVoteCancelled(..) -> "finder_kick_vote_cancelled"
    FinderKickVoteFailed(..) -> "finder_kick_vote_failed"
    FinderKickVotePassed(..) -> "finder_kick_vote_passed"
    FinderKickRefused(..) -> "finder_kick_refused"
    FinderDisbandRefused(..) -> "finder_disband_refused"
    FinderDisbandVoteStarted(..) -> "finder_disband_vote_started"
    FinderDisbandVoteFailed(..) -> "finder_disband_vote_failed"
    FinderMatchFinished(..) -> "finder_match_finished"
    FinderPenalties(..) -> "finder_penalties"
    StoreCatalogBegin(..) -> "store_catalog_begin"
    StoreCatalogOffers(..) -> "store_catalog_offers"
    StoreCatalogEnd(..) -> "store_catalog_end"
    StoreError(..) -> "store_error"
    StorePurchaseResult(..) -> "store_purchase_result"
    StoreCatalogOutdated(..) -> "store_catalog_outdated"
    StorePurchaseHistory(..) -> "store_purchase_history"
    ItemRunesChanged(..) -> "item_runes_changed"
    RuneResult(..) -> "rune_result"
    GuildBankTab(..) -> "guild_bank_tab"
    GuildBankItemAdded(..) -> "guild_bank_item_added"
    GuildBankItemRemoved(..) -> "guild_bank_item_removed"
    GuildBankItemCount(..) -> "guild_bank_item_count"
    GuildBankTabCount(..) -> "guild_bank_tab_count"
    GuildBankTabNames(..) -> "guild_bank_tab_names"
    GuildPerkUnlocked(..) -> "guild_perk_unlocked"
    GuildPerkActivated(..) -> "guild_perk_activated"
    GuildPerkEnded(..) -> "guild_perk_ended"
    GuildLogLine(..) -> "guild_log_line"
    GuildFlags(..) -> "guild_flags"
    GuildFunds(..) -> "guild_funds"
    GuildOwnBankState(..) -> "guild_own_bank_state"
    GuildLog(..) -> "guild_log"
    PvpFlagTimer(..) -> "pvp_flag_timer"
    PvpFlagTimerEnded(..) -> "pvp_flag_timer_ended"
    DuelFailed(..) -> "duel_failed"
    DuelChallenged(..) -> "duel_challenged"
    DuelEnded(..) -> "duel_ended"
    DuelLeftArea(..) -> "duel_left_area"
    DuelWarningCancelled(..) -> "duel_warning_cancelled"
    DuelCountdown(..) -> "duel_countdown"
    DuelStarted(..) -> "duel_started"
    UnitPvpFlags(..) -> "unit_pvp_flags"
    GuildStandardChanged(..) -> "guild_standard_changed"
    SoldierEventStatus(..) -> "soldier_event_status"
    SoldierEventNextWave(..) -> "soldier_event_next_wave"
    SoldierEventEnd(..) -> "soldier_event_end"
    SoldierEventDeath(..) -> "soldier_event_death"
  }
}

fn decoded(
  body: BitArray,
  message_id: Int,
  decode: fn(BitArray) -> Result(message, DecodeError),
  variant: fn(message) -> ServerMessage,
) -> Result(ServerMessage, ServerMessageError) {
  case decode(body) {
    Ok(message) -> Ok(variant(message))
    Error(error) -> Error(Malformed(message_id:, error:))
  }
}
