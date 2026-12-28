//// The messages the client sends reach their own decoders. Expected values come
//// from these places.
//// - The schema's directions: every message that travels client to server or
////   either way has a decoder in `client_message`, and no other does.
//// - The ping's number is below 20 (opcode.0x0).
//// - An empty body ends inside the login request's first field, a build of 32
////   bits (opcode.0x592).

import genesis_prime/data/message/ability_hold.{AbilityHold}
import genesis_prime/data/message/account_item_take_request.{
  AccountItemTakeRequest,
}
import genesis_prime/data/message/action_set_save.{ActionSetSave}
import genesis_prime/data/message/action_set_switch_request.{
  ActionSetSwitchRequest,
}
import genesis_prime/data/message/action_set_tier_change.{ActionSetTierChange}
import genesis_prime/data/message/amp_reset_request.{AmpResetRequest}
import genesis_prime/data/message/bag_item_to_bank.{BagItemToBank}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/bug_report.{BugReport}
import genesis_prime/data/message/camp_finished.{CampFinished}
import genesis_prime/data/message/camp_request.{CampRequest}
import genesis_prime/data/message/cancel_buff.{CancelBuff}
import genesis_prime/data/message/cancel_cast.{CancelCast}
import genesis_prime/data/message/cast_ability.{CastAbility}
import genesis_prime/data/message/cast_ability_at_point.{CastAbilityAtPoint}
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/cast_bar_shortcut.{CastBarShortcut}
import genesis_prime/data/message/cast_bind_point.{CastBindPoint}
import genesis_prime/data/message/cast_objective_ability.{CastObjectiveAbility}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/chair_sit_request.{ChairSitRequest}
import genesis_prime/data/message/challenge_choice.{ChallengeChoice}
import genesis_prime/data/message/character_info_request.{CharacterInfoRequest}
import genesis_prime/data/message/character_select_start.{CharacterSelectStart}
import genesis_prime/data/message/chat_channel_join_request.{
  ChatChannelJoinRequest,
}
import genesis_prime/data/message/chat_channel_kick_request.{
  ChatChannelKickRequest,
}
import genesis_prime/data/message/chat_channel_leave_request.{
  ChatChannelLeaveRequest,
}
import genesis_prime/data/message/chat_channel_list_request.{
  ChatChannelListRequest,
}
import genesis_prime/data/message/chat_channel_moderator_request.{
  ChatChannelModeratorRequest,
}
import genesis_prime/data/message/chat_channel_mute_request.{
  ChatChannelMuteRequest,
}
import genesis_prime/data/message/chat_channel_owner_request.{
  ChatChannelOwnerRequest,
}
import genesis_prime/data/message/chat_channel_password_request.{
  ChatChannelPasswordRequest,
}
import genesis_prime/data/message/choose_realm.{ChooseRealm}
import genesis_prime/data/message/choose_resurrection.{ChooseResurrection}
import genesis_prime/data/message/client_activate_unit.{ClientActivateUnit}
import genesis_prime/data/message/client_control_echoed.{ClientControlEchoed}
import genesis_prime/data/message/client_default_attack.{ClientDefaultAttack}
import genesis_prime/data/message/client_message
import genesis_prime/data/message/client_option.{ClientOption}
import genesis_prime/data/message/client_set_target.{ClientSetTarget}
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/client_wrapper.{ClientWrapper}
import genesis_prime/data/message/close_notice.{CloseNotice}
import genesis_prime/data/message/combat_log_flag.{CombatLogFlag}
import genesis_prime/data/message/combat_log_kinds.{CombatLogKinds}
import genesis_prime/data/message/create_character.{CreateCharacter}
import genesis_prime/data/message/create_character_carrier.{
  CreateCharacterCarrier,
}
import genesis_prime/data/message/credd_exchange_request.{CreddExchangeRequest}
import genesis_prime/data/message/daily_login_rewards_request.{
  DailyLoginRewardsRequest,
}
import genesis_prime/data/message/dash.{Dash}
import genesis_prime/data/message/dash_press.{DashPress}
import genesis_prime/data/message/delete_character.{DeleteCharacter}
import genesis_prime/data/message/dialog_responses_shown.{DialogResponsesShown}
import genesis_prime/data/message/duel_accept.{DuelAccept}
import genesis_prime/data/message/duel_decline.{DuelDecline}
import genesis_prime/data/message/duel_forfeit.{DuelForfeit}
import genesis_prime/data/message/duel_request.{DuelRequest}
import genesis_prime/data/message/emote_request.{EmoteRequest}
import genesis_prime/data/message/fell_below_floor.{FellBelowFloor}
import genesis_prime/data/message/flight_purchase_request.{FlightPurchaseRequest}
import genesis_prime/data/message/frame_time_report.{FrameTimeReport}
import genesis_prime/data/message/friendship_add_by_identity.{
  FriendshipAddByIdentity,
}
import genesis_prime/data/message/friendship_add_request.{FriendshipAddRequest}
import genesis_prime/data/message/friendship_invite_answer
import genesis_prime/data/message/friendship_invite_response.{
  FriendshipInviteResponse,
}
import genesis_prime/data/message/friendship_invites_seen.{FriendshipInvitesSeen}
import genesis_prime/data/message/friendship_remove_by_identity.{
  FriendshipRemoveByIdentity,
}
import genesis_prime/data/message/friendship_remove_by_name.{
  FriendshipRemoveByName,
}
import genesis_prime/data/message/friendship_set_note.{FriendshipSetNote}
import genesis_prime/data/message/game_hello_reply.{GameHelloReply}
import genesis_prime/data/message/generic_unlock_request.{GenericUnlockRequest}
import genesis_prime/data/message/graphics_report.{GraphicsReport}
import genesis_prime/data/message/group_invite.{GroupInvite}
import genesis_prime/data/message/group_invite_response.{GroupInviteResponse}
import genesis_prime/data/message/group_kick.{GroupKick}
import genesis_prime/data/message/group_leave.{GroupLeave}
import genesis_prime/data/message/group_promote.{GroupPromote}
import genesis_prime/data/message/group_request_answer.{GroupRequestAnswer}
import genesis_prime/data/message/group_request_join.{GroupRequestJoin}
import genesis_prime/data/message/guild_bank_tab_request.{GuildBankTabRequest}
import genesis_prime/data/message/guild_invite_response.{GuildInviteResponse}
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_perk_activate.{GuildPerkActivate}
import genesis_prime/data/message/guild_register.{GuildRegister}
import genesis_prime/data/message/guild_standard.{GuildStandard}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/data/message/impact_severity.{ImpactSeverity}
import genesis_prime/data/message/innate_index_chosen.{InnateIndexChosen}
import genesis_prime/data/message/input_key_set.{InputKeySet}
import genesis_prime/data/message/input_key_set_request.{InputKeySetRequest}
import genesis_prime/data/message/input_key_set_select.{InputKeySetSelect}
import genesis_prime/data/message/instance_reset_request.{InstanceResetRequest}
import genesis_prime/data/message/instance_settings_chosen.{
  InstanceSettingsChosen,
}
import genesis_prime/data/message/instance_settings_closed.{
  InstanceSettingsClosed,
}
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/item_delete.{ItemDelete}
import genesis_prime/data/message/item_move.{ItemMove}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_salvage_request.{ItemSalvageRequest}
import genesis_prime/data/message/item_split.{ItemSplit}
import genesis_prime/data/message/item_use.{ItemUse}
import genesis_prime/data/message/key_binding.{KeyBinding}
import genesis_prime/data/message/leave_ride_request.{LeaveRideRequest}
import genesis_prime/data/message/login_request.{LoginRequest}
import genesis_prime/data/message/loot_vacuum.{LootVacuum}
import genesis_prime/data/message/mail_delete.{MailDelete}
import genesis_prime/data/message/mail_open.{MailOpen}
import genesis_prime/data/message/mail_pay_cod.{MailPayCod}
import genesis_prime/data/message/mail_return.{MailReturn}
import genesis_prime/data/message/mail_send.{MailSend}
import genesis_prime/data/message/mail_take_all.{MailTakeAll}
import genesis_prime/data/message/mail_take_credits.{MailTakeCredits}
import genesis_prime/data/message/mail_take_item.{MailTakeItem}
import genesis_prime/data/message/move_speed_setting.{MoveSpeedSetting}
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_mode.{MovementMode}
import genesis_prime/data/message/movement_time.{MovementTime}
import genesis_prime/data/message/network_report.{NetworkReport}
import genesis_prime/data/message/own_auctions_request.{OwnAuctionsRequest}
import genesis_prime/data/message/own_commodity_orders_request.{
  OwnCommodityOrdersRequest,
}
import genesis_prime/data/message/path_change_request.{PathChangeRequest}
import genesis_prime/data/message/path_place_request.{PathPlaceRequest}
import genesis_prime/data/message/path_unlock_request.{PathUnlockRequest}
import genesis_prime/data/message/pet_button_pressed.{PetButtonPressed}
import genesis_prime/data/message/pet_command_pressed.{PetCommandPressed}
import genesis_prime/data/message/pet_stance_chosen.{PetStanceChosen}
import genesis_prime/data/message/ping.{Ping}
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/message/player_report.{PlayerReport}
import genesis_prime/data/message/pong.{Pong}
import genesis_prime/data/message/pre_game_activity.{PreGameActivity}
import genesis_prime/data/message/premium_lockbox_key_request.{
  PremiumLockboxKeyRequest,
}
import genesis_prime/data/message/quest_abandon.{QuestAbandon}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/message/quest_ignore.{QuestIgnore}
import genesis_prime/data/message/quest_mention.{QuestMention}
import genesis_prime/data/message/quest_retry.{QuestRetry}
import genesis_prime/data/message/quest_track.{QuestTrack}
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn}
import genesis_prime/data/message/random_roll_request.{RandomRollRequest}
import genesis_prime/data/message/rapid_transport_request.{RapidTransportRequest}
import genesis_prime/data/message/realm_select_start.{RealmSelectStart}
import genesis_prime/data/message/recall_action.{RecallDeath}
import genesis_prime/data/message/rename_character.{RenameCharacter}
import genesis_prime/data/message/replay_level_up.{ReplayLevelUp}
import genesis_prime/data/message/reward_rotation_request.{RewardRotationRequest}
import genesis_prime/data/message/reward_track_claim_request.{
  RewardTrackClaimRequest,
}
import genesis_prime/data/message/scanbot_request.{ScanbotRequest}
import genesis_prime/data/message/send_chat_line.{SendChatLine}
import genesis_prime/data/message/send_whisper.{SendWhisper}
import genesis_prime/data/message/sprint.{Sprint}
import genesis_prime/data/message/statistic_event.{StatisticEvent}
import genesis_prime/data/message/stuck_recall.{StuckRecall}
import genesis_prime/data/message/suggestion.{Suggestion}
import genesis_prime/data/message/supply_satchel_move_in.{SupplySatchelMoveIn}
import genesis_prime/data/message/supply_satchel_move_out.{SupplySatchelMoveOut}
import genesis_prime/data/message/take_loot.{TakeLoot}
import genesis_prime/data/message/take_me_home_request.{TakeMeHomeRequest}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/title_show_request.{TitleShowRequest}
import genesis_prime/data/message/toggle_weapons.{ToggleWeapons}
import genesis_prime/data/message/trade_accept.{TradeAccept}
import genesis_prime/data/message/trade_cancel.{TradeCancel}
import genesis_prime/data/message/trade_commit.{TradeCommit}
import genesis_prime/data/message/trade_decline.{TradeDecline}
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/message/trade_item_remove.{TradeItemRemove}
import genesis_prime/data/message/trade_money_set.{TradeMoneySet}
import genesis_prime/data/message/tradeskill_additive_add.{TradeskillAdditiveAdd}
import genesis_prime/data/message/tradeskill_circuit_finish.{
  TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_craft.{TradeskillCraft}
import genesis_prime/data/message/tradeskill_craft_abandon.{
  TradeskillCraftAbandon,
}
import genesis_prime/data/message/tradeskill_grid_craft.{TradeskillGridCraft}
import genesis_prime/data/message/tradeskill_grid_finish.{TradeskillGridFinish}
import genesis_prime/data/message/tradeskill_learn.{TradeskillLearn}
import genesis_prime/data/message/tradeskill_talent_pick.{TradeskillTalentPick}
import genesis_prime/data/message/tradeskill_talent_reset.{TradeskillTalentReset}
import genesis_prime/data/message/vanity_pet_request.{VanityPetRequest}
import genesis_prime/data/message/vendor_buyback.{VendorBuyback}
import genesis_prime/data/message/vendor_purchase.{VendorPurchase}
import genesis_prime/data/message/vendor_sale.{VendorSale}
import genesis_prime/data/message/vendor_sell_junk.{VendorSellJunk}
import genesis_prime/data/message/watchdog_report.{WatchdogReport}
import genesis_prime/data/message/who_request.{WhoRequest}
import genesis_prime/data/message/who_term.{Race}
import genesis_prime/data/message/who_term_race.{WhoTermRace}
import genesis_prime/data/message/world_entry_options.{WorldEntryOptions}
import genesis_prime/data/message/world_message.{WorldMessage}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import gleam/int
import gleam/list
import support/committed_schema
import support/message_support
import support/routed_message
import tools/message_schema
import tools/owned_test
import unitest

pub fn every_message_the_client_sends_reaches_its_own_decoder_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("registry")
  let samples = client_samples()
  let schema = committed_schema.read()
  let client_ids =
    list.filter_map(schema.messages, fn(message) {
      case message.direction {
        message_schema.ClientToServer | message_schema.Both -> Ok(message.id)
        message_schema.ServerToClient -> Error(Nil)
      }
    })
  assert list.sort(list.map(samples, fn(sample) { sample.0 }), int.compare)
    == list.sort(client_ids, int.compare)
    as "there is one sample for each message the schema says the client sends"
  list.each(samples, fn(sample) {
    let #(id, message) = sample
    let assert Ok(body) = client_message.encode(message)
      as "every sample field is within its width"
    assert client_message.decode(message_id: id, body:) == Ok(message)
      as "the body decodes as the message its number names"
    assert client_message.message_id(message) == id
      as "the message names its own number"
  })
}

