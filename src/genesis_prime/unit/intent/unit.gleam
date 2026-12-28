//// What the client asked of the player's unit, read from its bytes into typed
//// values: the movement, the camp, the casts, the dash, the choice of how to come
//// back from death and the choice of an innate. The rules of the unit take
//// these values and never the bytes.
////
//// The values are made by `genesis_prime/connection/intent`, which reads a message's
//// bytes and holds the one list of who takes each message.
////
//// A rule takes the one kind of value it decides (`Movement` for
//// genesis_prime/unit/movement/movement, `Camp`, `Cast`), so a feature cannot
//// be given another feature's message.

import genesis_prime/data/message/ability_hold.{type AbilityHold}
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
import genesis_prime/data/message/choose_resurrection.{type ChooseResurrection}
import genesis_prime/data/message/client_activate_unit.{type ClientActivateUnit}
import genesis_prime/data/message/client_control_echoed.{
  type ClientControlEchoed,
}
import genesis_prime/data/message/client_default_attack.{
  type ClientDefaultAttack,
}
import genesis_prime/data/message/client_set_target.{type ClientSetTarget}
import genesis_prime/data/message/client_side_interaction_result.{
  type ClientSideInteractionResult,
}
import genesis_prime/data/message/combat_log_flag.{type CombatLogFlag}
import genesis_prime/data/message/combat_log_kinds.{type CombatLogKinds}
import genesis_prime/data/message/fell_below_floor.{type FellBelowFloor}
import genesis_prime/data/message/impact_severity.{type ImpactSeverity}
import genesis_prime/data/message/innate_index_chosen.{type InnateIndexChosen}
import genesis_prime/data/message/instance_reset_request.{
  type InstanceResetRequest,
}
import genesis_prime/data/message/instance_settings_chosen.{
  type InstanceSettingsChosen,
}
import genesis_prime/data/message/item_use.{type ItemUse}
import genesis_prime/data/message/move_speed_setting.{type MoveSpeedSetting}
import genesis_prime/data/message/pet_button_pressed.{type PetButtonPressed}
import genesis_prime/data/message/pet_command_pressed.{type PetCommandPressed}
import genesis_prime/data/message/pet_stance_chosen.{type PetStanceChosen}
import genesis_prime/data/message/player_movement.{type PlayerMovement}
import genesis_prime/data/message/rapid_transport_request.{
  type RapidTransportRequest,
}
import genesis_prime/data/message/replay_level_up.{type ReplayLevelUp}
import genesis_prime/data/message/sprint.{type Sprint}
import genesis_prime/data/message/stuck_recall.{type StuckRecall}
import genesis_prime/data/message/terrain_loaded.{type TerrainLoaded}
import genesis_prime/data/message/toggle_weapons.{type ToggleWeapons}
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_craft.{type TradeskillCraft}
import genesis_prime/data/message/tradeskill_grid_finish.{
  type TradeskillGridFinish,
}
import genesis_prime/data/message/vanity_pet_request.{type VanityPetRequest}
import genesis_prime/data/message/world_entry_options.{type WorldEntryOptions}
import genesis_prime/data/message/world_zone_changed.{type WorldZoneChanged}

/// Which message the client sent a dash in: both are paid by the same rule.
pub type Kind {
  /// 0x00DE, the ordinary dash press.
  Press
  /// 0x015C, the dash out of a knockdown.
  Knockdown
}

