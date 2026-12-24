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
//// owner is named, and the shared list is the only place that names it: each
//// owner's module holds its intent types, not a list of the others' messages.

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
import genesis_prime/character/trade/trade
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/message/client_message.{type ClientMessage}
import genesis_prime/data/message/create_character_carrier.{
  type CreateCharacterCarrier,
}
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/link/dropped
import genesis_prime/link/intent/link
import genesis_prime/link/intent/reader.{
  type Owner, type Refusal, NotDecoded, NotTheOwners,
}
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

/// The one list.
fn taken(message message: ClientMessage) -> Taken {
  case message {
    client_message.GameHelloReply(message: reply) ->
      ByLink(link.HelloReplied(reply:))
    client_message.WorldMessage(message: carried) ->
      ByLink(link.WorldCarried(carried:))
    client_message.CharacterSelectStart(..) -> ByLink(link.CharacterListAsked)
    client_message.CreateCharacterCarrier(message: carrier) -> Carried(carrier:)
    client_message.DeleteCharacter(message: request) ->
      ByLink(link.CharacterDeleteAsked(request:))
    client_message.RenameCharacter(message: request) ->
      ByLink(link.CharacterRenameAsked(request:))
    client_message.PlayCharacter(message: request) ->
      ByLink(link.PlayAsked(request:))
    client_message.WatchdogReport(message: report) ->
      ByLink(link.Dropped(dropped.Watchdog(report:)))
    client_message.FrameTimeReport(message: report) ->
      ByLink(link.Dropped(dropped.FrameTime(report:)))
    client_message.NetworkReport(message: report) ->
      ByLink(link.Dropped(dropped.Network(report:)))
    client_message.GraphicsReport(message: report) ->
      ByLink(link.Dropped(dropped.Graphics(report:)))
    client_message.StatisticEvent(message: event) ->
      ByLink(link.Dropped(dropped.Statistic(event:)))
    client_message.PreGameActivity(message: activity) ->
      ByLink(link.Dropped(dropped.PreGame(activity:)))
    client_message.ClientOption(message: option) ->
      ByLink(link.Dropped(dropped.Setting(option:)))
    client_message.ScanbotRequest(message: request) ->
      ByLink(link.Dropped(dropped.Scanbot(request:)))
    client_message.OwnAuctionsRequest(message: request) ->
      ByLink(link.Dropped(dropped.OwnAuctions(request:)))
    client_message.OwnCommodityOrdersRequest(message: request) ->
      ByLink(link.Dropped(dropped.OwnCommodityOrders(request:)))
    client_message.CreddExchangeRequest(message: request) ->
      ByLink(link.Dropped(dropped.CreddExchange(request:)))
    client_message.TradeInvite(message: invite) ->
      ByCharacter(
        character.Trade(asked: trade.Invites(
          partner_unit_id: invite.partner_unit_id,
        )),
      )
    client_message.TradeAccept(message: _) ->
      ByCharacter(character.Trade(asked: trade.Accepts))
    client_message.TradeDecline(message: _) ->
      ByCharacter(character.Trade(asked: trade.Declines))
    client_message.TradeCancel(message: _) ->
      ByCharacter(character.Trade(asked: trade.Cancels))
    client_message.TradeItemAdd(message: offer) ->
      ByCharacter(
        character.Trade(asked: trade.AddsItem(item_guid: offer.item_guid)),
      )
    client_message.TradeItemRemove(message: offer) ->
      ByCharacter(
        character.Trade(asked: trade.RemovesItem(item_guid: offer.item_guid)),
      )
    client_message.TradeMoneySet(message: offer) ->
      ByCharacter(character.Trade(asked: trade.SetsMoney(amount: offer.amount)))
    client_message.TradeCommit(message: _) ->
      ByCharacter(character.Trade(asked: trade.Commits))
    client_message.GroupInvite(message: invite) ->
      ByCharacter(character.Group(asked: group.Invites(invite:)))
    client_message.GroupRequestJoin(message: request) ->
      ByCharacter(character.Group(asked: group.AsksToJoin(request:)))
    client_message.GroupInviteResponse(message: response) ->
      ByCharacter(character.Group(asked: group.AnswersInvite(response:)))
    client_message.GroupLeave(message: leave) ->
      ByCharacter(character.Group(asked: group.Leaves(leave:)))
    client_message.GroupKick(message: kick) ->
      ByCharacter(character.Group(asked: group.Kicks(kick:)))
    client_message.GroupPromote(message: promote) ->
      ByCharacter(character.Group(asked: group.Promotes(promote:)))
    client_message.GroupRequestAnswer(message: answer) ->
      ByCharacter(character.Group(asked: group.AnswersRequest(answer:)))
    client_message.PlayerMovement(message: moves) ->
      ByUnit(unit.Moving(unit.PlayerMoved(moves:)))
    client_message.WorldZoneChanged(message: change) ->
      ByUnit(unit.Moving(unit.ZoneChanged(change:)))
    client_message.WorldEntryOptions(message: options) ->
      ByUnit(unit.Moving(unit.WorldEntryOptionsSent(options:)))
    client_message.CombatLogFlag(message: flag) ->
      ByUnit(unit.Moving(unit.CombatLogFlagSent(flag:)))
    client_message.CombatLogKinds(message: kinds) ->
      ByUnit(unit.Moving(unit.CombatLogKindsSent(kinds:)))
    client_message.MoveSpeedSetting(message: setting) ->
      ByUnit(unit.Moving(unit.SpeedChosen(setting:)))
    client_message.TerrainLoaded(message: loaded) ->
      ByUnit(unit.Moving(unit.TerrainReady(loaded:)))
    client_message.ImpactSeverity(message: impact) ->
      ByUnit(unit.Moving(unit.ImpactSeverityReported(impact:)))
    client_message.FellBelowFloor(message: fall) ->
      ByUnit(unit.Moving(unit.FellBelowFloor(fall:)))
    client_message.ClientControlEchoed(message: echoed) ->
      ByUnit(unit.Moving(unit.ControlEchoed(echoed:)))
    client_message.CampRequest(message: request) ->
      ByUnit(unit.Camping(unit.CampAsked(request:)))
    client_message.CampFinished(message: finished) ->
      ByUnit(unit.Camping(unit.CampOver(finished:)))
    client_message.CastAbility(message: press) ->
      ByUnit(unit.Casting(unit.Pressed(press:)))
    client_message.CastAbilityAtPoint(message: press) ->
      ByUnit(unit.Casting(unit.PressedAtPoint(press:)))
    client_message.AbilityHold(message: hold) ->
      ByUnit(unit.Casting(unit.KeyHeld(hold:)))
    client_message.CancelCast(message: cancel) ->
      ByUnit(unit.Casting(unit.Cancelled(cancel:)))
    client_message.CancelBuff(message: cancel) ->
      ByUnit(unit.Casting(unit.BuffCancelled(cancel:)))
    client_message.ClientSideInteractionResult(message: answer) ->
      ByUnit(unit.Casting(unit.Answered(answer:)))
    client_message.CastActivate(message: press) ->
      ByUnit(unit.Activating(press:))
    client_message.CastObjectiveAbility(message: press) ->
      ByUnit(unit.ShortcutPressed(press:))
    client_message.ClientActivateUnit(message: activation) ->
      ByUnit(unit.UnitActivated(activation:))
    client_message.ClientSetTarget(message: chosen) ->
      ByUnit(unit.TargetChosen(chosen:))
    client_message.ClientDefaultAttack(message: attack) ->
      ByUnit(unit.Casting(unit.DefaultAttack(attack:)))
    client_message.ItemUse(message: request) -> ByUnit(unit.ItemUsed(request:))
    client_message.ChooseResurrection(message: choice) ->
      ByUnit(unit.ResurrectionChosen(choice:))
    client_message.InnateIndexChosen(message: chosen) ->
      ByUnit(unit.InnateChosen(chosen:))
    client_message.Dash(message: dash) ->
      ByUnit(unit.Dashing(kind: unit.Knockdown, direction: dash.direction))
    client_message.DashPress(message: press) ->
      ByUnit(unit.Dashing(kind: unit.Press, direction: press.direction))
    client_message.Sprint(message: sprint) -> ByUnit(unit.Sprinting(sprint:))
    client_message.ToggleWeapons(message: toggle) ->
      ByUnit(unit.ToggledWeapons(toggle:))
    client_message.InstanceSettingsChosen(message: choice) ->
      ByUnit(unit.PortalChosen(choice:))
    client_message.InstanceSettingsClosed(..) -> ByUnit(unit.PortalDialogClosed)
    client_message.CastBindPoint(message: press) -> ByUnit(unit.Binding(press:))
    client_message.StuckRecall(message: press) -> ByUnit(unit.Recalling(press:))
    client_message.RapidTransportRequest(message: press) ->
      ByUnit(unit.RapidTransporting(press:))
    client_message.TradeskillGridCraft(message: press) ->
      ByCharacter(character.GridCraft(grid_craft.Starts(press:)))
    client_message.TradeskillAdditiveAdd(message: press) ->
      ByCharacter(character.GridCraft(grid_craft.Adds(press:)))
    client_message.TradeskillCraftAbandon(..) ->
      ByCharacter(character.GridCraft(grid_craft.Abandons))
    client_message.TradeskillGridFinish(message: press) ->
      ByUnit(unit.GridFinishing(press:))
    client_message.TradeskillCraft(message: press) ->
      ByUnit(unit.Crafting(press:))
    client_message.SendChatLine(message: line) ->
      ByCharacter(character.Chat(chat.LineAsked(line:)))
    client_message.SendWhisper(message: whisper) ->
      ByCharacter(character.Chat(chat.WhisperAsked(whisper:)))
    client_message.ReplayLevelUp(message: asked) ->
      ByUnit(unit.LevelReplayed(asked:))
    client_message.ActionSetSave(message: save) ->
      ByCharacter(character.ActionSetSaved(save:))
    client_message.ActionSetSwitchRequest(message: request) ->
      ByCharacter(character.ActionSetSwitched(request:))
    client_message.InteractionRequest(message: request) ->
      ByCharacter(character.Interaction(interaction.RequestAsked(request:)))
    client_message.DialogResponsesShown(message: shown) ->
      ByCharacter(
        character.Interaction(interaction.ResponsesShownAsked(shown:)),
      )
    client_message.QuestAccept(message: request) ->
      ByCharacter(character.Quest(quest.AcceptAsked(request:)))
    client_message.QuestRetry(message: request) ->
      ByCharacter(character.Quest(quest.RetryAsked(request:)))
    client_message.QuestAbandon(message: request) ->
      ByCharacter(character.Quest(quest.AbandonAsked(request:)))
    client_message.QuestMention(message: request) ->
      ByCharacter(character.Quest(quest.MentionAsked(request:)))
    client_message.QuestTrack(message: request) ->
      ByCharacter(character.Quest(quest.TrackAsked(request:)))
    client_message.QuestIgnore(message: request) ->
      ByCharacter(character.Quest(quest.IgnoreAsked(request:)))
    client_message.QuestTurnIn(message: turn_in) ->
      ByCharacter(character.QuestTurnedIn(turn_in:))
    client_message.ItemMove(message: request) ->
      ByCharacter(character.Inventory(inventory.MoveRequested(request:)))
    client_message.ItemSplit(message: request) ->
      ByCharacter(character.Inventory(inventory.SplitRequested(request:)))
    client_message.ItemDelete(message: request) ->
      ByCharacter(character.Inventory(inventory.DeleteRequested(request:)))
    client_message.BagItemToBank(message: request) ->
      ByCharacter(character.Inventory(inventory.BankMoveRequested(request:)))
    client_message.SupplySatchelMoveIn(message: request) ->
      ByCharacter(character.SatchelMove(satchel_move.MoveInAsked(request:)))
    client_message.SupplySatchelMoveOut(message: request) ->
      ByCharacter(character.SatchelMove(satchel_move.MoveOutAsked(request:)))
    client_message.VendorPurchase(message: buy) ->
      ByCharacter(character.Purchase(buy:))
    client_message.TakeLoot(message: take) ->
      ByCharacter(character.LootTake(take:))
    client_message.LootVacuum(..) -> ByCharacter(character.LootVacuum)
    client_message.VendorBuyback(message: back) ->
      ByCharacter(character.BuyBack(back:))
    client_message.VendorSale(message: request) ->
      ByCharacter(character.Sale(vendor_sale.StackAsked(request:)))
    client_message.VendorSellJunk(message: request) ->
      ByCharacter(character.Sale(vendor_sale.JunkAsked(request:)))
    client_message.TradeskillLearn(message: request) ->
      ByCharacter(
        character.TradeskillLearn(
          learn: TradeskillId(request.learn_id),
          replaced: case request.replaced_id {
            0 -> None
            replaced_id -> Some(TradeskillId(replaced_id))
          },
        ),
      )
    client_message.CharacterInfoRequest(message: asked) ->
      ByCharacter(character.Info(asked:))
    client_message.WhoRequest(message: request) ->
      ByCharacter(character.Who(request:))
    client_message.RewardRotationRequest(message: asked) ->
      ByCharacter(character.RewardRotationAsked(
        content_type: asked.content_type,
      ))
    client_message.RewardTrackClaimRequest(message: claim) ->
      ByCharacter(character.RewardTrackClaim(
        reward_id: claim.reward_id,
        choice_index: claim.choice_index,
      ))
    client_message.RandomRollRequest(message: request) ->
      ByCharacter(character.Roll(request:))
    client_message.AmpResetRequest(message: request) ->
      ByCharacter(character.AmpReset(request:))
    client_message.AccountItemTakeRequest(message: request) ->
      ByCharacter(character.AccountItemTake(request:))
    client_message.ChairSitRequest(message: request) ->
      ByCharacter(character.ChairSit(request:))
    client_message.EmoteRequest(message: request) ->
      ByCharacter(character.Emote(request:))
    client_message.FlightPurchaseRequest(message: request) ->
      ByCharacter(character.FlightPurchase(request:))
    client_message.FriendshipAddRequest(message:) ->
      ByCharacter(character.Friendship(asked: friendship.AddByName(message:)))
    client_message.FriendshipRemoveByIdentity(message:) ->
      ByCharacter(
        character.Friendship(asked: friendship.RemoveByIdentity(message:)),
      )
    client_message.FriendshipRemoveByName(message:) ->
      ByCharacter(
        character.Friendship(asked: friendship.RemoveByName(message:)),
      )
    client_message.FriendshipInviteResponse(message:) ->
      ByCharacter(
        character.Friendship(asked: friendship.AnswersInvite(message:)),
      )
    client_message.FriendshipInvitesSeen(message:) ->
      ByCharacter(character.Friendship(asked: friendship.SeesInvites(message:)))
    client_message.FriendshipSetNote(message:) ->
      ByCharacter(character.Friendship(asked: friendship.SetsNote(message:)))
    client_message.FriendshipAddByIdentity(message:) ->
      ByCharacter(
        character.Friendship(asked: friendship.AddsByIdentity(message:)),
      )
    client_message.MailSend(message:) ->
      ByCharacter(character.Mail(asked: mail.Sends(message:)))
    client_message.MailOpen(message:) ->
      ByCharacter(character.Mail(asked: mail.Opens(message:)))
    client_message.MailDelete(message:) ->
      ByCharacter(character.Mail(asked: mail.Deletes(message:)))
    client_message.MailTakeItem(message:) ->
      ByCharacter(character.Mail(asked: mail.TakesItem(message:)))
    client_message.MailTakeCredits(message:) ->
      ByCharacter(character.Mail(asked: mail.TakesCredits(message:)))
    client_message.BugReport(message:) ->
      ByCharacter(character.Report(asked: report.ReportsBug(message:)))
    client_message.Suggestion(message:) ->
      ByCharacter(character.Report(asked: report.Suggests(message:)))
    client_message.PlayerReport(message:) ->
      ByCharacter(character.Report(asked: report.ReportsPlayer(message:)))
    client_message.InputKeySetRequest(message:) ->
      ByCharacter(character.Keys(asked: keys.Requests(message:)))
    client_message.InputKeySet(message:) ->
      ByCharacter(character.Keys(asked: keys.Saves(message:)))
    client_message.InputKeySetSelect(message:) ->
      ByCharacter(character.Keys(asked: keys.Selects(message:)))
    client_message.DailyLoginRewardsRequest(..) ->
      ByCharacter(character.DailyLogin)
    client_message.TitleShowRequest(message:) ->
      ByCharacter(character.TitleShowRequest(title_id: message.title_id))
    client_message.GenericUnlockRequest(message:) ->
      ByCharacter(character.GenericUnlock(request: message))
    client_message.ChallengeChoice(message:) ->
      ByCharacter(character.ChallengeChoice(
        challenge_id: message.challenge_id,
        choice: message.choice,
      ))
    client_message.ItemSalvageRequest(message:) ->
      ByCharacter(character.ItemSalvage(request: message))
    client_message.PathUnlockRequest(message:) ->
      ByCharacter(character.PathUnlock(request: message))
    client_message.PathChangeRequest(message:) ->
      ByCharacter(character.PathChange(request: message))
    client_message.Ping(..)
    | client_message.Pong(..)
    | client_message.CloseNotice(..)
    | client_message.LoginRequest(..)
    | client_message.RealmSelectStart(..)
    | client_message.ClientWrapper(..)
    | client_message.CreateCharacter(..)
    | client_message.ChooseRealm(..)
    | client_message.PremiumLockboxKeyRequest(..)
    | client_message.TakeMeHomeRequest(..) -> Outside
    client_message.GuildInviteResponse(message:) ->
      ByCharacter(character.GuildInviteResponse(response: message))
    client_message.GuildRegister(message:) ->
      ByCharacter(character.GuildRegister(register: message))
    client_message.GuildOperationRequest(message:) ->
      ByCharacter(character.GuildOperation(request: message))
  }
}
