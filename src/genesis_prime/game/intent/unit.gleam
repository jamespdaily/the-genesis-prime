//// What the client asked of the player's unit, read from its bytes into typed
//// values: the movement, the camp, the casts, the dash, the choice of how to come
//// back from death and the choice of an innate. The rules of the unit take
//// these values and never the bytes.
////
//// ```
//// message id and body ─▶ decode ─▶ Intent
////                              └─▶ Refusal: a body the client's reader refuses,
////                                  or a message that is not the unit's
//// ```
////
//// A rule takes the one kind of value it decides (`Movement` for
//// genesis_prime/game/movement, `Camp`, `Cast`), so a feature cannot
//// be given another feature's message.

import genesis_prime/client_connection.{type Undecoded, Undecoded}
import genesis_prime/connection/frame
import genesis_prime/game/dash.{type Kind} as dash_rule
import genesis_prime/message/ability_hold.{type AbilityHold}
import genesis_prime/message/camp_finished.{type CampFinished}
import genesis_prime/message/camp_request.{type CampRequest}
import genesis_prime/message/cancel_cast.{type CancelCast}
import genesis_prime/message/cast_ability.{type CastAbility}
import genesis_prime/message/cast_activate.{type CastActivate}
import genesis_prime/message/cast_objective_ability.{type CastObjectiveAbility}
import genesis_prime/message/choose_resurrection.{type ChooseResurrection}
import genesis_prime/message/client_activate_unit.{type ClientActivateUnit}
import genesis_prime/message/client_control_echoed.{type ClientControlEchoed}
import genesis_prime/message/client_message
import genesis_prime/message/client_side_interaction_result.{
  type ClientSideInteractionResult,
}
import genesis_prime/message/fell_below_floor.{type FellBelowFloor}
import genesis_prime/message/impact_severity.{type ImpactSeverity}
import genesis_prime/message/innate_index_chosen.{type InnateIndexChosen}
import genesis_prime/message/item_use.{type ItemUse}
import genesis_prime/message/move_speed_setting.{type MoveSpeedSetting}
import genesis_prime/message/player_movement.{type PlayerMovement}
import genesis_prime/message/terrain_loaded.{type TerrainLoaded}
import genesis_prime/message/world_entry_options.{type WorldEntryOptions}
import genesis_prime/message/world_zone_changed.{type WorldZoneChanged}

/// A message the unit takes, with what it says.
pub type Intent {
  Moving(movement: Movement)
  Camping(camp: Camp)
  Casting(cast: Cast)
  /// 0x0097, the right-click of a unit.
  Activating(press: CastActivate)
  /// 0x009D, the press of the button a cast-a-spell objective gave the player.
  ShortcutPressed(press: CastObjectiveAbility)
  /// 0x00B3, the use of a unit whose creature has no activate spell.
  UnitActivated(activation: ClientActivateUnit)
  /// 0x0943, the use of an item that casts a spell.
  ItemUsed(request: ItemUse)
  /// 0x015A, the choice of how to come back from death.
  ResurrectionChosen(choice: ChooseResurrection)
  /// 0x016F, the choice of an innate.
  InnateChosen(chosen: InnateIndexChosen)
  /// 0x015C, the dash out of a knockdown, or 0x00DE, the dash key press: both
  /// name a direction.
  Dashing(kind: Kind, direction: Int)
}

/// The messages of the player's movement, which the client sends inside 0x038C.
pub type Movement {
  /// 0x0637, the player's move, or the ghost's while dead.
  PlayerMoved(moves: PlayerMovement)
  /// 0x063A, the world zone changed.
  ZoneChanged(change: WorldZoneChanged)
  /// 0x00D5, the client's world-entry options.
  WorldEntryOptionsSent(options: WorldEntryOptions)
  /// 0x063B, the client's move speed setting.
  SpeedChosen(setting: MoveSpeedSetting)
  /// 0x00F2, the terrain of the zone is loaded.
  TerrainReady(loaded: TerrainLoaded)
  /// 0x00FB, the severity of an impact.
  ImpactSeverityReported(impact: ImpactSeverity)
  /// 0x00FC, the fall below the floor.
  FellBelowFloor(fall: FellBelowFloor)
  /// 0x0635, the echo of the control the server gave.
  ControlEchoed(echoed: ClientControlEchoed)
}

/// The messages of the camp.
pub type Camp {
  /// 0x00BF, the start or the cancel of a camp.
  CampAsked(request: CampRequest)
  /// 0x00C0, the camp is over.
  CampOver(finished: CampFinished)
}

/// The messages of a player's casts.
pub type Cast {
  /// 0x009A, the press of an ability.
  Pressed(press: CastAbility)
  /// 0x04DB, the key or button of an ability goes down or up under the client's
  /// hold-to-continue-casting setting.
  KeyHeld(hold: AbilityHold)
  /// 0x0801, the client ends one of its player's casts.
  Cancelled(cancel: CancelCast)
  /// 0x0805, the client's answer to its client-side interaction of a cast.
  Answered(answer: ClientSideInteractionResult)
}

/// Why a body is not an intent of the unit.
pub type Refusal {
  /// A body the client's own reader would refuse.
  NotDecoded(undecoded: Undecoded)
  /// A message the unit does not take: another owner's, or none the client
  /// sends.
  NotTheUnits(message_id: Int)
}