/// A press placed on the ground (opcode.0x9b, writer 0x140093950): the cast id, the bag slot
/// and the point's three 32-bit floats, here 1.5, -2.25 and 3.0, with no target and no press
/// bit.
pub fn a_placed_cast_reads_its_cast_id_bag_slot_and_point_test() -> Nil {
  use <- owned_test.run(5000)
  assert client_message.decode(
      message_id: 0x9B,
      body: message_support.hex(
        "03 28 00 80 02 00 00 00 c0 3f 00 00 10 c0 00 00 40 40",
      ),
    )
    == Ok(
      client_message.CastAbilityAtPoint(CastAbilityAtPoint(
        client_cast_id: 0x80002803,
        bag_index: 2,
        x: 0x3FC00000,
        y: 0xC0100000,
        z: 0x40400000,
      )),
    )
    as "opcode.0x9b"
}

pub fn a_number_no_client_message_has_is_unknown_and_a_refused_body_is_malformed_test() -> Nil {
  use <- owned_test.run(30_000)
  assert client_message.decode(message_id: 0x0003, body: <<>>)
    == Error(client_message.UnknownMessage(message_id: 0x0003))
    as "0x0003 travels server to client only (opcode.0x3)"
  assert client_message.decode(message_id: 0xFFFF, body: <<>>)
    == Error(client_message.UnknownMessage(message_id: 0xFFFF))
    as "no message has the number 0xFFFF"
  assert client_message.decode(message_id: 0x0000, body: <<20>>)
    == Error(client_message.Malformed(
      message_id: 0x0000,
      error: bit_stream.UnexpectedValue(field: "sequence_number", value: 20),
    ))
    as "a ping's number is below 20 (opcode.0x0)"
  assert client_message.decode(message_id: 0x0592, body: <<>>)
    == Error(client_message.Malformed(
      message_id: 0x0592,
      error: bit_stream.EndOfData,
    ))
    as "an empty body ends inside the login request's first field"
}

