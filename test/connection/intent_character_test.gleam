//// The character's intents (`genesis_prime/character/intent/character`): the body of
//// each message the character takes decodes to its intent, and the same body cut
//// one byte short is refused under that message's own id. Expected values come
//// from these places.
//// - Each body is the message written by its own schema module (the layouts of
////   the client's readers, which `wire_client_message_test` reads against the
////   bytes the client sent in the recordings and `bit_stream_test` round-trips),
////   and the expected intent holds the record that was written.
//// - The bodies of the seven group requests, the widths of the client's writers in order
////   (`opcode.0x416`, `opcode.0x422`, `opcode.0x41a`, `opcode.0x42b`, `opcode.0x428`,
////   `opcode.0x446`, `opcode.0x453`), as `game_connection_group_test` builds them.
//// - The reader of the client stops with 0x80070026 when a body ends inside a
////   field (`character_message_vector_test`), so a body cut short is refused,
////   except where the body is empty (a row says so).
//// - The routing table (`genesis_prime/link/routing`) is the second source of
////   the rows: the character's ids in it are exactly the rows here.

import connection/intent_support
import genesis_prime/character/chat/chat
import genesis_prime/character/friendship/friendship
import genesis_prime/character/group/group
import genesis_prime/character/intent/character
import genesis_prime/character/interaction
import genesis_prime/character/item/inventory
import genesis_prime/character/item/satchel_move
import genesis_prime/character/keys/keys
import genesis_prime/character/mail/mail
import genesis_prime/character/quest/quest
import genesis_prime/character/support/report
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/connection/intent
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
import genesis_prime/data/message/chair_sit_request.{ChairSitRequest}
import genesis_prime/data/message/challenge_choice.{ChallengeChoice}
import genesis_prime/data/message/character_info_request.{CharacterInfoRequest}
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
import genesis_prime/data/message/client_message
import genesis_prime/data/message/client_request
import genesis_prime/data/message/conversion_asked
import genesis_prime/data/message/daily_login_rewards_request.{
  DailyLoginRewardsRequest,
}
import genesis_prime/data/message/dialog_responses_shown.{DialogResponsesShown}
import genesis_prime/data/message/emote_request.{EmoteRequest}
import genesis_prime/data/message/flight_purchase_request.{FlightPurchaseRequest}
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
import genesis_prime/data/message/generic_unlock_request.{GenericUnlockRequest}
import genesis_prime/data/message/group_invite.{GroupInvite}
import genesis_prime/data/message/group_invite_response.{GroupInviteResponse}
import genesis_prime/data/message/group_kick.{GroupKick}
import genesis_prime/data/message/group_leave.{GroupLeave}
import genesis_prime/data/message/group_promote.{GroupPromote}
import genesis_prime/data/message/group_request_answer.{GroupRequestAnswer}
import genesis_prime/data/message/group_request_join.{GroupRequestJoin}
import genesis_prime/data/message/guild_bank_asked
import genesis_prime/data/message/guild_bank_bag_move.{GuildBankBagMove}
import genesis_prime/data/message/guild_bank_item_move.{GuildBankItemMove}
import genesis_prime/data/message/guild_bank_tab_open.{GuildBankTabOpen}
import genesis_prime/data/message/guild_bank_tab_request.{GuildBankTabRequest}
import genesis_prime/data/message/guild_invite_response.{GuildInviteResponse}
import genesis_prime/data/message/guild_operation.{
  ActivatePerk, Leave, RenameBankTab,
}
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_perk_activate.{GuildPerkActivate}
import genesis_prime/data/message/guild_register.{GuildRegister}
import genesis_prime/data/message/guild_standard.{GuildStandard}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/data/message/input_key_set.{InputKeySet}
import genesis_prime/data/message/input_key_set_request.{InputKeySetRequest}
import genesis_prime/data/message/input_key_set_select.{InputKeySetSelect}
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/item_delete.{ItemDelete}
import genesis_prime/data/message/item_move.{ItemMove}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_salvage_request.{ItemSalvageRequest}
import genesis_prime/data/message/item_split.{ItemSplit}
import genesis_prime/data/message/item_store_asked
import genesis_prime/data/message/loot_vacuum.{LootVacuum}
import genesis_prime/data/message/mail_delete.{MailDelete}
import genesis_prime/data/message/mail_open.{MailOpen}
import genesis_prime/data/message/mail_pay_cod.{MailPayCod}
import genesis_prime/data/message/mail_return.{MailReturn}
import genesis_prime/data/message/mail_send.{MailSend}
import genesis_prime/data/message/mail_take_all.{MailTakeAll}
import genesis_prime/data/message/mail_take_credits.{MailTakeCredits}
import genesis_prime/data/message/mail_take_item.{MailTakeItem}
import genesis_prime/data/message/path_change_request.{PathChangeRequest}
import genesis_prime/data/message/path_place_request.{PathPlaceRequest}
import genesis_prime/data/message/path_unlock_request.{PathUnlockRequest}
import genesis_prime/data/message/player_report.{PlayerReport}
import genesis_prime/data/message/quest_abandon.{QuestAbandon}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/message/quest_ignore.{QuestIgnore}
import genesis_prime/data/message/quest_mention.{QuestMention}
import genesis_prime/data/message/quest_retry.{QuestRetry}
import genesis_prime/data/message/quest_track.{QuestTrack}
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn}
import genesis_prime/data/message/random_roll_request.{RandomRollRequest}
import genesis_prime/data/message/resource_convert.{ResourceConvert}
import genesis_prime/data/message/reward_rotation_request.{RewardRotationRequest}
import genesis_prime/data/message/reward_track_claim_request.{
  RewardTrackClaimRequest,
}
import genesis_prime/data/message/send_chat_line.{SendChatLine}
import genesis_prime/data/message/send_whisper.{SendWhisper}
import genesis_prime/data/message/store_history_request.{StoreHistoryRequest}
import genesis_prime/data/message/suggestion.{Suggestion}
import genesis_prime/data/message/supply_satchel_move_in.{SupplySatchelMoveIn}
import genesis_prime/data/message/supply_satchel_move_out.{SupplySatchelMoveOut}
import genesis_prime/data/message/take_loot.{TakeLoot}
import genesis_prime/data/message/title_show_request.{TitleShowRequest}
import genesis_prime/data/message/trade_accept.{TradeAccept}
import genesis_prime/data/message/trade_asked as asked
import genesis_prime/data/message/trade_cancel.{TradeCancel}
import genesis_prime/data/message/trade_commit.{TradeCommit}
import genesis_prime/data/message/trade_decline.{TradeDecline}
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/message/trade_item_remove.{TradeItemRemove}
import genesis_prime/data/message/trade_money_set.{TradeMoneySet}
import genesis_prime/data/message/tradeskill_additive_add.{TradeskillAdditiveAdd}
import genesis_prime/data/message/tradeskill_craft_abandon.{
  TradeskillCraftAbandon,
}
import genesis_prime/data/message/tradeskill_grid_craft.{TradeskillGridCraft}
import genesis_prime/data/message/tradeskill_learn.{TradeskillLearn}
import genesis_prime/data/message/tradeskill_talent_pick.{TradeskillTalentPick}
import genesis_prime/data/message/tradeskill_talent_reset.{TradeskillTalentReset}
import genesis_prime/data/message/vendor_buyback.{VendorBuyback}
import genesis_prime/data/message/vendor_purchase.{VendorPurchase}
import genesis_prime/data/message/vendor_sale.{VendorSale} as vendor_sale_message
import genesis_prime/data/message/vendor_sell_junk.{VendorSellJunk}
import genesis_prime/data/message/who_request.{WhoRequest}
import genesis_prime/data/message/who_term.{Race}
import genesis_prime/data/message/who_term_race.{WhoTermRace}
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/link/intent/reader
import genesis_prime/link/routing.{AtWorld, InsideWorldMessage}
import genesis_prime/platform/channels/channel_rule
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import support/channels_rule_support
import support/message_support
import support/routed_message
import tools/owned_test

