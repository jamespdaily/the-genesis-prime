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
//// genesis_prime/game/movement, `Camp`, `Cast`, `Dashing`), so a feature cannot
//// be given another feature's message.

import genesis_prime/client_connection.{type Undecoded}
import genesis_prime/connection/frame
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
import genesis_prime/message/client_side_interaction_result.{
  type ClientSideInteractionResult,
}
import genesis_prime/message/dash.{type Dash}
import genesis_prime/message/dash_press.{type DashPress}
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
  Dashing(dash: Dashing)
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

/// The messages of the player's dash.
pub type Dashing {
  /// 0x015C, the dash out of a knockdown.
  Knockdown(dash: Dash)
  /// 0x00DE, the dash key press.
  Press(press: DashPress)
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
  let _ = message_id
  let _ = body
  todo as "stub"
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NotDecoded(undecoded:) -> client_connection.describe_undecoded(undecoded:)
    NotTheUnits(message_id:) ->
      frame.message_text(message_id:) <> " is not a message of the unit"
  }
}