/// One message of each kind the client sends, with its number, each field
/// within its width in the schema: written by hand, or made from the schema for a message whose
/// entry names its feature and that has none here.
pub fn client_samples() -> List(#(Int, client_message.ClientMessage)) {
  let by_hand = hand_samples()
  let made =
    list.filter(routed_message.samples(), fn(sample) {
      list.key_find(by_hand, sample.0) == Error(Nil)
    })
  list.append(by_hand, made)
}

fn hand_samples() -> List(#(Int, client_message.ClientMessage)) {
  [
    #(0x0000, client_message.Ping(message: Ping(sequence_number: 19))),
    #(0x0001, client_message.Pong(message: Pong(sequence_number: 200))),
    #(0x0002, client_message.CloseNotice(message: CloseNotice)),
    #(
      0x0592,
      client_message.LoginRequest(message: LoginRequest(
        build: 16_042,
        files_digest: 0x0123_4567_89AB_CDEF,
        account_name: "account",
        user_id: <<1:size(128)>>,
        game_token: <<2:size(128)>>,
        client_address: 6,
        language: 7,
        premium_system: 8,
        unset_word: 9,
        processor_manufacturer: "maker",
        processor_name: "processor",
        processor_description: "description",
        processor_family: 25,
        processor_level: 26,
        processor_revision: 27,
        processor_clock_speed: 4200,
        processor_core_count: 8,
        memory_mebibytes: 32_768,
        video_adapter_description: "adapter",
        video_adapter_vendor_id: 0x10DE,
        video_adapter_device_id: 0x2684,
        video_adapter_subsystem_id: 3,
        video_adapter_revision: 161,
        video_adapter_memory_mebibytes: 4095,
        processor_architecture: 9,
        windows_version: 10,
        service_pack: 0,
        os_flags: 1,
        realm_data_center_id: 9,
      )),
    ),
    #(
      0x058F,
      client_message.GameHelloReply(message: GameHelloReply(
        account_id: 1,
        session_key: <<3:size(128)>>,
        zero: 3,
        account_name: "account",
        three: 5,
      )),
    ),
    #(
      0x07E0,
      client_message.CharacterSelectStart(message: CharacterSelectStart),
    ),
    #(0x07A4, client_message.RealmSelectStart(message: RealmSelectStart)),
    #(
      0x0244,
      client_message.ClientWrapper(
        message: ClientWrapper(inner_frame: <<7:little-size(32), 0x92, 0x05, 9>>),
      ),
    ),
    #(
      0x038C,
      client_message.WorldMessage(
        message: WorldMessage(send_kind: 3, inner_frame: <<
          6:little-size(32),
          0xF2,
          0x00,
        >>),
      ),
    ),
    #(
      0x025B,
      client_message.CreateCharacter(
        message: CreateCharacter(
          creation_id: 4,
          name: "Name",
          path: 1,
          customisation_labels: [1, 2],
          customisation_values: [3, 4],
          bone_values: [0, 1, 2],
        ),
      ),
    ),
    #(
      0x025C,
      client_message.CreateCharacterCarrier(
        message: CreateCharacterCarrier(inner_frame: <<
          6:little-size(32),
          0x5B,
          0x02,
        >>),
      ),
    ),
    #(
      0x07DD,
      client_message.PlayCharacter(message: PlayCharacter(character_id: 5)),
    ),
    #(
      0x0352,
      client_message.DeleteCharacter(message: DeleteCharacter(character_id: 6)),
    ),
    #(
      0x0786,
      client_message.RenameCharacter(message: RenameCharacter(
        character_id: 7,
        name: "Other",
      )),
    ),
    #(0x07DF, client_message.ChooseRealm(message: ChooseRealm(realm_id: 1))),
    #(
      0x0597,
      client_message.CharacterInfoRequest(message: CharacterInfoRequest(
        kind: 4,
        realm: 1,
        character_id: 7,
      )),
    ),
    #(
      0x03B4,
      client_message.FriendshipAddRequest(message: FriendshipAddRequest(
        target_name: "Zed",
        realm_name: "",
        friendship_type: 1,
        note: "Hi",
      )),
    ),
    #(
      0x03C1,
      client_message.FriendshipRemoveByIdentity(
        message: FriendshipRemoveByIdentity(
          realm_id: 1,
          character_id: 7,
          friendship_type: 3,
        ),
      ),
    ),
    #(
      0x0168,
      client_message.MailSend(
        message: MailSend(
          recipient_name: "Zed Qu",
          recipient_realm_name: "",
          subject: "Hello",
          body: "Welcome",
          gift_amount: 0,
          cash_on_delivery_amount: 0,
          delivery_speed: 0,
          mailbox_unit_id: 0,
          item_ids: <<0:size(640)>>,
        ),
      ),
    ),
    #(0x0122, client_message.MailOpen(message: MailOpen(mail_ids: [7, 9]))),
    #(
      0x0830,
      client_message.BugReport(message: BugReport(
        subcategory_id: 7,
        unit_id: 0,
        quest_id: 88,
        description: "The door",
      )),
    ),
    #(0x0833, client_message.Suggestion(message: Suggestion(text: "Benches"))),
    #(
      0x06C5,
      client_message.PlayerReport(message: PlayerReport(
        realm_id: 5,
        character_id: 1_000_001,
        reason: 1,
        source: 4,
        text: "Gold seller",
        context_id: 4_000_001,
        days_from_now: 0xBF000000,
        ignore_permanently: 1,
      )),
    ),
    #(0x011E, client_message.MailDelete(message: MailDelete(mail_ids: [7]))),
    #(
      0x0126,
      client_message.MailTakeItem(message: MailTakeItem(
        mail_id: 7,
        position: 1,
        mailbox_unit_id: 9,
      )),
    ),
    #(
      0x0127,
      client_message.MailTakeCredits(message: MailTakeCredits(
        mail_id: 7,
        mailbox_unit_id: 9,
      )),
    ),
    #(
      0x0123,
      client_message.MailPayCod(message: MailPayCod(
        mail_id: 7,
        mailbox_unit_id: 9,
      )),
    ),
    #(0x0124, client_message.MailReturn(message: MailReturn(mail_id: 7))),
    #(
      0x0125,
      client_message.MailTakeAll(message: MailTakeAll(
        mail_ids: [7, 8],
        mailbox_unit_id: 9,
      )),
    ),
    #(
      0x03C2,
      client_message.FriendshipRemoveByName(message: FriendshipRemoveByName(
        name: "Zed",
        realm_name: "",
        friendship_type: 0,
      )),
    ),
    #(
      0x03BC,
      client_message.FriendshipInviteResponse(message: FriendshipInviteResponse(
        invite_id: 77,
        response: friendship_invite_answer.Decline,
      )),
    ),
    #(
      0x0416,
      client_message.GroupInvite(message: GroupInvite(
        name: "Zed",
        realm_name: "Aria",
      )),
    ),
    #(
      0x0422,
      client_message.GroupRequestJoin(message: GroupRequestJoin(
        name: "Zed",
        realm_name: "Aria",
      )),
    ),
    #(
      0x041A,
      client_message.GroupInviteResponse(message: GroupInviteResponse(
        invite_id: 9,
        accepted: 1,
        roles: 5,
      )),
    ),
    #(
      0x0153,
      client_message.InstanceResetRequest(message: InstanceResetRequest(
        unit_id: 9,
      )),
    ),
    #(
      0x042B,
      client_message.GroupLeave(message: GroupLeave(group_id: 77, disband: 1)),
    ),
    #(
      0x0428,
      client_message.GroupKick(message: GroupKick(
        group_id: 77,
        realm_id: 1,
        character_id: 7,
      )),
    ),
    #(
      0x0446,
      client_message.GroupPromote(message: GroupPromote(
        group_id: 77,
        realm_id: 1,
        character_id: 7,
      )),
    ),
    #(
      0x0453,
      client_message.GroupRequestAnswer(message: GroupRequestAnswer(
        request_token: 12,
        accepted: 1,
        requester_name: "Zed",
        answers_request: 1,
      )),
    ),
    #(
      0x03BD,
      client_message.FriendshipInvitesSeen(
        message: FriendshipInvitesSeen(invite_ids: [77, 78]),
      ),
    ),
    #(
      0x03C7,
      client_message.FriendshipSetNote(message: FriendshipSetNote(
        realm_id: 1,
        character_id: 7,
        note: "Hi",
      )),
    ),
    #(
      0x03B3,
      client_message.FriendshipAddByIdentity(message: FriendshipAddByIdentity(
        realm_id: 1,
        character_id: 7,
        friendship_type: 1,
        note: "Hi",
      )),
    ),
    #(
      0x078E,
      client_message.TitleShowRequest(message: TitleShowRequest(title_id: 12)),
    ),
    #(
      0x00FF,
      client_message.FlightPurchaseRequest(
        message: FlightPurchaseRequest(route_ids: [3, 4]),
      ),
    ),
    #(
      0x07CC,
      client_message.RewardRotationRequest(message: RewardRotationRequest(
        content_type: 2,
      )),
    ),
    #(
      0x07CE,
      client_message.RewardTrackClaimRequest(message: RewardTrackClaimRequest(
        reward_id: 69,
        choice_index: 1,
      )),
    ),
    #(
      0x071B,
      client_message.RandomRollRequest(message: RandomRollRequest(
        realm: 0,
        character_id: 0,
        min: 1,
        max: 100,
        result: 0,
      )),
    ),
    #(
      0x0151,
      client_message.AmpResetRequest(message: AmpResetRequest(
        action_set_index: 0,
        reset_type: 2,
        id: 220,
      )),
    ),
    #(
      0x0174,
      client_message.ActionSetSwitchRequest(message: ActionSetSwitchRequest(
        action_set_index: 1,
      )),
    ),
    #(
      0x014E,
      client_message.ChairSitRequest(message: ChairSitRequest(
        chair_unit_id: 7,
        always_zero: 0,
      )),
    ),
    #(
      0x037E,
      client_message.EmoteRequest(message: EmoteRequest(
        emote_id: 366,
        seed: 5,
        target_unit_id: 0,
        has_target: 0,
        silent: 1,
      )),
    ),
    #(
      0x00F3,
      client_message.PathPlaceRequest(message: PathPlaceRequest(
        path_mission_id: 35,
        node: 0,
      )),
    ),
    #(
      0x06B2,
      client_message.PathChangeRequest(message: PathChangeRequest(
        path: 2,
        pays_to_skip_cooldown: 1,
      )),
    ),
    #(
      0x06BD,
      client_message.PathUnlockRequest(message: PathUnlockRequest(path: 3)),
    ),
    #(0x052E, client_message.TakeMeHomeRequest(message: TakeMeHomeRequest)),
    #(0x07A5, client_message.ReplayLevelUp(message: ReplayLevelUp(level: 4))),
    #(
      0x0635,
      client_message.ClientControlEchoed(message: ClientControlEchoed(
        echo_value: 8,
      )),
    ),
    #(
      0x00F2,
      client_message.TerrainLoaded(message: TerrainLoaded(world_zone_id: 2)),
    ),
    #(
      0x00BE,
      client_message.VendorPurchase(message: VendorPurchase(
        unique_id: 3,
        quantity: 2,
      )),
    ),
    #(
      0x0166,
      client_message.VendorSale(message: VendorSale(
        place: ItemPlace(location: 1, bag_index: 2),
        quantity: 4,
      )),
    ),
    #(0x0167, client_message.VendorSellJunk(message: VendorSellJunk)),
    #(
      0x00C5,
      client_message.ChallengeChoice(message: ChallengeChoice(
        challenge_id: 220,
        choice: 1,
      )),
    ),
    #(
      0x0839,
      client_message.AccountItemTakeRequest(message: AccountItemTakeRequest(
        entry_id: 0x0123_4567_89AB_CDEF,
      )),
    ),
    #(
      0x078F,
      client_message.DailyLoginRewardsRequest(message: DailyLoginRewardsRequest),
    ),
    #(
      0x079E,
      client_message.PremiumLockboxKeyRequest(message: PremiumLockboxKeyRequest),
    ),
    #(
      0x014F,
      client_message.TakeLoot(message: TakeLoot(
        owner_unit_id: 4001,
        loot_id: 4002,
        one_item: 0,
      )),
    ),
    #(0x01AD, client_message.LootVacuum(message: LootVacuum)),
    #(
      0x0857,
      client_message.TradeskillLearn(message: TradeskillLearn(
        learn_id: 13,
        replaced_id: 12,
      )),
    ),
    #(
      0x084E,
      client_message.TradeskillTalentPick(message: TradeskillTalentPick(
        tradeskill_id: 1,
        tier_index: 2,
        bonus_id: 303,
      )),
    ),
    #(
      0x0858,
      client_message.TradeskillTalentReset(message: TradeskillTalentReset(
        tradeskill_id: 1,
      )),
    ),
    #(
      0x00BB,
      client_message.VendorBuyback(message: VendorBuyback(buyback_id: 5)),
    ),
    #(0x00BF, client_message.CampRequest(message: CampRequest(start: 1))),
    #(0x00C0, client_message.CampFinished(message: CampFinished)),
    #(
      0x0637,
      client_message.PlayerMovement(
        message: PlayerMovement(client_clock: 0x1234, commands: [
          movement_command.Time(MovementTime(time: 0x1335)),
          movement_command.Mode(MovementMode(mode: 3)),
        ]),
      ),
    ),
    #(
      0x063A,
      client_message.WorldZoneChanged(message: WorldZoneChanged(
        old_world_zone_id: 1,
        new_world_zone_id: 2,
      )),
    ),
    #(
      0x00D2,
      client_message.InstanceSettingsClosed(message: InstanceSettingsClosed(
        unit_id: 0,
      )),
    ),
    #(
      0x0163,
      client_message.InstanceSettingsChosen(message: InstanceSettingsChosen(
        unit_id: 9,
        difficulty: 0,
        prime_level: 0,
        flags: 0,
      )),
    ),
    #(
      0x00D5,
      client_message.WorldEntryOptions(message: WorldEntryOptions(
        input_flags: 1,
        combat_log_hides_other_players: 0,
        combat_log_hidden_kinds: 3,
      )),
    ),
    #(
      0x0248,
      client_message.CombatLogFlag(message: CombatLogFlag(
        hides_other_players: 1,
      )),
    ),
    #(
      0x0249,
      client_message.CombatLogKinds(message: CombatLogKinds(
        hidden_kinds: 0x2001,
      )),
    ),
    #(
      0x063B,
      client_message.MoveSpeedSetting(message: MoveSpeedSetting(move_speed: 2)),
    ),
    #(0x015C, client_message.Dash(message: Dash(direction: 4))),
    #(0x00DE, client_message.DashPress(message: DashPress(direction: 3))),
    #(0x017E, client_message.Sprint(message: Sprint(start: 1))),
    #(0x0177, client_message.ToggleWeapons(message: ToggleWeapons(sheathe: 1))),
    #(
      0x00FB,
      client_message.ImpactSeverity(message: ImpactSeverity(
        impact_severity: 0x40000000,
      )),
    ),
    #(
      0x00FC,
      client_message.FellBelowFloor(message: FellBelowFloor(
        no_ground: 1,
        camera_x: 0x3F800000,
        camera_y: 0x40000000,
        camera_z: 0xC0400000,
      )),
    ),
    #(
      0x01C3,
      client_message.SendChatLine(message: SendChatLine(
        channel_type: 4,
        channel_id: 0,
        text: [0x48, 0x65, 0x6C, 0x6C, 0x6F],
        formats: [],
        chat_message_id: 1,
      )),
    ),
    #(
      0x01D4,
      client_message.SendWhisper(message: SendWhisper(
        target_name: bit_stream.utf16_units("Ab Cd"),
        target_realm_name: [],
        text: [0x48, 0x69],
        formats: [],
        chat_message_id: 2,
        account: 0,
      )),
    ),
    #(
      0x009A,
      client_message.CastAbility(message: CastAbility(
        client_cast_id: 0x80002803,
        bag_index: 2,
        target_unit_id: 0x12345,
        press: 1,
      )),
    ),
    #(
      0x0097,
      client_message.CastActivate(message: CastActivate(
        client_cast_id: 0x80002804,
        target_unit_id: 0x12345,
      )),
    ),
    #(
      0x0098,
      client_message.CastBindPoint(message: CastBindPoint(
        client_cast_id: 0x80002806,
        target_unit_id: 0x12345,
      )),
    ),
    #(
      0x0831,
      client_message.StuckRecall(message: StuckRecall(
        action: RecallDeath,
        client_cast_id: 0x80002807,
      )),
    ),
    #(
      0x0141,
      client_message.RapidTransportRequest(message: RapidTransportRequest(
        taxi_node_id: 195,
        client_cast_id: 0x80002809,
      )),
    ),
    #(
      0x0852,
      client_message.TradeskillCraft(message: TradeskillCraft(
        client_cast_id: 0x80002808,
        station_unit_id: 0x12346,
        schematic_id: 1243,
        count: 1,
      )),
    ),
    #(
      0x0851,
      client_message.TradeskillGridCraft(message: TradeskillGridCraft(
        client_cast_id: 0,
        station_unit_id: 0x12346,
        schematic_id: 272,
        count: 1,
        catalyst_item2_id: 0,
      )),
    ),
    #(
      0x084A,
      client_message.TradeskillAdditiveAdd(message: TradeskillAdditiveAdd(
        station_unit_id: 0x12346,
        additive_item2_id: 18_022,
        catalyst_item2_id: 0,
      )),
    ),
    #(
      0x0850,
      client_message.TradeskillGridFinish(message: TradeskillGridFinish(
        client_cast_id: 0x8000280A,
        station_unit_id: 0x12346,
        schematic_id: 272,
      )),
    ),
    #(
      0x084F,
      client_message.TradeskillCircuitFinish(
        message: TradeskillCircuitFinish(
          client_cast_id: 0x8000280B,
          station_unit_id: 0x12346,
          schematic_id: 5617,
          property_word: 0x0100000000002321,
          core_item2_id: 84_107,
          split_step: 1,
          charges: [1, 0xFFFFFFFF, 0, 0, 0],
        ),
      ),
    ),
    #(
      0x084D,
      client_message.TradeskillCraftAbandon(message: TradeskillCraftAbandon),
    ),
    #(
      0x009B,
      client_message.CastAbilityAtPoint(message: CastAbilityAtPoint(
        client_cast_id: 0x80002803,
        bag_index: 2,
        x: 0x3FC00000,
        y: 0xC0100000,
        z: 0x40400000,
      )),
    ),
    #(
      0x0096,
      client_message.CastBarShortcut(message: CastBarShortcut(
        client_cast_id: 0x80002804,
        slot: 3,
        bar: 1,
        target_unit_id: 0,
        x: 0x3FC00000,
        y: 0xC0100000,
        z: 0x40400000,
      )),
    ),
    #(
      0x0073,
      client_message.PetCommandPressed(message: PetCommandPressed(
        bar: 1,
        slot: 2,
      )),
    ),
    #(
      0x068A,
      client_message.PetButtonPressed(message: PetButtonPressed(bar: 2, slot: 0)),
    ),
    #(
      0x068E,
      client_message.PetStanceChosen(message: PetStanceChosen(
        unit_id: 0x40000400,
        stance: 16,
      )),
    ),
    #(0x01AF, client_message.LeaveRideRequest(message: LeaveRideRequest)),
    #(0x00EC, client_message.DuelRequest(message: DuelRequest)),
    #(0x00E9, client_message.DuelDecline(message: DuelDecline)),
    #(0x00E8, client_message.DuelAccept(message: DuelAccept)),
    #(0x00EA, client_message.DuelForfeit(message: DuelForfeit)),
    #(
      0x082F,
      client_message.VanityPetRequest(message: VanityPetRequest(
        spell4_base_id: 54_313,
      )),
    ),
    #(
      0x009D,
      client_message.CastObjectiveAbility(message: CastObjectiveAbility(
        client_cast_id: 0x80002805,
        spell4_id: 40_471,
        target_unit_id: 0,
        position_x: 0x41200000,
        position_y: 0xC0200000,
        position_z: 0,
      )),
    ),
    #(
      0x00B3,
      client_message.ClientActivateUnit(message: ClientActivateUnit(
        unit_id: 0x12345,
      )),
    ),
    #(
      0x0185,
      client_message.ClientSetTarget(message: ClientSetTarget(unit_id: 0x12345)),
    ),
    #(
      0x00E3,
      client_message.ClientDefaultAttack(message: ClientDefaultAttack(
        button_pressed: 1,
      )),
    ),
    #(
      0x0481,
      client_message.GuildRegister(message: GuildRegister(
        unit_id: 0x0A0B0C0D,
        guild_type: 2,
        name: "Moon",
        master_rank_name: "Boss",
        council_rank_name: "Mid",
        member_rank_name: "Low",
        standard: GuildStandard(
          background_icon: GuildStandardPart(
            part_id: 101,
            color_1: 1,
            color_2: 2,
            color_3: 3,
          ),
          foreground_icon: GuildStandardPart(
            part_id: 102,
            color_1: 4,
            color_2: 5,
            color_3: 6,
          ),
          scan_lines: GuildStandardPart(
            part_id: 103,
            color_1: 7,
            color_2: 8,
            color_3: 9,
          ),
        ),
        alternate_cost: 0,
      )),
    ),
    #(
      0x0490,
      client_message.GuildInviteResponse(message: GuildInviteResponse(
        accepted: 1,
      )),
    ),
    #(
      0x04B1,
      client_message.GuildOperationRequest(message: GuildOperationRequest(
        realm_id: 1,
        guild_id: 7,
        rank: 0,
        data: 0,
        name: "Ann",
        operation: guild_operation.Invite,
      )),
    ),
    #(
      0x04B2,
      client_message.GuildPerkActivate(message: GuildPerkActivate(
        realm_id: 1,
        guild_id: 7,
        rank: 0,
        data: 10,
        name: "",
        operation: guild_operation.ActivatePerk,
      )),
    ),
    #(
      0x04B3,
      client_message.GuildBankTabRequest(message: GuildBankTabRequest(
        realm_id: 1,
        guild_id: 7,
        rank: 0,
        data: 100,
        name: "Herbs",
        operation: guild_operation.RenameBankTab,
      )),
    ),
    #(
      0x0959,
      client_message.WhoRequest(
        message: WhoRequest(
          terms: [Race(WhoTermRace(race_id: 1))],
          group_values: [],
        ),
      ),
    ),
    #(
      0x01BA,
      client_message.ChatChannelJoinRequest(message: ChatChannelJoinRequest(
        channel_type: 18,
        name: "Prime",
        password: "",
        command_number: 3,
      )),
    ),
    #(
      0x01BE,
      client_message.ChatChannelLeaveRequest(message: ChatChannelLeaveRequest(
        channel_type: 18,
        channel_id: 77,
      )),
    ),
    #(
      0x01D2,
      client_message.ChatChannelListRequest(message: ChatChannelListRequest(
        channel_type: 18,
        channel_id: 77,
      )),
    ),
    #(
      0x01BD,
      client_message.ChatChannelKickRequest(message: ChatChannelKickRequest(
        channel_type: 18,
        channel_id: 77,
        character_name: "Bex Vane",
      )),
    ),
    #(
      0x01CD,
      client_message.ChatChannelModeratorRequest(
        message: ChatChannelModeratorRequest(
          channel_type: 18,
          channel_id: 77,
          character_name: "Bex Vane",
          moderator: 1,
        ),
      ),
    ),
    #(
      0x01CE,
      client_message.ChatChannelMuteRequest(message: ChatChannelMuteRequest(
        channel_type: 18,
        channel_id: 77,
        character_name: "Bex Vane",
        muted: 1,
      )),
    ),
    #(
      0x01CF,
      client_message.ChatChannelOwnerRequest(message: ChatChannelOwnerRequest(
        channel_type: 18,
        channel_id: 77,
        character_name: "Bex Vane",
      )),
    ),
    #(
      0x01D0,
      client_message.ChatChannelPasswordRequest(
        message: ChatChannelPasswordRequest(
          channel_type: 18,
          channel_id: 77,
          password: "seven",
        ),
      ),
    ),
    #(
      0x04DB,
      client_message.AbilityHold(message: AbilityHold(
        bag_index: 2,
        target_unit_id: 0x12345,
        held: 1,
      )),
    ),
    #(
      0x00B1,
      client_message.ActionSetSave(
        message: ActionSetSave(
          spell4_base_ids: [27_638, 20_684, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
          action_set_index: 1,
          tier_changes: [ActionSetTierChange(spell4_base_id: 20_684, tier: 2)],
          amp_ids: [101],
        ),
      ),
    ),
    #(
      0x016F,
      client_message.InnateIndexChosen(message: InnateIndexChosen(
        innate_index: 2,
      )),
    ),
    #(
      0x0182,
      client_message.ItemMove(message: ItemMove(
        from: ItemPlace(location: 1, bag_index: 3),
        to: ItemPlace(location: 0, bag_index: 7),
      )),
    ),
    #(
      0x00B6,
      client_message.BagItemToBank(message: BagItemToBank(
        item_guid: 0x1_0000_0002,
        into_bank: 1,
      )),
    ),
    #(
      0x017D,
      client_message.ItemSplit(message: ItemSplit(
        item_guid: 0x1_0000_0002,
        to: ItemPlace(location: 1, bag_index: 5),
        count: 3,
      )),
    ),
    #(
      0x0943,
      client_message.ItemUse(message: ItemUse(
        client_cast_id: 7,
        item: ItemPlace(location: 1, bag_index: 4),
        target_unit_id: 0x2001,
        second_item: ItemPlace(location: 300, bag_index: 0xffffffff),
        position_x: 0x3f800000,
        position_y: 0,
        position_z: 0x40000000,
      )),
    ),
    #(
      0x0149,
      client_message.ItemDelete(
        message: ItemDelete(place: ItemPlace(location: 1, bag_index: 4)),
      ),
    ),
    #(
      0x012A,
      client_message.SupplySatchelMoveIn(message: SupplySatchelMoveIn(
        item_guid: 0x1_0000_0001,
        count: 40,
      )),
    ),
    #(
      0x0184,
      client_message.SupplySatchelMoveOut(message: SupplySatchelMoveOut(
        material_id: 11,
        count: 25,
        place: ItemPlace(location: 300, bag_index: 0xffffffff),
      )),
    ),
    #(
      0x015E,
      client_message.ItemSalvageRequest(message: ItemSalvageRequest(
        place: ItemPlace(location: 1, bag_index: 4),
        item_guid: 0x0102030405060708,
      )),
    ),
    #(
      0x0400,
      client_message.GenericUnlockRequest(
        message: GenericUnlockRequest(place: ItemPlace(
          location: 1,
          bag_index: 4,
        )),
      ),
    ),
    #(
      0x0801,
      client_message.CancelCast(message: CancelCast(
        cast_id: 0x80002804,
        reason: cast_result.SpellCancelled,
        cancelled: 1,
      )),
    ),
    #(
      0x0802,
      client_message.CancelBuff(message: CancelBuff(cast_id: 0x80002804)),
    ),
    #(
      0x0805,
      client_message.ClientSideInteractionResult(
        message: ClientSideInteractionResult(
          cast_id: 0x80002804,
          result: interaction_result.Succeeded,
          spell4_base_id_plus_one: 20_652,
        ),
      ),
    ),
    #(
      0x015A,
      client_message.ChooseResurrection(message: ChooseResurrection(
        unit_id: 0x1001,
        choice: 1,
        caster_unit_id: 0,
      )),
    ),
    #(
      0x023C,
      client_message.WatchdogReport(message: WatchdogReport(
        integrity_key: 0x0123_4567_89AB_CDEF,
        keyed_player_unit_checksum: 2,
        longest_clock_step_ms: 3,
        clock_fit_intercept: 0x3F80_0000,
        clock_fit_slope_ms: 0x4000_0000,
        clock_fit_residual: 0x4040_0000,
        keyed_movement_sum: 7,
      )),
    ),
    #(
      0x0240,
      client_message.FrameTimeReport(message: FrameTimeReport(
        window_mean_frame: 1,
        window_slowest_frame: 2,
        camera_x: 0x3F80_0000,
        camera_y: 0x4000_0000,
        camera_z: 0x4040_0000,
        field_6: 0x4080_0000,
        session_mean_frame: 7,
      )),
    ),
    #(
      0x023F,
      client_message.NetworkReport(message: NetworkReport(
        mean_round_trip_ms: 1,
        bytes_received_per_minute: 2,
        bytes_sent_per_minute: 3,
        known_unit_count: 4,
      )),
    ),
    #(
      0x023E,
      client_message.GraphicsReport(message: GraphicsReport(
        average_1: 0x3F80_0000,
        average_2: 0x4000_0000,
        average_3: 0x4040_0000,
        average_4: 0x4080_0000,
        raw_1: 0x40A0_0000,
        raw_2: 0x40C0_0000,
        raw_3: 0x40E0_0000,
        raw_4: 0x4100_0000,
      )),
    ),
    #(
      0x023D,
      client_message.StatisticEvent(
        message: StatisticEvent(
          category: 35,
          event_id: 512,
          character_id: 13,
          zero_value_2: 0,
          event_value_3: 90_720,
          event_value_4: 0,
          event_value_5: 0,
          zero_value_6: 0,
          event_text: [
            0x52, 0x65, 0x73, 0x75, 0x72, 0x72, 0x65, 0x63, 0x74, 0x44, 0x69,
            0x61, 0x6C, 0x6F, 0x67,
          ],
        ),
      ),
    ),
    #(0x0241, client_message.PreGameActivity(message: PreGameActivity)),
    #(
      0x012B,
      client_message.ClientOption(message: ClientOption(
        option_type: 1,
        value: 1,
      )),
    ),
    #(
      0x0180,
      client_message.ScanbotRequest(message: ScanbotRequest(
        profile: 0x1234,
        from_command: 1,
      )),
    ),
    #(0x03ED, client_message.OwnAuctionsRequest(message: OwnAuctionsRequest)),
    #(
      0x03EC,
      client_message.OwnCommodityOrdersRequest(
        message: OwnCommodityOrdersRequest,
      ),
    ),
    #(
      0x0269,
      client_message.CreddExchangeRequest(message: CreddExchangeRequest),
    ),
    #(0x018F, client_message.TradeCancel(message: TradeCancel)),
    #(
      0x018D,
      client_message.TradeItemAdd(message: TradeItemAdd(
        item_guid: 0x0102_0304_0506,
      )),
    ),
    #(0x0190, client_message.TradeCommit(message: TradeCommit)),
    #(
      0x0194,
      client_message.TradeItemRemove(message: TradeItemRemove(
        item_guid: 0x0102_0304_0506,
      )),
    ),
    #(
      0x0197,
      client_message.TradeMoneySet(message: TradeMoneySet(
        amount: 0x0102_0304_0506,
      )),
    ),
    #(0x018C, client_message.TradeAccept(message: TradeAccept)),
    #(0x0191, client_message.TradeDecline(message: TradeDecline)),
    #(
      0x0192,
      client_message.TradeInvite(message: TradeInvite(
        partner_unit_id: 0x0102_0304,
      )),
    ),
    #(
      0x0570,
      client_message.InputKeySetRequest(message: InputKeySetRequest(
        key_set_id: 0x0123_4567_89AB,
      )),
    ),
    #(
      0x056F,
      client_message.InputKeySet(message: InputKeySet(
        bindings: [
          KeyBinding(
            action_id: 12,
            device_1: 1,
            device_2: 2,
            device_3: 0,
            code_1: 0x41,
            code_2: 0x0100_0005,
            code_3: 0,
            modifier_1: 4,
            modifier_2: 0,
            modifier_3: 0,
            unread_10: 0,
            unread_11: 0,
            unread_12: 0,
          ),
        ],
        key_set_id: 0,
      )),
    ),
    #(
      0x0571,
      client_message.InputKeySetSelect(message: InputKeySetSelect(kind: 4)),
    ),
    #(
      0x07EA,
      client_message.InteractionRequest(message: InteractionRequest(
        unit_id: 0x0001_2345,
        kind: 37,
      )),
    ),
    #(
      0x0356,
      client_message.DialogResponsesShown(message: DialogResponsesShown),
    ),
    #(
      0x035A,
      client_message.QuestAbandon(message: QuestAbandon(quest_id: 1872)),
    ),
    #(
      0x035B,
      client_message.QuestAccept(message: QuestAccept(
        item: ItemPlace(location: 300, bag_index: 0xFFFF_FFFF),
        quest_id: 1872,
      )),
    ),
    #(
      0x035D,
      client_message.QuestTurnIn(message: QuestTurnIn(
        quest_id: 10_518,
        reward_id: 0,
        by_communicator: 0,
      )),
    ),
    #(
      0x035E,
      client_message.QuestIgnore(message: QuestIgnore(
        quest_id: 1872,
        ignored: 1,
      )),
    ),
    #(
      0x0360,
      client_message.QuestMention(message: QuestMention(
        quest_id: 1872,
        mentioned: 1,
      )),
    ),
    #(
      0x0364,
      client_message.QuestTrack(message: QuestTrack(quest_id: 1872, tracked: 1)),
    ),
    #(0x0365, client_message.QuestRetry(message: QuestRetry(quest_id: 2417))),
  ]
}