/// What the body cut one byte short gives.
type Cut {
  /// The client's reader refuses it, under the row's own id.
  Refused
  /// The body is empty, so there is no byte to cut.
  NothingToCut
}

type Row {
  Row(
    message_id: Int,
    body: BitArray,
    intent: character.Intent,
    cut: Cut,
    why: String,
  )
}

fn rows() -> List(Row) {
  let grid_start =
    TradeskillGridCraft(
      client_cast_id: 0,
      station_unit_id: 0x12346,
      schematic_id: 272,
      count: 1,
      catalyst_item2_id: 0,
    )
  let additive =
    TradeskillAdditiveAdd(
      station_unit_id: 0x12346,
      additive_item2_id: 131_073,
      catalyst_item2_id: 0,
    )
  let place = ItemPlace(location: 1, bag_index: 4)
  let other = ItemPlace(location: 1, bag_index: 9)
  let line =
    SendChatLine(
      channel_type: 1,
      channel_id: 0,
      text: [72, 105],
      formats: [],
      chat_message_id: 3,
    )
  let whisper =
    SendWhisper(
      target_name: [65, 98],
      target_realm_name: [],
      text: [72, 105],
      formats: [],
      chat_message_id: 4,
      account: 0,
    )
  let save =
    ActionSetSave(
      spell4_base_ids: [1, 2],
      action_set_index: 0,
      tier_changes: [ActionSetTierChange(spell4_base_id: 1, tier: 2)],
      amp_ids: [5],
    )
  let asked = CharacterInfoRequest(kind: 3, realm: 1, character_id: 77)
  let bug =
    BugReport(
      subcategory_id: 7,
      unit_id: 0,
      quest_id: 88,
      description: "The door",
    )
  let suggestion = Suggestion(text: "Benches")
  let player_report =
    PlayerReport(
      realm_id: 1,
      character_id: 4242,
      reason: 1,
      source: 4,
      text: "Selling gold",
      context_id: 0,
      days_from_now: 0,
      ignore_permanently: 1,
    )
  let send =
    MailSend(
      recipient_name: "zed qu",
      recipient_realm_name: "",
      subject: "Hello",
      body: "Welcome",
      gift_amount: 0,
      cash_on_delivery_amount: 0,
      delivery_speed: 0,
      mailbox_unit_id: 0,
      item_ids: <<0:size(640)>>,
    )
  let add =
    FriendshipAddRequest(
      target_name: "Ab Cd",
      realm_name: "",
      friendship_type: 1,
      note: "hi",
    )
  let remove_by_identity =
    FriendshipRemoveByIdentity(
      realm_id: 1,
      character_id: 1234,
      friendship_type: 3,
    )
  let remove_by_name =
    FriendshipRemoveByName(name: "Ab Cd", realm_name: "", friendship_type: 1)
  let answer =
    FriendshipInviteResponse(
      invite_id: 77,
      response: friendship_invite_answer.Decline,
    )
  let seen = FriendshipInvitesSeen(invite_ids: [77, 78])
  let note = FriendshipSetNote(realm_id: 1, character_id: 1234, note: "hi")
  let add_by_identity =
    FriendshipAddByIdentity(
      realm_id: 1,
      character_id: 1234,
      friendship_type: 1,
      note: "hi",
    )
  let unlock = PathUnlockRequest(path: 2)
  let change = PathChangeRequest(path: 3, pays_to_skip_cooldown: 1)
  let take = TakeLoot(owner_unit_id: 7, loot_id: 0xC000_0001, one_item: 0)
  let rotation = RewardRotationRequest(content_type: 2)
  let claim = RewardTrackClaimRequest(reward_id: 69, choice_index: 1)
  let roll =
    RandomRollRequest(realm: 0, character_id: 0, min: 1, max: 100, result: 0)
  let flight = FlightPurchaseRequest(route_ids: [3, 4])
  let sit = ChairSitRequest(chair_unit_id: 7, always_zero: 0)
  let reset = AmpResetRequest(action_set_index: 0, reset_type: 2, id: 220)
  let switch = ActionSetSwitchRequest(action_set_index: 1)
  let stand =
    EmoteRequest(
      emote_id: 0,
      seed: 0,
      target_unit_id: 0,
      has_target: 0,
      silent: 0,
    )
  let part = GuildStandardPart(part_id: 0, color_1: 0, color_2: 0, color_3: 0)
  let register =
    GuildRegister(
      unit_id: 40,
      guild_type: 1,
      name: "Moon",
      master_rank_name: "Boss",
      council_rank_name: "Mid",
      member_rank_name: "Low",
      standard: GuildStandard(
        background_icon: part,
        foreground_icon: part,
        scan_lines: part,
      ),
      alternate_cost: 0,
    )
  let accept = GuildInviteResponse(accepted: 1)
  let leave =
    GuildOperationRequest(
      realm_id: 1,
      guild_id: 7,
      rank: 0,
      data: 0,
      name: "Jo",
      operation: Leave,
    )
  let activation =
    GuildPerkActivate(
      realm_id: 1,
      guild_id: 7,
      rank: 0,
      data: 10,
      name: "",
      operation: ActivatePerk,
    )
  let opening = GuildBankTabOpen(realm_id: 1, guild_id: 7, location: 100)
  let within =
    GuildBankItemMove(
      realm_id: 1,
      guild_id: 7,
      item_guid: 500,
      destination_item_guid: 0,
      source: ItemPlace(location: 100, bag_index: 0),
      destination: ItemPlace(location: 101, bag_index: 127),
      count: 0,
    )
  let banked =
    GuildBankBagMove(
      realm_id: 1,
      guild_id: 7,
      bank_item_guid: 0,
      bag_item_guid: 501,
      item_id: 0,
      destination: ItemPlace(location: 100, bag_index: 0),
      source: ItemPlace(location: 1, bag_index: 15),
      any_free_slot: 0,
      count: 0,
    )
  let naming =
    GuildBankTabRequest(
      realm_id: 1,
      guild_id: 7,
      rank: 0,
      data: 100,
      name: "Herbs",
      operation: RenameBankTab,
    )
  [
    Row(
      0x00FF,
      bit_stream.must(flight, flight_purchase_request.encode),
      character.FlightPurchase(request: flight),
      Refused,
      "0x00FF, the flight purchase of routes 3 and 4 as the client's writer packs them",
    ),
    Row(
      0x014F,
      bit_stream.must(take, take_loot.encode),
      character.LootTake(take:),
      Refused,
      "0x014F, the take of one held loot",
    ),
    Row(
      0x01AD,
      bit_stream.must(LootVacuum, loot_vacuum.encode),
      character.LootVacuum,
      NothingToCut,
      "0x01AD, the vacuum of the loot in range",
    ),
    Row(
      0x01C3,
      bit_stream.must(line, send_chat_line.encode),
      character.Chat(chat.LineAsked(line:)),
      Refused,
      "0x01C3, a line on a channel",
    ),
    Row(
      0x01D4,
      bit_stream.must(whisper, send_whisper.encode),
      character.Chat(chat.WhisperAsked(whisper:)),
      Refused,
      "0x01D4, a whisper by name",
    ),
    Row(
      0x00B1,
      bit_stream.must(save, action_set_save.encode),
      character.ActionSetSaved(save),
      Refused,
      "0x00B1, the ability builder's save",
    ),
    Row(
      0x07EA,
      bit_stream.must(
        InteractionRequest(unit_id: 77, kind: 2),
        interaction_request.encode,
      ),
      character.Interaction(
        interaction.RequestAsked(InteractionRequest(unit_id: 77, kind: 2)),
      ),
      Refused,
      "0x07EA, a request to talk to unit 77",
    ),
    Row(
      0x0356,
      bit_stream.must(DialogResponsesShown, dialog_responses_shown.encode),
      character.Interaction(interaction.ResponsesShownAsked(
        DialogResponsesShown,
      )),
      NothingToCut,
      "0x0356 carries nothing: the body is empty",
    ),
    Row(
      0x035B,
      bit_stream.must(
        QuestAccept(item: place, quest_id: 1234),
        quest_accept.encode,
      ),
      character.Quest(
        quest.AcceptAsked(QuestAccept(item: place, quest_id: 1234)),
      ),
      Refused,
      "0x035B, accept quest 1234",
    ),
    Row(
      0x0365,
      bit_stream.must(QuestRetry(quest_id: 1234), quest_retry.encode),
      character.Quest(quest.RetryAsked(QuestRetry(quest_id: 1234))),
      Refused,
      "0x0365, retry quest 1234",
    ),
    Row(
      0x035A,
      bit_stream.must(QuestAbandon(quest_id: 1234), quest_abandon.encode),
      character.Quest(quest.AbandonAsked(QuestAbandon(quest_id: 1234))),
      Refused,
      "0x035A, abandon quest 1234",
    ),
    Row(
      0x0360,
      bit_stream.must(
        QuestMention(quest_id: 1234, mentioned: 1),
        quest_mention.encode,
      ),
      character.Quest(
        quest.MentionAsked(QuestMention(quest_id: 1234, mentioned: 1)),
      ),
      Refused,
      "0x0360, mention quest 1234",
    ),
    Row(
      0x0364,
      bit_stream.must(
        QuestTrack(quest_id: 1234, tracked: 1),
        quest_track.encode,
      ),
      character.Quest(quest.TrackAsked(QuestTrack(quest_id: 1234, tracked: 1))),
      Refused,
      "0x0364, track quest 1234",
    ),
    Row(
      0x035E,
      bit_stream.must(
        QuestIgnore(quest_id: 1234, ignored: 1),
        quest_ignore.encode,
      ),
      character.Quest(
        quest.IgnoreAsked(QuestIgnore(quest_id: 1234, ignored: 1)),
      ),
      Refused,
      "0x035E, ignore quest 1234",
    ),
    Row(
      0x035D,
      bit_stream.must(
        QuestTurnIn(quest_id: 1234, reward_id: 2, by_communicator: 0),
        quest_turn_in.encode,
      ),
      character.QuestTurnedIn(QuestTurnIn(
        quest_id: 1234,
        reward_id: 2,
        by_communicator: 0,
      )),
      Refused,
      "0x035D, turn in quest 1234",
    ),
    Row(
      0x0182,
      bit_stream.must(ItemMove(from: place, to: other), item_move.encode),
      character.Inventory(
        inventory.MoveRequested(ItemMove(from: place, to: other)),
      ),
      Refused,
      "0x0182, move an item",
    ),
    Row(
      0x00B6,
      bit_stream.must(
        BagItemToBank(item_guid: 99, into_bank: 1),
        bag_item_to_bank.encode,
      ),
      character.Inventory(
        inventory.BankMoveRequested(BagItemToBank(item_guid: 99, into_bank: 1)),
      ),
      Refused,
      "0x00B6, move a held item into the open bank",
    ),
    Row(
      0x017D,
      bit_stream.must(
        ItemSplit(item_guid: 99, to: other, count: 2),
        item_split.encode,
      ),
      character.Inventory(
        inventory.SplitRequested(ItemSplit(item_guid: 99, to: other, count: 2)),
      ),
      Refused,
      "0x017D, split a stack",
    ),
    Row(
      0x0149,
      bit_stream.must(ItemDelete(place:), item_delete.encode),
      character.Inventory(inventory.DeleteRequested(ItemDelete(place:))),
      Refused,
      "0x0149, destroy an item",
    ),
    Row(
      0x012A,
      bit_stream.must(
        SupplySatchelMoveIn(item_guid: 99, count: 7),
        supply_satchel_move_in.encode,
      ),
      character.SatchelMove(
        satchel_move.MoveInAsked(request: SupplySatchelMoveIn(
          item_guid: 99,
          count: 7,
        )),
      ),
      Refused,
      "0x012A, move material into the supply satchel",
    ),
    Row(
      0x0184,
      bit_stream.must(
        SupplySatchelMoveOut(material_id: 11, count: 7, place: other),
        supply_satchel_move_out.encode,
      ),
      character.SatchelMove(
        satchel_move.MoveOutAsked(request: SupplySatchelMoveOut(
          material_id: 11,
          count: 7,
          place: other,
        )),
      ),
      Refused,
      "0x0184, move material out of the supply satchel",
    ),
    Row(
      0x00BE,
      bit_stream.must(
        VendorPurchase(unique_id: 6, quantity: 3),
        vendor_purchase.encode,
      ),
      character.Purchase(VendorPurchase(unique_id: 6, quantity: 3)),
      Refused,
      "0x00BE, buy from the open vendor",
    ),
    Row(
      0x00BB,
      bit_stream.must(VendorBuyback(buyback_id: 8), vendor_buyback.encode),
      character.BuyBack(VendorBuyback(buyback_id: 8)),
      Refused,
      "0x00BB, buy back",
    ),
    Row(
      0x0166,
      bit_stream.must(
        VendorSale(place:, quantity: 2),
        vendor_sale_message.encode,
      ),
      character.Sale(vendor_sale.StackAsked(VendorSale(place:, quantity: 2))),
      Refused,
      "0x0166, sell a stack",
    ),
    Row(
      0x00C5,
      bit_stream.must(
        ChallengeChoice(challenge_id: 220, choice: 1),
        challenge_choice.encode,
      ),
      character.ChallengeChoice(challenge_id: 220, choice: 1),
      NothingToCut,
      "0x00C5, the choice to start a challenge: id 14 bits, choice 5 bits, value 32 bits that is 0",
    ),
    Row(
      0x078F,
      bit_stream.must(
        DailyLoginRewardsRequest,
        daily_login_rewards_request.encode,
      ),
      character.DailyLogin,
      NothingToCut,
      "0x078F, the claim of the daily login rewards: the body is empty",
    ),
    Row(
      0x078E,
      bit_stream.must(TitleShowRequest(title_id: 3), title_show_request.encode),
      character.TitleShowRequest(title_id: 3),
      Refused,
      "0x078E, the request to show title 3",
    ),
    Row(
      0x0167,
      bit_stream.must(VendorSellJunk, vendor_sell_junk.encode),
      character.Sale(vendor_sale.JunkAsked(VendorSellJunk)),
      NothingToCut,
      "0x0167, sell junk: the body is empty",
    ),
    Row(
      0x084E,
      bit_stream.must(
        TradeskillTalentPick(tradeskill_id: 1, tier_index: 2, bonus_id: 303),
        tradeskill_talent_pick.encode,
      ),
      character.Talent(character.TalentPick(
        tradeskill_id: TradeskillId(1),
        tier_index: 2,
        bonus_id: 303,
      )),
      Refused,
      "0x084E, pick a talent of tradeskill 1",
    ),
    Row(
      0x0858,
      bit_stream.must(
        TradeskillTalentReset(tradeskill_id: 1),
        tradeskill_talent_reset.encode,
      ),
      character.Talent(character.TalentReset(tradeskill_id: TradeskillId(1))),
      Refused,
      "0x0858, reset the talents of tradeskill 1",
    ),
    Row(
      0x0857,
      bit_stream.must(
        TradeskillLearn(learn_id: 13, replaced_id: 12),
        tradeskill_learn.encode,
      ),
      character.TradeskillLearn(
        learn: TradeskillId(13),
        replaced: Some(TradeskillId(12)),
      ),
      Refused,
      "0x0857, learn tradeskill 13 and drop 12",
    ),
    Row(
      0x0851,
      bit_stream.must(grid_start, tradeskill_grid_craft.encode),
      character.GridCraft(asked: grid_craft.Starts(press: grid_start)),
      Refused,
      "0x0851, the start of a grid craft at a station",
    ),
    Row(
      0x084A,
      bit_stream.must(additive, tradeskill_additive_add.encode),
      character.GridCraft(asked: grid_craft.Adds(press: additive)),
      Refused,
      "0x084A, an additive to the grid craft held",
    ),
    Row(
      0x084D,
      bit_stream.must(TradeskillCraftAbandon, tradeskill_craft_abandon.encode),
      character.GridCraft(asked: grid_craft.Abandons),
      NothingToCut,
      "0x084D, the abandon of the grid craft held: the body is empty",
    ),
    Row(
      0x0597,
      bit_stream.must(asked, character_info_request.encode),
      character.Info(asked:),
      Refused,
      "0x0597, a request for the info of character 77 of realm 1",
    ),
    Row(
      0x0168,
      bit_stream.must(send, mail_send.encode),
      character.Mail(asked: mail.Sends(message: send)),
      Refused,
      "0x0168, a plain mail to zed qu",
    ),
    Row(
      0x0122,
      bit_stream.must(MailOpen(mail_ids: [7, 9]), mail_open.encode),
      character.Mail(asked: mail.Opens(message: MailOpen(mail_ids: [7, 9]))),
      Refused,
      "0x0122, the open of mails 7 and 9",
    ),
    Row(
      0x011E,
      bit_stream.must(MailDelete(mail_ids: [7]), mail_delete.encode),
      character.Mail(asked: mail.Deletes(message: MailDelete(mail_ids: [7]))),
      Refused,
      "0x011E, the delete of mail 7",
    ),
    Row(
      0x0126,
      bit_stream.must(
        MailTakeItem(mail_id: 7, position: 1, mailbox_unit_id: 9),
        mail_take_item.encode,
      ),
      character.Mail(
        asked: mail.TakesItem(message: MailTakeItem(
          mail_id: 7,
          position: 1,
          mailbox_unit_id: 9,
        )),
      ),
      Refused,
      "0x0126, the take of the item at position 1 of mail 7",
    ),
    Row(
      0x0127,
      bit_stream.must(
        MailTakeCredits(mail_id: 7, mailbox_unit_id: 9),
        mail_take_credits.encode,
      ),
      character.Mail(
        asked: mail.TakesCredits(message: MailTakeCredits(
          mail_id: 7,
          mailbox_unit_id: 9,
        )),
      ),
      Refused,
      "0x0127, the take of the credits of mail 7",
    ),
    Row(
      0x0123,
      bit_stream.must(
        MailPayCod(mail_id: 7, mailbox_unit_id: 9),
        mail_pay_cod.encode,
      ),
      character.Mail(
        asked: mail.Pays(message: MailPayCod(mail_id: 7, mailbox_unit_id: 9)),
      ),
      Refused,
      "0x0123, the payment on delivery of mail 7",
    ),
    Row(
      0x0124,
      bit_stream.must(MailReturn(mail_id: 7), mail_return.encode),
      character.Mail(asked: mail.Returns(message: MailReturn(mail_id: 7))),
      Refused,
      "0x0124, the return of mail 7",
    ),
    Row(
      0x0125,
      bit_stream.must(
        MailTakeAll(mail_ids: [7, 8], mailbox_unit_id: 9),
        mail_take_all.encode,
      ),
      character.Mail(
        asked: mail.TakesAll(message: MailTakeAll(
          mail_ids: [7, 8],
          mailbox_unit_id: 9,
        )),
      ),
      Refused,
      "0x0125, the take of everything from mails 7 and 8",
    ),
    Row(
      0x0830,
      bit_stream.must(bug, bug_report.encode),
      character.Report(asked: report.ReportsBug(message: bug)),
      Refused,
      "0x0830, a bug report of subcategory 7",
    ),
    Row(
      0x0833,
      bit_stream.must(suggestion, suggestion.encode),
      character.Report(asked: report.Suggests(message: suggestion)),
      Refused,
      "0x0833, a suggestion",
    ),
    Row(
      0x06C5,
      bit_stream.must(player_report, player_report.encode),
      character.Report(asked: report.ReportsPlayer(message: player_report)),
      Refused,
      "0x06C5, a report of a character for the reason 1 from the source 4",
    ),
    Row(
      0x0570,
      bit_stream.must(
        InputKeySetRequest(key_set_id: 0),
        input_key_set_request.encode,
      ),
      character.Keys(
        asked: keys.Requests(message: InputKeySetRequest(key_set_id: 0)),
      ),
      Refused,
      "0x0570, the request of the account's key set",
    ),
    Row(
      0x056F,
      bit_stream.must(
        InputKeySet(bindings: [], key_set_id: 0),
        input_key_set.encode,
      ),
      character.Keys(
        asked: keys.Saves(message: InputKeySet(bindings: [], key_set_id: 0)),
      ),
      Refused,
      "0x056F, the save of an empty account key set",
    ),
    Row(
      0x0571,
      bit_stream.must(InputKeySetSelect(kind: 4), input_key_set_select.encode),
      character.Keys(asked: keys.Selects(message: InputKeySetSelect(kind: 4))),
      Refused,
      "0x0571, the choice of the character's key set",
    ),
    Row(
      0x03B4,
      bit_stream.must(add, friendship_add_request.encode),
      character.Friendship(asked: friendship.AddByName(message: add)),
      Refused,
      "0x03B4, the add of the character Ab Cd to the ignore list with a note",
    ),
    Row(
      0x03C1,
      bit_stream.must(remove_by_identity, friendship_remove_by_identity.encode),
      character.Friendship(asked: friendship.RemoveByIdentity(
        message: remove_by_identity,
      )),
      Refused,
      "0x03C1, the removal of the entry of the type 3 about character 1234 of realm 1",
    ),
    Row(
      0x03C2,
      bit_stream.must(remove_by_name, friendship_remove_by_name.encode),
      character.Friendship(asked: friendship.RemoveByName(
        message: remove_by_name,
      )),
      Refused,
      "0x03C2, the removal of the entry of the type 1 about the character Ab Cd",
    ),
    Row(
      0x03BC,
      bit_stream.must(answer, friendship_invite_response.encode),
      character.Friendship(asked: friendship.AnswersInvite(message: answer)),
      Refused,
      "0x03BC, the decline of invite 77",
    ),
    Row(
      0x03BD,
      bit_stream.must(seen, friendship_invites_seen.encode),
      character.Friendship(asked: friendship.SeesInvites(message: seen)),
      Refused,
      "0x03BD, the invites 77 and 78 seen",
    ),
    Row(
      0x03C7,
      bit_stream.must(note, friendship_set_note.encode),
      character.Friendship(asked: friendship.SetsNote(message: note)),
      Refused,
      "0x03C7, the note hi on the entry about character 1234 of realm 1",
    ),
    Row(
      0x03B3,
      bit_stream.must(add_by_identity, friendship_add_by_identity.encode),
      character.Friendship(asked: friendship.AddsByIdentity(
        message: add_by_identity,
      )),
      Refused,
      "0x03B3, the add of character 1234 of realm 1 to the ignore list with a note",
    ),
    Row(
      0x015E,
      bit_stream.must(
        ItemSalvageRequest(place:, item_guid: 0x0102030405060708),
        item_salvage_request.encode,
      ),
      character.ItemSalvage(request: ItemSalvageRequest(
        place:,
        item_guid: 0x0102030405060708,
      )),
      Refused,
      "0x015E, the salvage request of the item at the first bag's fifth slot",
    ),
    Row(
      0x06BD,
      bit_stream.must(unlock, path_unlock_request.encode),
      character.PathUnlock(request: unlock),
      Refused,
      "0x06BD, the unlock of path 2",
    ),
    Row(
      0x00F3,
      <<0x45, 0x08, 0x82, 0x01, 0x81, 0x00>>,
      character.PathPlace(request: PathPlaceRequest(
        path_mission_id: 2117,
        node: 0x01020304,
      )),
      Refused,
      "0x00F3, the claim of a place, in the client's own writer's bytes (vector.opcode.0xf3.body)",
    ),
    Row(
      0x06B2,
      bit_stream.must(change, path_change_request.encode),
      character.PathChange(request: change),
      Refused,
      "0x06B2, the change to path 3 with the pay flag set",
    ),
    Row(
      0x07CC,
      bit_stream.must(rotation, reward_rotation_request.encode),
      character.RewardRotationAsked(content_type: 2),
      Refused,
      "0x07CC, the request for the rotation of content type 2",
    ),
    Row(
      0x07CE,
      bit_stream.must(claim, reward_track_claim_request.encode),
      character.RewardTrackClaim(reward_id: 69, choice_index: 1),
      Refused,
      "0x07CE, the claim of reward 69 with choice 1",
    ),
    Row(
      0x071B,
      bit_stream.must(roll, random_roll_request.encode),
      character.Roll(request: roll),
      Refused,
      "0x071B, the random roll of 1 to 100 as the client sends it, the identity and result zero",
    ),
    Row(
      0x014E,
      bit_stream.must(sit, chair_sit_request.encode),
      character.ChairSit(request: sit),
      Refused,
      "0x014E, the request to sit in the chair of unit 7",
    ),
    Row(
      0x0192,
      <<7:32-little>>,
      character.AfterUnit(
        client_request.Trade(
          asked: asked.TradeInvite(TradeInvite(partner_unit_id: 7)),
        ),
      ),
      Refused,
      "0x0192, the invite of the player at unit 7",
    ),
    Row(
      0x018C,
      <<>>,
      character.AfterUnit(
        client_request.Trade(asked: asked.TradeAccept(TradeAccept)),
      ),
      NothingToCut,
      "0x018C, the accept of the invite",
    ),
    Row(
      0x0191,
      <<>>,
      character.AfterUnit(
        client_request.Trade(asked: asked.TradeDecline(TradeDecline)),
      ),
      NothingToCut,
      "0x0191, the decline of the invite",
    ),
    Row(
      0x018F,
      <<>>,
      character.AfterUnit(
        client_request.Trade(asked: asked.TradeCancel(TradeCancel)),
      ),
      NothingToCut,
      "0x018F, the cancel of the trade",
    ),
    Row(
      0x018D,
      <<7:64-little>>,
      character.AfterUnit(
        client_request.Trade(
          asked: asked.TradeItemAdd(TradeItemAdd(item_guid: 7)),
        ),
      ),
      Refused,
      "0x018D, the offer of the item 7",
    ),
    Row(
      0x0190,
      <<>>,
      character.AfterUnit(
        client_request.Trade(asked: asked.TradeCommit(TradeCommit)),
      ),
      NothingToCut,
      "0x0190, the commit",
    ),
    Row(
      0x0194,
      <<7:64-little>>,
      character.AfterUnit(
        client_request.Trade(
          asked: asked.TradeItemRemove(TradeItemRemove(item_guid: 7)),
        ),
      ),
      Refused,
      "0x0194, the item 7 taken back",
    ),
    Row(
      0x0197,
      <<500:64-little>>,
      character.AfterUnit(
        client_request.Trade(
          asked: asked.TradeMoneySet(TradeMoneySet(amount: 500)),
        ),
      ),
      Refused,
      "0x0197, the offer of 500 credits",
    ),
    Row(
      0x0151,
      bit_stream.must(reset, amp_reset_request.encode),
      character.AmpReset(request: reset),
      Refused,
      "0x0151, the Single reset of AMP 220 in set 0 as the client's writer packs it",
    ),
    Row(
      0x0174,
      bit_stream.must(switch, action_set_switch_request.encode),
      character.ActionSetSwitched(request: switch),
      Refused,
      "0x0174, the switch to action set 1",
    ),
    Row(
      0x037E,
      bit_stream.must(stand, emote_request.encode),
      character.Emote(request: stand),
      Refused,
      "0x037E, the emote message with every field 0, which asks the stand-up",
    ),
    Row(
      0x0400,
      bit_stream.must(
        GenericUnlockRequest(place:),
        generic_unlock_request.encode,
      ),
      character.GenericUnlock(request: GenericUnlockRequest(place:)),
      Refused,
      "0x0400, the unlock request of the item at the first bag's fifth slot",
    ),
    Row(
      0x082E,
      <<>>,
      character.AfterUnit(
        client_request.ItemStore(asked: item_store_asked.StoreHistoryRequest(
          StoreHistoryRequest,
        )),
      ),
      NothingToCut,
      "0x082E, the read of the store's purchase history",
    ),
    Row(
      0x0839,
      bit_stream.must(
        AccountItemTakeRequest(entry_id: 41),
        account_item_take_request.encode,
      ),
      character.AccountItemTake(request: AccountItemTakeRequest(entry_id: 41)),
      Refused,
      "0x0839, the take of the account inventory entry 41",
    ),
    Row(
      0x0959,
      bit_stream.must(
        WhoRequest(terms: [Race(WhoTermRace(race_id: 1))], group_values: []),
        who_request.encode,
      ),
      character.Who(
        request: WhoRequest(
          terms: [Race(WhoTermRace(race_id: 1))],
          group_values: [],
        ),
      ),
      Refused,
      "0x0959, a who search for race 1",
    ),
    Row(
      0x0416,
      packed_text_pair("Zed Qu", "Aurin"),
      character.Group(
        group.Invites(GroupInvite(name: "Zed Qu", realm_name: "Aurin")),
      ),
      Refused,
      "the writer of opcode.0x416: a name and a realm name",
    ),
    Row(
      0x0422,
      packed_text_pair("Zed Qu", "Aurin"),
      character.Group(
        group.AsksToJoin(GroupRequestJoin(name: "Zed Qu", realm_name: "Aurin")),
      ),
      Refused,
      "the writer of opcode.0x422: a name and a realm name",
    ),
    Row(
      0x041A,
      message_support.packed([#(64, 0x1234), #(1, 1), #(32, 3)]),
      character.Group(
        group.AnswersInvite(GroupInviteResponse(
          invite_id: 0x1234,
          accepted: 1,
          roles: 3,
        )),
      ),
      Refused,
      "the writer of opcode.0x41a: an invite id, one bit and a 32-bit roles word",
    ),
    Row(
      0x042B,
      message_support.packed([#(64, 0xABCDEF), #(1, 1)]),
      character.Group(group.Leaves(GroupLeave(group_id: 0xABCDEF, disband: 1))),
      Refused,
      "the writer of opcode.0x42b: a group id and one bit",
    ),
    Row(
      0x0428,
      message_support.packed([#(64, 0xABCDEF), #(14, 7), #(64, 0x99)]),
      character.Group(
        group.Kicks(GroupKick(
          group_id: 0xABCDEF,
          realm_id: 7,
          character_id: 0x99,
        )),
      ),
      Refused,
      "the writer of opcode.0x428: a group id, a realm id and a character id",
    ),
    Row(
      0x0446,
      message_support.packed([#(64, 0xABCDEF), #(14, 7), #(64, 0x99)]),
      character.Group(
        group.Promotes(GroupPromote(
          group_id: 0xABCDEF,
          realm_id: 7,
          character_id: 0x99,
        )),
      ),
      Refused,
      "the writer of opcode.0x446: a group id, a realm id and a character id",
    ),
    Row(
      0x0453,
      message_support.packed(
        list.flatten([
          [#(64, 0x77), #(1, 1)],
          text_bits("Bo"),
          [#(1, 1)],
        ]),
      ),
      character.Group(
        group.AnswersRequest(GroupRequestAnswer(
          request_token: 0x77,
          accepted: 1,
          requester_name: "Bo",
          answers_request: 1,
        )),
      ),
      Refused,
      "the writer of opcode.0x453: a token, one bit, a name and one bit",
    ),
    Row(
      0x0481,
      bit_stream.must(register, guild_register.encode),
      character.GuildRegister(register:),
      Refused,
      "0x0481, the founding of a guild at the registrar, unit 40",
    ),
    Row(
      0x04B1,
      bit_stream.must(leave, guild_operation_request.encode),
      character.GuildOperation(request: leave),
      Refused,
      "0x04B1, the leaving of guild 7",
    ),
    Row(
      0x04B2,
      bit_stream.must(activation, guild_perk_activate.encode),
      character.GuildOperation(request: GuildOperationRequest(
        realm_id: 1,
        guild_id: 7,
        rank: 0,
        data: 10,
        name: "",
        operation: ActivatePerk,
      )),
      Refused,
      "0x04B2, the activation of guild 7's perk 10, taken as the operation it carries",
    ),
    Row(
      0x04B3,
      bit_stream.must(naming, guild_bank_tab_request.encode),
      character.GuildBankTab(request: naming),
      Refused,
      "0x04B3, the name of guild 7's first bank tab",
    ),
    Row(
      0x0477,
      bit_stream.must(opening, guild_bank_tab_open.encode),
      character.AfterUnit(
        client_request.GuildBank(asked: guild_bank_asked.GuildBankTabOpen(
          opening,
        )),
      ),
      Refused,
      "0x0477, the opening of guild 7's first bank tab",
    ),
    Row(
      0x0471,
      bit_stream.must(within, guild_bank_item_move.encode),
      character.AfterUnit(
        client_request.GuildBank(asked: guild_bank_asked.GuildBankItemMove(
          within,
        )),
      ),
      Refused,
      "0x0471, a move inside guild 7's bank",
    ),
    Row(
      0x0473,
      bit_stream.must(banked, guild_bank_bag_move.encode),
      character.AfterUnit(
        client_request.GuildBank(asked: guild_bank_asked.GuildBankBagMove(
          banked,
        )),
      ),
      Refused,
      "0x0473, a bag item put into guild 7's bank",
    ),
    Row(
      0x0490,
      bit_stream.must(accept, guild_invite_response.encode),
      character.GuildInviteResponse(response: accept),
      Refused,
      "0x0490, the accept of a guild invite",
    ),
    Row(
      0x01BA,
      bit_stream.must(
        ChatChannelJoinRequest(
          channel_type: 18,
          name: "Prime",
          password: "",
          command_number: 3,
        ),
        chat_channel_join_request.encode,
      ),
      character.Channel(asked: channel_rule.Join(
        channel_type: 18,
        name: "Prime",
        password: "",
        number: 3,
      )),
      Refused,
      "0x01BA, the join of a custom channel asked as number 3",
    ),
    Row(
      0x01BE,
      bit_stream.must(
        ChatChannelLeaveRequest(channel_type: 18, channel_id: 77),
        chat_channel_leave_request.encode,
      ),
      character.Channel(asked: channel_rule.Leave(
        channel_type: 18,
        channel_id: 77,
      )),
      Refused,
      "0x01BE, the leaving of custom channel 77",
    ),
    Row(
      0x01D2,
      bit_stream.must(
        ChatChannelListRequest(channel_type: 18, channel_id: 77),
        chat_channel_list_request.encode,
      ),
      character.Channel(asked: channel_rule.ListMembers(
        channel_type: 18,
        channel_id: 77,
      )),
      Refused,
      "0x01D2, the member list of custom channel 77",
    ),
    Row(
      0x01BD,
      bit_stream.must(
        ChatChannelKickRequest(
          channel_type: 18,
          channel_id: 77,
          character_name: "Bex Vane",
        ),
        chat_channel_kick_request.encode,
      ),
      character.Channel(asked: channel_rule.Kick(
        channel_type: 18,
        channel_id: 77,
        name: "Bex Vane",
      )),
      Refused,
      "0x01BD, the kick of a member of custom channel 77",
    ),
    Row(
      0x01CD,
      bit_stream.must(
        ChatChannelModeratorRequest(
          channel_type: 18,
          channel_id: 77,
          character_name: "Bex Vane",
          moderator: 1,
        ),
        chat_channel_moderator_request.encode,
      ),
      character.Channel(asked: channel_rule.SetModerator(
        channel_type: 18,
        channel_id: 77,
        name: "Bex Vane",
        on: True,
      )),
      Refused,
      "0x01CD, the making of a moderator on custom channel 77",
    ),
    Row(
      0x01CE,
      bit_stream.must(
        ChatChannelMuteRequest(
          channel_type: 18,
          channel_id: 77,
          character_name: "Bex Vane",
          muted: 1,
        ),
        chat_channel_mute_request.encode,
      ),
      character.Channel(asked: channel_rule.SetMute(
        channel_type: 18,
        channel_id: 77,
        name: "Bex Vane",
        on: True,
      )),
      Refused,
      "0x01CE, the silencing of a member of custom channel 77",
    ),
    Row(
      0x01CF,
      bit_stream.must(
        ChatChannelOwnerRequest(
          channel_type: 18,
          channel_id: 77,
          character_name: "Bex Vane",
        ),
        chat_channel_owner_request.encode,
      ),
      character.Channel(asked: channel_rule.PassOwner(
        channel_type: 18,
        channel_id: 77,
        name: "Bex Vane",
      )),
      Refused,
      "0x01CF, the handing on of custom channel 77",
    ),
    Row(
      0x01D0,
      bit_stream.must(
        ChatChannelPasswordRequest(
          channel_type: 18,
          channel_id: 77,
          password: "seven",
        ),
        chat_channel_password_request.encode,
      ),
      character.Channel(asked: channel_rule.SetPassword(
        channel_type: 18,
        channel_id: 77,
        password: "seven",
      )),
      Refused,
      "0x01D0, the password of custom channel 77",
    ),
    Row(
      0x00D7,
      bit_stream.must(
        ResourceConvert(conversion_id: 46, amount: 2, item_guid: 0),
        resource_convert.encode,
      ),
      character.AfterUnit(
        client_request.Conversion(
          conversion_asked.ResourceConvert(ResourceConvert(
            conversion_id: 46,
            amount: 2,
            item_guid: 0,
          )),
        ),
      ),
      Refused,
      "0x00D7, two turns of conversion 46",
    ),
  ]
}

fn text_bits(text text: String) -> List(#(Int, Int)) {
  message_support.wide_text_bits(units: message_support.basic_units(text))
}

fn packed_text_pair(first: String, second: String) -> BitArray {
  message_support.packed(list.flatten([text_bits(first), text_bits(second)]))
}

pub fn every_row_of_the_routing_table_the_character_owns_decodes_to_its_intent_or_is_refused_by_its_own_id_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(rows(), fn(row) {
    let named = "0x" <> int.to_base16(row.message_id) <> ": " <> row.why
    assert intent.for_character(message_id: row.message_id, body: row.body)
      == Ok(row.intent)
      as { named <> " decodes to the row's intent" }
    case row.cut {
      NothingToCut -> Nil
      Refused -> {
        assert intent_support.refused_as_undecoded(
          outcome: intent.for_character(
            message_id: row.message_id,
            body: intent_support.cut_short(row.body),
          ),
          message_id: row.message_id,
        )
          as { named <> " cut short is refused under its own id" }
      }
    }
  })
  // A dropped id of 0 is none.
  assert intent.for_character(
      message_id: 0x0857,
      body: bit_stream.must(
        TradeskillLearn(learn_id: 13, replaced_id: 0),
        tradeskill_learn.encode,
      ),
    )
    == Ok(character.TradeskillLearn(learn: TradeskillId(13), replaced: None))
    as "0x0857 with a dropped id of 0 names no tradeskill to drop"
  // The client sends the content types 0 to 6 only (opcode.0x7cc).
  assert intent.for_character(
      message_id: 0x07CC,
      body: bit_stream.must(
        RewardRotationRequest(content_type: 6),
        reward_rotation_request.encode,
      ),
    )
    == Ok(character.RewardRotationAsked(content_type: 6))
    as "0x07CC with type 6, the last the client sends, is taken"
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_character(message_id: 0x07CC, body: <<7, 0, 0, 0>>),
    message_id: 0x07CC,
  )
    as "0x07CC with type 7 is refused under its own id: the client never sends it"
  // The rows are the table's rows of the character, no more and no fewer.
  let owned =
    routing.message_ids(arrival: InsideWorldMessage)
    |> list.filter(fn(message_id) {
      result.map(
        routing.placed(arrival: InsideWorldMessage, message_id:),
        fn(routed) { routed.owner },
      )
      == Ok(routing.Character)
      || result.map(
        routing.placed(arrival: InsideWorldMessage, message_id:),
        fn(routed) { routed.owner },
      )
      == Ok(routing.CharacterAfterUnit)
    })
    |> list.sort(int.compare)
  // A message whose entry in the schema names its feature needs no row here:
  // `client_request_test` reads each.
  let written =
    list.map(rows(), fn(row) { row.message_id }) |> list.sort(int.compare)
  assert routed_message.needing_an_entry(
      required: owned,
      written:,
      message_id: fn(id) { id },
    )
    == written
    as "the character's rows of the routing table are the rows of this test"
}

pub fn the_0x7ce_message_goes_to_the_character_process_test() -> Nil {
  use <- owned_test.run(5000)
  // The reward id and the choice index travel whole: the choice 0xFFFFFFFF is the client's own
  // index for a reward with no choices (`opcode.0x7ce.answer`).
  list.each([#(17, 0), #(69, 1), #(16_383, 4_294_967_295)], fn(claim) {
    let #(reward_id, choice_index) = claim
    let body =
      bit_stream.must(
        RewardTrackClaimRequest(reward_id:, choice_index:),
        reward_track_claim_request.encode,
      )
    assert intent.for_character(message_id: 0x07CE, body:)
      == Ok(character.RewardTrackClaim(reward_id:, choice_index:))
      as "0x07CE decodes to the claim intent with its id and index"
    assert intent_support.refused_as_undecoded(
      outcome: intent.for_character(
        message_id: 0x07CE,
        body: intent_support.cut_short(body),
      ),
      message_id: 0x07CE,
    )
      as "0x07CE cut short is refused under its own id"
  })
  assert routing.route(
      stage: AtWorld,
      arrival: InsideWorldMessage,
      message_id: 0x07CE,
    )
    == Ok(routing.RewardTrackClaim)
    as "0x07CE is taken in the world, inside 0x038C"
  let assert Ok(routed) =
    routing.placed(arrival: InsideWorldMessage, message_id: 0x07CE)
    as "0x07CE has a row inside the carrier"
  assert routed.owner == routing.Character
    as "the character gives the reward and stores the bit, so it decides"
  assert routed.reads == [] as "the claim reads no unit fact"
  assert routing.route(
      stage: routing.AtCharacterSelect,
      arrival: InsideWorldMessage,
      message_id: 0x07CE,
    )
    == Error(Nil)
    as "0x07CE is not taken in character select"
  assert routing.route(
      stage: AtWorld,
      arrival: routing.OnItsOwn,
      message_id: 0x07CE,
    )
    == Error(Nil)
    as "0x07CE is not taken outside 0x038C"
}

pub fn a_title_show_request_is_routed_to_the_character_in_world_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's reader takes 14 bits, so every title of 0 to 16383 can arrive (opcode.0x78e).
  list.each([0, 3, 16_383], fn(title_id) {
    assert intent.for_character(
        message_id: 0x078E,
        body: bit_stream.must(
          TitleShowRequest(title_id:),
          title_show_request.encode,
        ),
      )
      == Ok(character.TitleShowRequest(title_id:))
      as "0x078E decodes to the show intent with its title"
  })
  assert routing.route(
      stage: AtWorld,
      arrival: InsideWorldMessage,
      message_id: 0x078E,
    )
    == Ok(routing.TitleShow)
    as "0x078E is taken in the world, inside 0x038C"
  let assert Ok(routed) =
    routing.placed(arrival: InsideWorldMessage, message_id: 0x078E)
    as "0x078E has a row inside the carrier"
  assert routed.owner == routing.Character
    as "the character saves the title, so it decides"
  assert routed.reads == [] as "the choice reads no unit fact"
  assert routing.route(
      stage: routing.AtCharacterSelect,
      arrival: InsideWorldMessage,
      message_id: 0x078E,
    )
    == Error(Nil)
    as "0x078E is not taken in character select"
  assert routing.route(
      stage: AtWorld,
      arrival: routing.OnItsOwn,
      message_id: 0x078E,
    )
    == Error(Nil)
    as "0x078E is not taken outside 0x038C"
  assert intent.for_character(message_id: 0x078E, body: <<>>)
    |> result.is_error
    as "an empty body is refused: the client's reader reads 14 bits"
}

pub fn take_and_vacuum_routing_and_intent_rows_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0x014F, 0x01AD], fn(message_id) {
    let named = int.to_base16(message_id)
    assert routing.route(
        stage: AtWorld,
        arrival: InsideWorldMessage,
        message_id:,
      )
      |> result.is_ok
      as { "0x" <> named <> " is taken in the world, inside 0x038C" }
    let assert Ok(routed) =
      routing.placed(arrival: InsideWorldMessage, message_id:)
      as { "0x" <> named <> " has a row" }
    assert routed.owner == routing.CharacterAfterUnit
      as {
        "0x"
        <> named
        <> " is decided by the character after the unit read the facts"
      }
    assert list.length(routed.reads) == 2
      && list.contains(routed.reads, client_request.LifeFact)
      && list.contains(routed.reads, client_request.PlaceFact)
      as {
        "0x"
        <> named
        <> " reads the player's life (dead takes nothing) and its place (the range)"
      }
    assert routing.route(
        stage: routing.AtCharacterSelect,
        arrival: InsideWorldMessage,
        message_id:,
      )
      == Error(Nil)
      as { "0x" <> named <> " is not taken at character select" }
  })
  let take = TakeLoot(owner_unit_id: 7, loot_id: 0xC000_0001, one_item: 1)
  assert intent.for_character(
      message_id: 0x014F,
      body: bit_stream.must(take, take_loot.encode),
    )
    == Ok(character.LootTake(take:))
    as "0x014F is the take intent with its three values"
  assert intent.for_character(message_id: 0x01AD, body: <<>>)
    == Ok(character.LootVacuum)
    as "0x01AD is the vacuum intent"
  let assert Error(_) =
    intent.for_character(message_id: 0x014F, body: <<7, 0, 0, 0, 9, 0, 0>>)
    as "a take cut inside the loot id is refused"
  let assert Ok(character_message) =
    client_message.decode(
      message_id: 0x014F,
      body: bit_stream.must(take, take_loot.encode),
    )
    as "the message decodes"
  assert intent.owner_of(message: character_message) == reader.Character
    as "the take is the character's"
}

pub fn a_0x0151_reaches_the_character_as_a_reset_request_test() -> Nil {
  use <- owned_test.run(10_000)
  // The body the client's writer packs for a Single reset (type 2) of AMP 220 in set 0
  // (`opcode.0x151`: set 3 bits, type 3 bits, id 32 bits; packed by hand, no recording holds it).
  let body = message_support.hex("10 37 00 00 00")
  assert routing.route(routing.AtWorld, routing.InsideWorldMessage, 0x0151)
    == Ok(routing.AmpReset)
    as "0x0151 is the AMP reset row in the world (opcode.0x151: sent through SendWorldMessage, so inside 0x038C)"
  assert intent.for_character(message_id: 0x0151, body:)
    == Ok(
      character.AmpReset(request: AmpResetRequest(
        action_set_index: 0,
        reset_type: 2,
        id: 220,
      )),
    )
    as "the body decodes to the character's reset request"
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_character(
      message_id: 0x0151,
      body: intent_support.cut_short(body),
    ),
    message_id: 0x0151,
  )
    as "0x0151 cut one byte short ends inside a field, so it is refused under its own id"
  let assert Ok(message) = client_message.decode(message_id: 0x0151, body:)
    as "the client message decodes"
  assert intent.owner_of(message:) == reader.Character
    as "the reset is the character's"
}

pub fn flight_purchase_malformed_request_ends_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  // The body the client sends for the routes 3 and 4 (`opcode.0xff`: a 32-bit count, then 32 bits each).
  let body = message_support.packed([#(32, 2), #(32, 3), #(32, 4)])
  assert result.is_ok(intent.for_character(message_id: 0x00FF, body:))
    as "the whole body is taken"
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_character(
      message_id: 0x00FF,
      body: intent_support.cut_short(body),
    ),
    message_id: 0x00FF,
  )
    as "0x00FF cut one byte short ends inside a field, so it is refused under its own id"
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_character(message_id: 0x00FF, body: <<>>),
    message_id: 0x00FF,
  )
    as "0x00FF with no body is refused under its own id"
}

pub fn roll_malformed_request_ends_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  // The body the client sends for a roll of 1 to 100 (`opcode.0x71b`: 174 bits, 22 bytes).
  let body =
    message_support.packed([
      #(14, 0),
      #(64, 0),
      #(32, 1),
      #(32, 100),
      #(32, 0),
    ])
  assert result.is_ok(intent.for_character(message_id: 0x071B, body:))
    as "the whole body is taken"
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_character(
      message_id: 0x071B,
      body: intent_support.cut_short(body),
    ),
    message_id: 0x071B,
  )
    as "0x071B cut one byte short ends inside a field, so it is refused under its own id"
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_character(message_id: 0x071B, body: <<>>),
    message_id: 0x071B,
  )
    as "0x071B with no body is refused under its own id"
}

