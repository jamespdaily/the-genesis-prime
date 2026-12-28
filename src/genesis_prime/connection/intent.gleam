//// The one list of who takes each message of the client, and the one reader that
//// turns a message's bytes into the intent of its owner: the link
//// (`genesis_prime/link/intent/link`), the unit (`unit`) or the character
//// (`character`). The connection's rule takes these intents and never the bytes.
////
//// ```
//// message id and body ─▶ client_message.decode ─▶ taken (the one list) ─▶ the owner's Intent
////                              └─▶ Refusal: a body the client's reader refuses,
////                                  a message that is not the owner's, or a 0x025C
////                                  that holds no 0x025B
//// ```
////
//// A message added to the client's set is a compile error in `taken` until its
//// owner is named, unless its entry in the message schema names a feature, whose
//// one arm takes it. No other place names a message's owner: each owner's module
//// holds its intent types, not a list of the others' messages.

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
import genesis_prime/data/message/client_message.{type ClientMessage}
import genesis_prime/data/message/client_request
import genesis_prime/data/message/create_character_carrier.{
  type CreateCharacterCarrier,
}
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_operation_request
import genesis_prime/data/message/guild_perk_activate
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/link/dropped
import genesis_prime/link/intent/link
import genesis_prime/link/intent/reader.{
  type Owner, type Refusal, NotDecoded, NotTheOwners,
}
import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/socket/client_refusal
import genesis_prime/unit/intent/unit
import gleam/option.{None, Some}
import gleam/result

/// What the list makes of a message that decoded.
type Taken {
  ByLink(link.Intent)
  ByUnit(unit.Intent)
  ByCharacter(character.Intent)
  /// A 0x025C, which the link reads to the 0x025B inside it.
  Carried(carrier: CreateCharacterCarrier)
  /// Read by the connection's wire before any intent, or taken by no owner: a message of the
  /// client that routing has no row for is logged as unhandled before it is decoded.
  Outside
}

/// The owner of a message, in the one list of every message the client sends.
pub fn owner_of(message message: ClientMessage) -> Owner {
  case taken(message:) {
    ByLink(..) | Carried(..) -> reader.Link
    ByUnit(..) -> reader.Unit
    ByCharacter(..) -> reader.Character
    Outside -> reader.Wire
  }
}