/// The intent a body holds, read by the reader of the message its id names
/// (`client_message.decode`).
pub fn decode(
  message_id message_id: Int,
  body body: BitArray,
) -> Result(Intent, Refusal) {
  case client_message.decode(message_id:, body:) {
    Error(client_message.UnknownMessage(message_id:)) ->
      Error(NotTheUnits(message_id:))
    Error(client_message.Malformed(message_id:, error:)) ->
      Error(NotDecoded(Undecoded(message_id:, error:)))
    Ok(message) -> intent_of(message:)
  }
}

/// The intent of a message that decoded, or the refusal when the unit does not
/// take it. The messages of the other owners are listed, so a message added to
/// the client's set is a compile error here until its owner is named.
fn intent_of(
  message message: client_message.ClientMessage,
) -> Result(Intent, Refusal) {
  case message {
    client_message.PlayerMovement(message: moves) ->
      Ok(Moving(PlayerMoved(moves:)))
    client_message.WorldZoneChanged(message: change) ->
      Ok(Moving(ZoneChanged(change:)))
    client_message.WorldEntryOptions(message: options) ->
      Ok(Moving(WorldEntryOptionsSent(options:)))
    client_message.MoveSpeedSetting(message: setting) ->
      Ok(Moving(SpeedChosen(setting:)))
    client_message.TerrainLoaded(message: loaded) ->
      Ok(Moving(TerrainReady(loaded:)))
    client_message.ImpactSeverity(message: impact) ->
      Ok(Moving(ImpactSeverityReported(impact:)))
    client_message.FellBelowFloor(message: fall) ->
      Ok(Moving(FellBelowFloor(fall:)))
    client_message.ClientControlEchoed(message: echoed) ->
      Ok(Moving(ControlEchoed(echoed:)))
    client_message.CampRequest(message: request) ->
      Ok(Camping(CampAsked(request:)))
    client_message.CampFinished(message: finished) ->
      Ok(Camping(CampOver(finished:)))
    client_message.CastAbility(message: press) -> Ok(Casting(Pressed(press:)))
    client_message.AbilityHold(message: hold) -> Ok(Casting(KeyHeld(hold:)))
    client_message.CancelCast(message: cancel) ->
      Ok(Casting(Cancelled(cancel:)))
    client_message.ClientSideInteractionResult(message: answer) ->
      Ok(Casting(Answered(answer:)))
    client_message.CastActivate(message: press) -> Ok(Activating(press:))
    client_message.CastObjectiveAbility(message: press) ->
      Ok(ShortcutPressed(press:))
    client_message.ClientActivateUnit(message: activation) ->
      Ok(UnitActivated(activation:))
    client_message.ItemUse(message: request) -> Ok(ItemUsed(request:))
    client_message.ChooseResurrection(message: choice) ->
      Ok(ResurrectionChosen(choice:))
    client_message.InnateIndexChosen(message: chosen) ->
      Ok(InnateChosen(chosen:))
    client_message.Dash(message: dash) ->
      Ok(Dashing(kind: dash_rule.Knockdown, direction: dash.direction))
    client_message.DashPress(message: press) ->
      Ok(Dashing(kind: dash_rule.Press, direction: press.direction))
    client_message.Ping(..)
    | client_message.Pong(..)
    | client_message.CloseNotice(..)
    | client_message.LoginRequest(..)
    | client_message.GameHelloReply(..)
    | client_message.CharacterSelectStart(..)
    | client_message.RealmSelectStart(..)
    | client_message.ClientWrapper(..)
    | client_message.WorldMessage(..)
    | client_message.CreateCharacter(..)
    | client_message.CreateCharacterCarrier(..)
    | client_message.PlayCharacter(..)
    | client_message.DeleteCharacter(..)
    | client_message.RenameCharacter(..)
    | client_message.ChooseRealm(..)
    | client_message.QuestAccept(..)
    | client_message.QuestTurnIn(..)
    | client_message.QuestRetry(..)
    | client_message.QuestAbandon(..)
    | client_message.QuestMention(..)
    | client_message.QuestIgnore(..)
    | client_message.QuestTrack(..)
    | client_message.SendChatLine(..)
    | client_message.SendWhisper(..)
    | client_message.ItemMove(..)
    | client_message.ItemSplit(..)
    | client_message.ItemDelete(..)
    | client_message.ActionSetSave(..)
    | client_message.ReplayLevelUp(..)
    | client_message.WatchdogReport(..)
    | client_message.FrameTimeReport(..)
    | client_message.NetworkReport(..)
    | client_message.GraphicsReport(..)
    | client_message.StatisticEvent(..)
    | client_message.PreGameActivity(..)
    | client_message.ClientOption(..)
    | client_message.ScanbotRequest(..)
    | client_message.OwnAuctionsRequest(..)
    | client_message.OwnCommodityOrdersRequest(..)
    | client_message.CreddExchangeRequest(..)
    | client_message.TradeCancel(..)
    | client_message.InputKeySetRequest(..)
    | client_message.InteractionRequest(..)
    | client_message.DialogResponsesShown(..)
    | client_message.VendorPurchase(..)
    | client_message.VendorSale(..)
    | client_message.VendorBuyback(..)
    | client_message.VendorSellJunk(..) ->
      Error(NotTheUnits(message_id: client_message.message_id(message)))
  }
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NotDecoded(undecoded:) -> client_connection.describe_undecoded(undecoded:)
    NotTheUnits(message_id:) ->
      frame.message_text(message_id:) <> " is not a message of the unit"
  }
}