pub fn the_channel_moderation_requests_are_read_as_the_client_writes_them_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each body in the widths and order of the client's writers: the type (14 bits), the channel
  // id (64), a text and, for two of them, 1 bit (`opcode.0x1bd`, `opcode.0x1cd`,
  // `opcode.0x1ce`, `opcode.0x1cf`, `opcode.0x1d0`).
  let name = "Abe Cd"
  let named = channels_rule_support.named_body(77, _)
  let switched = fn(text, bit) {
    channels_rule_support.switched_body(77, text, bit)
  }
  let moderator = fn(on) {
    channel_rule.SetModerator(channel_type: 18, channel_id: 77, name:, on:)
  }
  let mute = fn(name, on) {
    channel_rule.SetMute(channel_type: 18, channel_id: 77, name:, on:)
  }
  let password = fn(password) {
    channel_rule.SetPassword(channel_type: 18, channel_id: 77, password:)
  }
  [
    #(
      "kick",
      0x01BD,
      named(name),
      channel_rule.Kick(channel_type: 18, channel_id: 77, name:),
    ),
    #("moderator", 0x01CD, switched(name, 1), moderator(True)),
    #("no moderator", 0x01CD, switched(name, 0), moderator(False)),
    #("mute", 0x01CE, switched(name, 1), mute(name, True)),
    #("unmute the channel", 0x01CE, switched("", 0), mute("", False)),
    #(
      "owner",
      0x01CF,
      named(name),
      channel_rule.PassOwner(channel_type: 18, channel_id: 77, name:),
    ),
    #("password", 0x01D0, named("pw"), password("pw")),
    #("no password", 0x01D0, named(""), password("")),
  ]
  |> list.each(fn(row) {
    let #(case_name, message_id, body, request) = row
    assert #(case_name, intent.for_character(message_id:, body:))
      == #(case_name, Ok(character.Channel(asked: request)))
  })
}