/// The intent of the link that a body holds.
pub fn for_link(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(link.Intent, Refusal) {
  use taken <- result.try(read(owner: reader.Link, message_id:, body:))
  case taken {
    ByLink(intent) -> Ok(intent)
    Carried(carrier:) -> link.create_asked(carrier:)
    ByUnit(..) | ByCharacter(..) | Outside ->
      Error(NotTheOwners(owner: reader.Link, message_id:))
  }
}

/// The intent of the unit that a body holds.
pub fn for_unit(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(unit.Intent, Refusal) {
  use taken <- result.try(read(owner: reader.Unit, message_id:, body:))
  case taken {
    ByUnit(intent) -> Ok(intent)
    ByLink(..) | Carried(..) | ByCharacter(..) | Outside ->
      Error(NotTheOwners(owner: reader.Unit, message_id:))
  }
}

/// The intent of the character that a body holds.
pub fn for_character(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(character.Intent, Refusal) {
  use taken <- result.try(read(owner: reader.Character, message_id:, body:))
  case taken {
    ByCharacter(intent) -> Ok(intent)
    ByLink(..) | Carried(..) | ByUnit(..) | Outside ->
      Error(NotTheOwners(owner: reader.Character, message_id:))
  }
}

/// What the list makes of the message the body holds, read by the reader of
/// the message its id names (`client_message.decode`). The owner asked is the
/// one a number no message has is refused as not the owner's.
fn read(
  owner owner: Owner,
  message_id message_id: Int,
  body body: BitArray,
) -> Result(Taken, Refusal) {
  case client_message.decode(message_id:, body:) {
    Error(client_message.UnknownMessage(message_id:)) ->
      Error(NotTheOwners(owner:, message_id:))
    Error(client_message.Malformed(message_id:, error:)) ->
      Error(NotDecoded(client_refusal.Undecoded(message_id:, error:)))
    Ok(message) -> Ok(taken(message:))
  }
}

/// The one list. A message whose entry in the message schema names its feature comes in its
/// feature's one arm; every other has an arm of its own.
fn taken(message message: ClientMessage) -> Taken {
  case client_request.of(message) {
    client_request.GameHelloReply(message: reply) ->
      ByLink(link.HelloReplied(reply:))
    client_request.WorldMessage(message: carried) ->
      ByLink(link.WorldCarried(carried:))
    client_request.CharacterSelectStart(..) -> ByLink(link.CharacterListAsked)
    client_request.CreateCharacterCarrier(message: carrier) -> Carried(carrier:)
    client_request.DeleteCharacter(message: request) ->
      ByLink(link.CharacterDeleteAsked(request:))
    client_request.RenameCharacter(message: request) ->
      ByLink(link.CharacterRenameAsked(request:))
    client_request.PlayCharacter(message: request) ->
      ByLink(link.PlayAsked(request:))
    client_request.WatchdogReport(message: report) ->
      ByLink(link.Dropped(dropped.Watchdog(report:)))
    client_request.FrameTimeReport(message: report) ->
      ByLink(link.Dropped(dropped.FrameTime(report:)))
    client_request.NetworkReport(message: report) ->
      ByLink(link.Dropped(dropped.Network(report:)))
    client_request.GraphicsReport(message: report) ->
      ByLink(link.Dropped(dropped.Graphics(report:)))
    client_request.StatisticEvent(message: event) ->
      ByLink(link.Dropped(dropped.Statistic(event:)))
    client_request.PreGameActivity(message: activity) ->
      ByLink(link.Dropped(dropped.PreGame(activity:)))
    client_request.ClientOption(message: option) ->
      ByLink(link.Dropped(dropped.Setting(option:)))
    client_request.ScanbotRequest(message: request) ->
      ByLink(link.Dropped(dropped.Scanbot(request:)))
    client_request.Trade(asked:) -> ByCharacter(character.Trade(asked:))
    client_request.Repair(asked:) -> ByCharacter(character.Repair(asked:))
    client_request.RuneSlots(asked:) -> ByCharacter(character.RuneSlots(asked:))
    client_request.Conversion(asked:) ->
      ByCharacter(character.Conversion(asked:))
    client_request.Market(asked:) -> ByCharacter(character.Market(asked:))
    client_request.Auction(asked:) -> ByCharacter(character.Auction(asked:))
    client_request.FriendWindow(asked:) ->
      ByCharacter(character.FriendWindow(asked:))
    client_request.ItemStore(asked:) -> ByCharacter(character.ItemStore(asked:))
    client_request.HousingDecor(asked:) -> ByCharacter(character.Decor(asked:))
    client_request.HousingPlug(asked:) ->
      ByCharacter(character.HousingPlug(asked:))
    client_request.GroupInvite(message: invite) ->
      ByCharacter(character.Group(asked: group.Invites(invite:)))
    client_request.GroupRequestJoin(message: request) ->
      ByCharacter(character.Group(asked: group.AsksToJoin(request:)))
    client_request.GroupInviteResponse(message: response) ->
      ByCharacter(character.Group(asked: group.AnswersInvite(response:)))
    client_request.GroupLeave(message: leave) ->
      ByCharacter(character.Group(asked: group.Leaves(leave:)))
    client_request.GroupKick(message: kick) ->
      ByCharacter(character.Group(asked: group.Kicks(kick:)))
    client_request.GroupPromote(message: promote) ->
      ByCharacter(character.Group(asked: group.Promotes(promote:)))
    client_request.GroupRequestAnswer(message: answer) ->
      ByCharacter(character.Group(asked: group.AnswersRequest(answer:)))
    client_request.PlayerMovement(message: moves) ->
      ByUnit(unit.Moving(unit.PlayerMoved(moves:)))
    client_request.WorldZoneChanged(message: change) ->
      ByUnit(unit.Moving(unit.ZoneChanged(change:)))
    client_request.WorldEntryOptions(message: options) ->
      ByUnit(unit.Moving(unit.WorldEntryOptionsSent(options:)))
    client_request.CombatLogFlag(message: flag) ->
      ByUnit(unit.Moving(unit.CombatLogFlagSent(flag:)))
    client_request.CombatLogKinds(message: kinds) ->
      ByUnit(unit.Moving(unit.CombatLogKindsSent(kinds:)))
    client_request.MoveSpeedSetting(message: setting) ->
      ByUnit(unit.Moving(unit.SpeedChosen(setting:)))
    client_request.TerrainLoaded(message: loaded) ->
      ByUnit(unit.Moving(unit.TerrainReady(loaded:)))
    client_request.ImpactSeverity(message: impact) ->
      ByUnit(unit.Moving(unit.ImpactSeverityReported(impact:)))
    client_request.FellBelowFloor(message: fall) ->
      ByUnit(unit.Moving(unit.FellBelowFloor(fall:)))
    client_request.ClientControlEchoed(message: echoed) ->
      ByUnit(unit.Moving(unit.ControlEchoed(echoed:)))
    client_request.CampRequest(message: request) ->
      ByUnit(unit.Camping(unit.CampAsked(request:)))
    client_request.CampFinished(message: finished) ->
      ByUnit(unit.Camping(unit.CampOver(finished:)))
    client_request.CastAbility(message: press) ->
      ByUnit(unit.Casting(unit.Pressed(press:)))
    client_request.CastAbilityAtPoint(message: press) ->
      ByUnit(unit.Casting(unit.PressedAtPoint(press:)))
    client_request.AbilityHold(message: hold) ->
      ByUnit(unit.Casting(unit.KeyHeld(hold:)))
    client_request.CancelCast(message: cancel) ->
      ByUnit(unit.Casting(unit.Cancelled(cancel:)))
    client_request.CancelBuff(message: cancel) ->
      ByUnit(unit.Casting(unit.BuffCancelled(cancel:)))
    client_request.ClientSideInteractionResult(message: answer) ->
      ByUnit(unit.Casting(unit.Answered(answer:)))
    client_request.CastActivate(message: press) ->
      ByUnit(unit.Activating(press:))
    client_request.CastObjectiveAbility(message: press) ->
      ByUnit(unit.ShortcutPressed(press:))
    client_request.CastBarShortcut(message: press) ->
      ByUnit(unit.BarShortcutPressed(press:))
    client_request.LeaveRideRequest(message: _) -> ByUnit(unit.RideLeaveAsked)
    client_request.PetStanceChosen(message: choice) ->
      ByUnit(unit.PetStancePicked(choice:))
    client_request.PetCommandPressed(message: press) ->
      ByUnit(unit.PetCommanded(press:))
    client_request.PetButtonPressed(message: press) ->
      ByUnit(unit.PetButtonUsed(press:))
    client_request.ClientActivateUnit(message: activation) ->
      ByUnit(unit.UnitActivated(activation:))
    client_request.ClientSetTarget(message: chosen) ->
      ByUnit(unit.TargetChosen(chosen:))
    client_request.ClientDefaultAttack(message: attack) ->
      ByUnit(unit.Casting(unit.DefaultAttack(attack:)))
    client_request.ItemUse(message: request) -> ByUnit(unit.ItemUsed(request:))
    client_request.ChooseResurrection(message: choice) ->
      ByUnit(unit.ResurrectionChosen(choice:))
    client_request.InnateIndexChosen(message: chosen) ->
      ByUnit(unit.InnateChosen(chosen:))
    client_request.Dash(message: dash) ->
      ByUnit(unit.Dashing(kind: unit.Knockdown, direction: dash.direction))
    client_request.DashPress(message: press) ->
      ByUnit(unit.Dashing(kind: unit.Press, direction: press.direction))
    client_request.Sprint(message: sprint) -> ByUnit(unit.Sprinting(sprint:))
    client_request.ToggleWeapons(message: toggle) ->
      ByUnit(unit.ToggledWeapons(toggle:))
    client_request.InstanceSettingsChosen(message: choice) ->
      ByUnit(unit.PortalChosen(choice:))
    client_request.InstanceSettingsClosed(..) -> ByUnit(unit.PortalDialogClosed)
    client_request.InstanceResetRequest(message: choice) ->
      ByUnit(unit.PortalReset(choice:))
    client_request.Instance(asked:) -> ByCharacter(character.Instance(asked:))
    client_request.Finder(asked:) -> ByCharacter(character.Finder(asked:))
    client_request.CastBindPoint(message: press) -> ByUnit(unit.Binding(press:))
    client_request.StuckRecall(message: press) -> ByUnit(unit.Recalling(press:))
    client_request.RapidTransportRequest(message: press) ->
      ByUnit(unit.RapidTransporting(press:))
    client_request.TradeskillGridCraft(message: press) ->
      ByCharacter(character.GridCraft(grid_craft.Starts(press:)))
    client_request.TradeskillAdditiveAdd(message: press) ->
      ByCharacter(character.GridCraft(grid_craft.Adds(press:)))
    client_request.TradeskillCraftAbandon(..) ->
      ByCharacter(character.GridCraft(grid_craft.Abandons))
    client_request.TradeskillGridFinish(message: press) ->
      ByUnit(unit.GridFinishing(press:))
    client_request.TradeskillCircuitFinish(message: press) ->
      ByUnit(unit.CircuitFinishing(press:))
    client_request.TradeskillCraft(message: press) ->
      ByUnit(unit.Crafting(press:))
    client_request.SendChatLine(message: line) ->
      ByCharacter(character.Chat(chat.LineAsked(line:)))
    client_request.SendWhisper(message: whisper) ->
      ByCharacter(character.Chat(chat.WhisperAsked(whisper:)))
    client_request.ReplayLevelUp(message: asked) ->
      ByUnit(unit.LevelReplayed(asked:))
    client_request.ActionSetSave(message: save) ->
      ByCharacter(character.ActionSetSaved(save:))
    client_request.ActionSetSwitchRequest(message: request) ->
      ByCharacter(character.ActionSetSwitched(request:))
    client_request.InteractionRequest(message: request) ->
      ByCharacter(character.Interaction(interaction.RequestAsked(request:)))
    client_request.DialogResponsesShown(message: shown) ->
      ByCharacter(
        character.Interaction(interaction.ResponsesShownAsked(shown:)),
      )
    client_request.QuestAccept(message: request) ->
      ByCharacter(character.Quest(quest.AcceptAsked(request:)))
    client_request.QuestRetry(message: request) ->
      ByCharacter(character.Quest(quest.RetryAsked(request:)))
    client_request.QuestAbandon(message: request) ->
      ByCharacter(character.Quest(quest.AbandonAsked(request:)))
    client_request.QuestMention(message: request) ->
      ByCharacter(character.Quest(quest.MentionAsked(request:)))
    client_request.QuestTrack(message: request) ->
      ByCharacter(character.Quest(quest.TrackAsked(request:)))
    client_request.QuestIgnore(message: request) ->
      ByCharacter(character.Quest(quest.IgnoreAsked(request:)))
    client_request.QuestTurnIn(message: turn_in) ->
      ByCharacter(character.QuestTurnedIn(turn_in:))
    client_request.ItemMove(message: request) ->
      ByCharacter(character.Inventory(inventory.MoveRequested(request:)))
    client_request.ItemSplit(message: request) ->
      ByCharacter(character.Inventory(inventory.SplitRequested(request:)))
    client_request.ItemDelete(message: request) ->
      ByCharacter(character.Inventory(inventory.DeleteRequested(request:)))
    client_request.BagItemToBank(message: request) ->
      ByCharacter(character.Inventory(inventory.BankMoveRequested(request:)))
    client_request.SupplySatchelMoveIn(message: request) ->
      ByCharacter(character.SatchelMove(satchel_move.MoveInAsked(request:)))
    client_request.SupplySatchelMoveOut(message: request) ->
      ByCharacter(character.SatchelMove(satchel_move.MoveOutAsked(request:)))
    client_request.VendorPurchase(message: buy) ->
      ByCharacter(character.Purchase(buy:))
    client_request.TakeLoot(message: take) ->
      ByCharacter(character.LootTake(take:))
    client_request.LootVacuum(..) -> ByCharacter(character.LootVacuum)
    client_request.VendorBuyback(message: back) ->
      ByCharacter(character.BuyBack(back:))
    client_request.VendorSale(message: request) ->
      ByCharacter(character.Sale(vendor_sale.StackAsked(request:)))
    client_request.VendorSellJunk(message: request) ->
      ByCharacter(character.Sale(vendor_sale.JunkAsked(request:)))
    client_request.TradeskillLearn(message: request) ->
      ByCharacter(
        character.TradeskillLearn(
          learn: TradeskillId(request.learn_id),
          replaced: case request.replaced_id {
            0 -> None
            replaced_id -> Some(TradeskillId(replaced_id))
          },
        ),
      )
    client_request.TradeskillTalentPick(message: request) ->
      ByCharacter(
        character.Talent(character.TalentPick(
          tradeskill_id: TradeskillId(request.tradeskill_id),
          tier_index: request.tier_index,
          bonus_id: request.bonus_id,
        )),
      )
    client_request.TradeskillTalentReset(message: request) ->
      ByCharacter(
        character.Talent(
          character.TalentReset(tradeskill_id: TradeskillId(
            request.tradeskill_id,
          )),
        ),
      )
    client_request.CharacterInfoRequest(message: asked) ->
      ByCharacter(character.Info(asked:))
    client_request.WhoRequest(message: request) ->
      ByCharacter(character.Who(request:))
    client_request.RewardRotationRequest(message: asked) ->
      ByCharacter(character.RewardRotationAsked(
        content_type: asked.content_type,
      ))
    client_request.RewardTrackClaimRequest(message: claim) ->
      ByCharacter(character.RewardTrackClaim(
        reward_id: claim.reward_id,
        choice_index: claim.choice_index,
      ))
    client_request.RandomRollRequest(message: request) ->
      ByCharacter(character.Roll(request:))
    client_request.AmpResetRequest(message: request) ->
      ByCharacter(character.AmpReset(request:))
    client_request.AccountItemTakeRequest(message: request) ->
      ByCharacter(character.AccountItemTake(request:))
    client_request.ChairSitRequest(message: request) ->
      ByCharacter(character.ChairSit(request:))
    client_request.EmoteRequest(message: request) ->
      ByCharacter(character.Emote(request:))
    client_request.FlightPurchaseRequest(message: request) ->
      ByCharacter(character.FlightPurchase(request:))
    client_request.FriendshipAddRequest(message:) ->
      ByCharacter(character.Friendship(asked: friendship.AddByName(message:)))
    client_request.FriendshipRemoveByIdentity(message:) ->
      ByCharacter(
        character.Friendship(asked: friendship.RemoveByIdentity(message:)),
      )
    client_request.FriendshipRemoveByName(message:) ->
      ByCharacter(
        character.Friendship(asked: friendship.RemoveByName(message:)),
      )
    client_request.FriendshipInviteResponse(message:) ->
      ByCharacter(
        character.Friendship(asked: friendship.AnswersInvite(message:)),
      )
    client_request.FriendshipInvitesSeen(message:) ->
      ByCharacter(character.Friendship(asked: friendship.SeesInvites(message:)))
    client_request.FriendshipSetNote(message:) ->
      ByCharacter(character.Friendship(asked: friendship.SetsNote(message:)))
    client_request.FriendshipAddByIdentity(message:) ->
      ByCharacter(
        character.Friendship(asked: friendship.AddsByIdentity(message:)),
      )
    client_request.MailSend(message:) ->
      ByCharacter(character.Mail(asked: mail.Sends(message:)))
    client_request.MailOpen(message:) ->
      ByCharacter(character.Mail(asked: mail.Opens(message:)))
    client_request.MailDelete(message:) ->
      ByCharacter(character.Mail(asked: mail.Deletes(message:)))
    client_request.MailTakeItem(message:) ->
      ByCharacter(character.Mail(asked: mail.TakesItem(message:)))
    client_request.MailTakeCredits(message:) ->
      ByCharacter(character.Mail(asked: mail.TakesCredits(message:)))
    client_request.MailPayCod(message:) ->
      ByCharacter(character.Mail(asked: mail.Pays(message:)))
    client_request.MailReturn(message:) ->
      ByCharacter(character.Mail(asked: mail.Returns(message:)))
    client_request.MailTakeAll(message:) ->
      ByCharacter(character.Mail(asked: mail.TakesAll(message:)))
    client_request.BugReport(message:) ->
      ByCharacter(character.Report(asked: report.ReportsBug(message:)))
    client_request.Suggestion(message:) ->
      ByCharacter(character.Report(asked: report.Suggests(message:)))
    client_request.PlayerReport(message:) ->
      ByCharacter(character.Report(asked: report.ReportsPlayer(message:)))
    client_request.InputKeySetRequest(message:) ->
      ByCharacter(character.Keys(asked: keys.Requests(message:)))
    client_request.InputKeySet(message:) ->
      ByCharacter(character.Keys(asked: keys.Saves(message:)))
    client_request.InputKeySetSelect(message:) ->
      ByCharacter(character.Keys(asked: keys.Selects(message:)))
    client_request.DailyLoginRewardsRequest(..) ->
      ByCharacter(character.DailyLogin)
    client_request.TitleShowRequest(message:) ->
      ByCharacter(character.TitleShowRequest(title_id: message.title_id))
    client_request.GenericUnlockRequest(message:) ->
      ByCharacter(character.GenericUnlock(request: message))
    client_request.ChallengeChoice(message:) ->
      ByCharacter(character.ChallengeChoice(
        challenge_id: message.challenge_id,
        choice: message.choice,
      ))
    client_request.ItemSalvageRequest(message:) ->
      ByCharacter(character.ItemSalvage(request: message))
    client_request.PathUnlockRequest(message:) ->
      ByCharacter(character.PathUnlock(request: message))
    client_request.PathChangeRequest(message:) ->
      ByCharacter(character.PathChange(request: message))
    client_request.PathPlaceRequest(message:) ->
      ByCharacter(character.PathPlace(request: message))
    client_request.Ping(..)
    | client_request.Pong(..)
    | client_request.CloseNotice(..)
    | client_request.LoginRequest(..)
    | client_request.RealmSelectStart(..)
    | client_request.ClientWrapper(..)
    | client_request.CreateCharacter(..)
    | client_request.ChooseRealm(..)
    | client_request.PremiumLockboxKeyRequest(..) -> Outside
    client_request.HousingVisit(asked:) ->
      ByCharacter(character.HousingVisit(asked:))
    client_request.ChatChannelJoinRequest(message:) ->
      ByCharacter(
        character.Channel(asked: channel_rule.Join(
          channel_type: message.channel_type,
          name: message.name,
          password: message.password,
          number: message.command_number,
        )),
      )
    client_request.ChatChannelLeaveRequest(message:) ->
      ByCharacter(
        character.Channel(asked: channel_rule.Leave(
          channel_type: message.channel_type,
          channel_id: message.channel_id,
        )),
      )
    client_request.ChatChannelListRequest(message:) ->
      ByCharacter(
        character.Channel(asked: channel_rule.ListMembers(
          channel_type: message.channel_type,
          channel_id: message.channel_id,
        )),
      )
    client_request.ChatChannelKickRequest(message:) ->
      ByCharacter(
        character.Channel(asked: channel_rule.Kick(
          channel_type: message.channel_type,
          channel_id: message.channel_id,
          name: message.character_name,
        )),
      )
    client_request.ChatChannelOwnerRequest(message:) ->
      ByCharacter(
        character.Channel(asked: channel_rule.PassOwner(
          channel_type: message.channel_type,
          channel_id: message.channel_id,
          name: message.character_name,
        )),
      )
    client_request.ChatChannelModeratorRequest(message:) ->
      ByCharacter(
        character.Channel(asked: channel_rule.SetModerator(
          channel_type: message.channel_type,
          channel_id: message.channel_id,
          name: message.character_name,
          on: message.moderator == 1,
        )),
      )
    client_request.ChatChannelMuteRequest(message:) ->
      ByCharacter(
        character.Channel(asked: channel_rule.SetMute(
          channel_type: message.channel_type,
          channel_id: message.channel_id,
          name: message.character_name,
          on: message.muted == 1,
        )),
      )
    client_request.ChatChannelPasswordRequest(message:) ->
      ByCharacter(
        character.Channel(asked: channel_rule.SetPassword(
          channel_type: message.channel_type,
          channel_id: message.channel_id,
          password: message.password,
        )),
      )
    client_request.GuildInviteResponse(message:) ->
      ByCharacter(character.GuildInviteResponse(response: message))
    client_request.GuildRegister(message:) ->
      ByCharacter(character.GuildRegister(register: message))
    client_request.GuildOperationRequest(message:) ->
      ByCharacter(character.GuildOperation(request: message))
    client_request.GuildPerkActivate(message:) ->
      ByCharacter(character.GuildOperation(request: perk_request(message)))
    client_request.GuildBankTabRequest(message:) ->
      ByCharacter(character.GuildBankTab(request: message))
    client_request.GuildBank(asked:) -> ByCharacter(character.GuildBank(asked:))
  }
}

/// The activation of a guild perk (0x4B2) as the operation it carries. The client sends it for
/// no other operation than 26, so any other is one the guild refuses.
fn perk_request(
  message: guild_perk_activate.GuildPerkActivate,
) -> guild_operation_request.GuildOperationRequest {
  guild_operation_request.GuildOperationRequest(
    realm_id: message.realm_id,
    guild_id: message.guild_id,
    rank: message.rank,
    data: message.data,
    name: message.name,
    operation: case message.operation == guild_operation.ActivatePerk {
      True -> message.operation
      False ->
        guild_operation.Other(guild_operation.to_value(message.operation))
    },
  )
}