/// A message the unit takes, with what it says.
pub type Intent {
  Moving(movement: Movement)
  Camping(camp: Camp)
  Casting(cast: Cast)
  /// 0x0097, the right-click of a unit.
  Activating(press: CastActivate)
  /// 0x0098, the right-click of a Transmat Terminal, the client's cast of the bind spell.
  Binding(press: CastBindPoint)
  /// 0x0831, the press of a recall button of the Stuck window, the client's cast of the
  /// recall spell.
  Recalling(press: StuckRecall)
  /// 0x0141, the press of a rapid transport to a taxi node, the client's cast of the
  /// transport spell.
  RapidTransporting(press: RapidTransportRequest)
  /// 0x0852, the press of Craft for a plain recipe at a station, the client's cast of the craft
  /// spell.
  Crafting(press: TradeskillCraft)
  /// 0x0850, the finish of the current grid craft, the client's cast of the craft spell.
  GridFinishing(press: TradeskillGridFinish)
  /// 0x084F, the finish of the current circuit craft, the client's cast of the craft spell.
  CircuitFinishing(press: TradeskillCircuitFinish)
  /// 0x009D, the press of the button a cast-a-spell objective gave the player.
  ShortcutPressed(press: CastObjectiveAbility)
  /// 0x0096, the press of a button of a bar that places its spell on the ground.
  BarShortcutPressed(press: CastBarShortcut)
  /// 0x082F, the ask to summon or dismiss a vanity pet.
  PetAsked(request: VanityPetRequest)
  /// 0x01AF, the ask to get off a mount. It carries no field.
  RideLeaveAsked
  /// 0x00EC, the challenge of the player's target to a duel. It carries no field.
  DuelRequested
  /// 0x00E9, the no to the challenge made to the player. It carries no field.
  DuelDeclined
  /// 0x00E8, the yes to a challenge. It carries no field.
  DuelAccepted
  /// 0x00EA, the give-up of the duel in progress. It carries no field.
  DuelForfeited
  /// 0x068E, the choice of a pet's stance.
  PetStancePicked(choice: PetStanceChosen)
  /// 0x0073, the press of a pet command button.
  PetCommanded(press: PetCommandPressed)
  /// 0x068A, the press of one pet's own command button.
  PetButtonUsed(press: PetButtonPressed)
  /// 0x00B3, the use of a unit whose creature has no activate spell.
  UnitActivated(activation: ClientActivateUnit)
  /// 0x0185, the client's change of the player's target: the unit id, 0 for none.
  TargetChosen(chosen: ClientSetTarget)
  /// 0x0943, the use of an item that casts a spell.
  ItemUsed(request: ItemUse)
  /// 0x07A5, the request for the fanfare of a level: it reads only the player's level, which
  /// is the unit's stat 10, and a cast answers it.
  LevelReplayed(asked: ReplayLevelUp)
  /// 0x015A, the choice of how to come back from death.
  ResurrectionChosen(choice: ChooseResurrection)
  /// 0x016F, the choice of an innate.
  InnateChosen(chosen: InnateIndexChosen)
  /// 0x015C, the dash out of a knockdown, or 0x00DE, the dash key press: both
  /// name a direction.
  Dashing(kind: Kind, direction: Int)
  /// 0x017E, the sprint key's start or stop.
  Sprinting(sprint: Sprint)
  /// 0x0177, the weapons toggle key: 1 sheathes the weapon, 0 draws it.
  ToggledWeapons(toggle: ToggleWeapons)
  /// 0x0163, Enter in the dialog a dungeon's entrance showed.
  PortalChosen(choice: InstanceSettingsChosen)
  /// 0x00D2, that dialog was closed: a Reset or a late answer no longer counts for it.
  PortalDialogClosed
  /// The Reset button of the instance dialog (0x0153).
  PortalReset(choice: InstanceResetRequest)
}

/// The messages of the player's movement, which the client sends inside 0x038C.
pub type Movement {
  /// 0x0637, the player's move, or the ghost's while dead.
  PlayerMoved(moves: PlayerMovement)
  /// 0x063A, the world zone changed.
  ZoneChanged(change: WorldZoneChanged)
  /// 0x00D5, the client's world-entry options.
  WorldEntryOptionsSent(options: WorldEntryOptions)
  /// 0x0248, the client's combat log option that hides other players.
  CombatLogFlagSent(flag: CombatLogFlag)
  /// 0x0249, the client's combat log option kinds.
  CombatLogKindsSent(kinds: CombatLogKinds)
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
  /// 0x009B, the press of an ability at a point placed on the ground.
  PressedAtPoint(press: CastAbilityAtPoint)
  /// 0x04DB, the key or button of an ability goes down or up under the client's
  /// hold-to-continue-casting setting.
  KeyHeld(hold: AbilityHold)
  /// 0x00E3, the client's auto-attack press: the class's primary attack at the held target.
  DefaultAttack(attack: ClientDefaultAttack)
  /// 0x0801, the client ends one of its player's casts.
  Cancelled(cancel: CancelCast)
  /// 0x0802, the client's click on a buff icon: the cast whose aura the player ends.
  BuffCancelled(cancel: CancelBuff)
  /// 0x0805, the client's answer to its client-side interaction of a cast.
  Answered(answer: ClientSideInteractionResult)
}
