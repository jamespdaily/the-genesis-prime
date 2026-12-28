//// The unit's intents (`genesis_prime/unit/intent/unit`): the body of each
//// message the unit takes decodes to its intent, and the same body cut one byte
//// short is refused under that message's own id. Expected values come from these
//// places.
//// - The intent of each row is the one the routing table (`genesis_prime/link/routing`)
////   gives the message's feature: the table's ids of the unit are exactly the
////   rows here, and the table's feature names the kind of message.
//// - Each body is the generated encoder's of the row's record, whose layouts
////   `wire_client_message_test` checks against the bytes the client sent
////   (every message the client sent in the recordings encodes back to its body);
////   the row's record is written out here and is not taken from the decoder.
//// - The reader of the client stops with 0x80070026 when a body ends inside a
////   field (`character_message_vector_test`), so a body cut short is refused,
////   except where the body is empty (a row says so).

import connection/intent_support
import genesis_prime/connection/intent
import genesis_prime/data/message/ability_hold.{AbilityHold}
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
import genesis_prime/data/message/choose_resurrection.{ChooseResurrection}
import genesis_prime/data/message/client_activate_unit.{ClientActivateUnit}
import genesis_prime/data/message/client_control_echoed.{ClientControlEchoed}
import genesis_prime/data/message/client_default_attack.{ClientDefaultAttack}
import genesis_prime/data/message/client_set_target.{ClientSetTarget}
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/combat_log_flag.{CombatLogFlag}
import genesis_prime/data/message/combat_log_kinds.{CombatLogKinds}
import genesis_prime/data/message/dash.{Dash}
import genesis_prime/data/message/dash_press.{DashPress}
import genesis_prime/data/message/duel_accept.{DuelAccept}
import genesis_prime/data/message/duel_decline.{DuelDecline}
import genesis_prime/data/message/duel_forfeit.{DuelForfeit}
import genesis_prime/data/message/duel_request.{DuelRequest}
import genesis_prime/data/message/fell_below_floor.{FellBelowFloor}
import genesis_prime/data/message/impact_severity.{ImpactSeverity}
import genesis_prime/data/message/innate_index_chosen.{InnateIndexChosen}
import genesis_prime/data/message/instance_reset_request.{InstanceResetRequest}
import genesis_prime/data/message/instance_settings_chosen.{
  InstanceSettingsChosen,
}
import genesis_prime/data/message/instance_settings_closed.{
  InstanceSettingsClosed,
}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_use.{ItemUse}
import genesis_prime/data/message/leave_ride_request.{LeaveRideRequest}
import genesis_prime/data/message/move_speed_setting.{MoveSpeedSetting}
import genesis_prime/data/message/pet_button_pressed.{PetButtonPressed}
import genesis_prime/data/message/pet_command_pressed.{PetCommandPressed}
import genesis_prime/data/message/pet_stance_chosen.{PetStanceChosen}
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/message/rapid_transport_request.{RapidTransportRequest}
import genesis_prime/data/message/recall_action.{RecallBind}
import genesis_prime/data/message/replay_level_up.{ReplayLevelUp}
import genesis_prime/data/message/sprint.{Sprint}
import genesis_prime/data/message/stuck_recall.{StuckRecall}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/toggle_weapons.{ToggleWeapons}
import genesis_prime/data/message/tradeskill_circuit_finish.{
  TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_craft.{TradeskillCraft}
import genesis_prime/data/message/tradeskill_grid_finish.{TradeskillGridFinish}
import genesis_prime/data/message/vanity_pet_request.{VanityPetRequest}
import genesis_prime/data/message/world_entry_options.{WorldEntryOptions}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/link/routing.{InsideWorldMessage}
import genesis_prime/unit/intent/unit
import gleam/int
import gleam/list
import gleam/result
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
    expected: unit.Intent,
    cut: Cut,
    why: String,
  )
}

/// A row whose body is the generated encoder's of the record the intent holds.
fn row(
  message_id message_id: Int,
  encoded encoded: Result(BitArray, error),
  expected expected: unit.Intent,
  why why: String,
) -> Row {
  let assert Ok(body) = encoded as "the row's record encodes"
  Row(
    message_id:,
    body:,
    expected:,
    cut: case body {
      <<>> -> NothingToCut
      _ -> Refused
    },
    why:,
  )
}

fn rows() -> List(Row) {
  let moves = PlayerMovement(client_clock: 1000, commands: [])
  let zone = WorldZoneChanged(old_world_zone_id: 1, new_world_zone_id: 2)
  let options =
    WorldEntryOptions(
      input_flags: 1,
      combat_log_hides_other_players: 0,
      combat_log_hidden_kinds: 0,
    )
  let flag = CombatLogFlag(hides_other_players: 1)
  let kinds = CombatLogKinds(hidden_kinds: 0x2001)
  let speed = MoveSpeedSetting(move_speed: 1)
  let terrain = TerrainLoaded(world_zone_id: 5)
  let impact = ImpactSeverity(impact_severity: 2)
  let fall = FellBelowFloor(no_ground: 1, camera_x: 2, camera_y: 3, camera_z: 4)
  let echoed = ClientControlEchoed(echo_value: 7)
  let camp = CampRequest(start: 1)
  let press =
    CastAbility(client_cast_id: 3, bag_index: 1, target_unit_id: 9, press: 1)
  let placed =
    CastAbilityAtPoint(
      client_cast_id: 3,
      bag_index: 1,
      x: 0x3FC00000,
      y: 0xC0100000,
      z: 0x40400000,
    )
  let hold = AbilityHold(bag_index: 1, target_unit_id: 9, held: 1)
  let cancel =
    CancelCast(
      cast_id: 3,
      reason: cast_result.UnableToCreateSpell,
      cancelled: 1,
    )
  let answer =
    ClientSideInteractionResult(
      cast_id: 3,
      result: interaction_result.Succeeded,
      spell4_base_id_plus_one: 12,
    )
  let activate = CastActivate(client_cast_id: 4, target_unit_id: 9)
  let bind = CastBindPoint(client_cast_id: 5, target_unit_id: 10)
  let recall = StuckRecall(action: RecallBind, client_cast_id: 6)
  let transport = RapidTransportRequest(taxi_node_id: 195, client_cast_id: 8)
  let craft =
    TradeskillCraft(
      client_cast_id: 7,
      station_unit_id: 0x12346,
      schematic_id: 1243,
      count: 1,
    )
  let circuit_finish =
    TradeskillCircuitFinish(
      client_cast_id: 7,
      station_unit_id: 5000,
      schematic_id: 5617,
      property_word: 0x0100000000002321,
      core_item2_id: 84_107,
      split_step: 0,
      charges: [0, 0, 0, 0, 0],
    )
  let grid_finish =
    TradeskillGridFinish(
      client_cast_id: 7,
      station_unit_id: 0x12346,
      schematic_id: 272,
    )
  let shortcut =
    CastObjectiveAbility(
      client_cast_id: 5,
      spell4_id: 11,
      target_unit_id: 9,
      position_x: 1,
      position_y: 2,
      position_z: 3,
    )
  let used = ClientActivateUnit(unit_id: 9)
  let item =
    ItemUse(
      client_cast_id: 6,
      item: ItemPlace(location: 1, bag_index: 2),
      target_unit_id: 9,
      second_item: ItemPlace(location: 0, bag_index: 0),
      position_x: 1,
      position_y: 2,
      position_z: 3,
    )
  let resurrection =
    ChooseResurrection(unit_id: 9, choice: 1, caster_unit_id: 0)
  let innate = InnateIndexChosen(innate_index: 0)
  let portal_answer =
    InstanceSettingsChosen(unit_id: 9, difficulty: 0, prime_level: 0, flags: 0)
  let replay = ReplayLevelUp(level: 7)
  [
    row(
      message_id: 0x07A5,
      encoded: replay_level_up.encode(replay),
      expected: unit.LevelReplayed(replay),
      why: "0x07A5 is the request for the fanfare of a level 7: it reads the unit's stat 10 (part 7a1)",
    ),
    row(
      message_id: 0x0637,
      encoded: player_movement.encode(moves),
      expected: unit.Moving(unit.PlayerMoved(moves)),
      why: "0x0637 is the player's move",
    ),
    row(
      message_id: 0x063A,
      encoded: world_zone_changed.encode(zone),
      expected: unit.Moving(unit.ZoneChanged(zone)),
      why: "0x063A is the world zone changed",
    ),
    row(
      message_id: 0x00D5,
      encoded: world_entry_options.encode(options),
      expected: unit.Moving(unit.WorldEntryOptionsSent(options)),
      why: "0x00D5 is the client's world-entry options",
    ),
    row(
      message_id: 0x0248,
      encoded: combat_log_flag.encode(flag),
      expected: unit.Moving(unit.CombatLogFlagSent(flag)),
      why: "0x0248 is the client's combat log flag",
    ),
    row(
      message_id: 0x0249,
      encoded: combat_log_kinds.encode(kinds),
      expected: unit.Moving(unit.CombatLogKindsSent(kinds)),
      why: "0x0249 is the client's combat log kind word",
    ),
    row(
      message_id: 0x063B,
      encoded: move_speed_setting.encode(speed),
      expected: unit.Moving(unit.SpeedChosen(speed)),
      why: "0x063B is the move speed setting",
    ),
    row(
      message_id: 0x00F2,
      encoded: terrain_loaded.encode(terrain),
      expected: unit.Moving(unit.TerrainReady(terrain)),
      why: "0x00F2 is the terrain loaded",
    ),
    row(
      message_id: 0x00FB,
      encoded: impact_severity.encode(impact),
      expected: unit.Moving(unit.ImpactSeverityReported(impact)),
      why: "0x00FB is the impact severity",
    ),
    row(
      message_id: 0x00FC,
      encoded: fell_below_floor.encode(fall),
      expected: unit.Moving(unit.FellBelowFloor(fall)),
      why: "0x00FC is the fall below the floor",
    ),
    row(
      message_id: 0x0635,
      encoded: client_control_echoed.encode(echoed),
      expected: unit.Moving(unit.ControlEchoed(echoed)),
      why: "0x0635 is the echo of the control",
    ),
    row(
      message_id: 0x00BF,
      encoded: camp_request.encode(camp),
      expected: unit.Camping(unit.CampAsked(camp)),
      why: "0x00BF is the start or cancel of a camp",
    ),
    row(
      message_id: 0x00C0,
      encoded: camp_finished.encode(CampFinished),
      expected: unit.Camping(unit.CampOver(CampFinished)),
      why: "0x00C0 is the end of a camp, with an empty body",
    ),
    row(
      message_id: 0x009A,
      encoded: cast_ability.encode(press),
      expected: unit.Casting(unit.Pressed(press)),
      why: "0x009A is the press of an ability",
    ),
    row(
      message_id: 0x009B,
      encoded: cast_ability_at_point.encode(placed),
      expected: unit.Casting(unit.PressedAtPoint(placed)),
      why: "0x009B is the press of an ability at a point on the ground",
    ),
    // The pet bar's messages: the client writes them and the server only reads them, so
    // their bodies are written here by the widths of `opcode.0x96`, `opcode.0x73`,
    // `opcode.0x68a` and `opcode.0x68e`.
    row(
      message_id: 0x0096,
      encoded: Ok(<<3, 0, 0, 0, 0x13, 0:size(128)>>),
      expected: unit.BarShortcutPressed(CastBarShortcut(
        client_cast_id: 3,
        slot: 3,
        bar: 1,
        target_unit_id: 0,
        x: 0,
        y: 0,
        z: 0,
      )),
      why: "0x0096 is the press of a pet bar button that places its spell",
    ),
    row(
      message_id: 0x01AF,
      encoded: leave_ride_request.encode(LeaveRideRequest),
      expected: unit.RideLeaveAsked,
      why: "0x01AF is the ask to get off a mount, with no field",
    ),
    row(
      message_id: 0x00EC,
      encoded: duel_request.encode(DuelRequest),
      expected: unit.DuelRequested,
      why: "0x00EC is the challenge of the player's target to a duel, with no field",
    ),
    row(
      message_id: 0x00E9,
      encoded: duel_decline.encode(DuelDecline),
      expected: unit.DuelDeclined,
      why: "0x00E9 is the no to a challenge, with no field",
    ),
    row(
      message_id: 0x00E8,
      encoded: duel_accept.encode(DuelAccept),
      expected: unit.DuelAccepted,
      why: "0x00E8 is the yes to a challenge, with no field",
    ),
    row(
      message_id: 0x00EA,
      encoded: duel_forfeit.encode(DuelForfeit),
      expected: unit.DuelForfeited,
      why: "0x00EA is the give-up of a duel, with no field",
    ),
    row(
      message_id: 0x082F,
      encoded: vanity_pet_request.encode(VanityPetRequest(
        spell4_base_id: 54_313,
      )),
      expected: unit.PetAsked(request: VanityPetRequest(spell4_base_id: 54_313)),
      why: "0x082F asks for the vanity pet of a Spell4Base, or its dismissal",
    ),
    row(
      message_id: 0x0073,
      encoded: Ok(<<1:32-little, 2:32-little>>),
      expected: unit.PetCommanded(PetCommandPressed(bar: 1, slot: 2)),
      why: "0x0073 is the press of a pet command button",
    ),
    row(
      message_id: 0x068A,
      encoded: Ok(<<2:32-little, 0:32-little>>),
      expected: unit.PetButtonUsed(PetButtonPressed(bar: 2, slot: 0)),
      why: "0x068A is the press of one pet's own button",
    ),
    row(
      message_id: 0x068E,
      encoded: Ok(<<9:32-little, 0x10>>),
      expected: unit.PetStancePicked(PetStanceChosen(unit_id: 9, stance: 0x10)),
      why: "0x068E is a stance picked for a pet",
    ),
    row(
      message_id: 0x04DB,
      encoded: ability_hold.encode(hold),
      expected: unit.Casting(unit.KeyHeld(hold)),
      why: "0x04DB is the hold of an ability's key",
    ),
    row(
      message_id: 0x00E3,
      encoded: client_default_attack.encode(ClientDefaultAttack(
        button_pressed: 1,
      )),
      expected: unit.Casting(
        unit.DefaultAttack(ClientDefaultAttack(button_pressed: 1)),
      ),
      why: "0x00E3 with the bit 1 is the press of the auto-attack, which the unit casts",
    ),
    row(
      message_id: 0x00E3,
      encoded: client_default_attack.encode(ClientDefaultAttack(
        button_pressed: 0,
      )),
      expected: unit.Casting(
        unit.DefaultAttack(ClientDefaultAttack(button_pressed: 0)),
      ),
      why: "0x00E3 with the bit 0 is the same press: the bit is read and ignored",
    ),
    row(
      message_id: 0x0801,
      encoded: cancel_cast.encode(cancel),
      expected: unit.Casting(unit.Cancelled(cancel)),
      why: "0x0801 is the cancel of a cast",
    ),
    row(
      message_id: 0x0802,
      encoded: cancel_buff.encode(CancelBuff(cast_id: 2_147_485_752)),
      expected: unit.Casting(
        unit.BuffCancelled(CancelBuff(cast_id: 2_147_485_752)),
      ),
      why: "0x0802 is the click on a buff icon",
    ),
    row(
      message_id: 0x0805,
      encoded: client_side_interaction_result.encode(answer),
      expected: unit.Casting(unit.Answered(answer)),
      why: "0x0805 is the answer to a client-side interaction",
    ),
    row(
      message_id: 0x0097,
      encoded: cast_activate.encode(activate),
      expected: unit.Activating(activate),
      why: "0x0097 is the right-click of a unit",
    ),
    row(
      message_id: 0x0098,
      encoded: cast_bind_point.encode(bind),
      expected: unit.Binding(bind),
      why: "0x0098 is the right-click of a bind point",
    ),
    row(
      message_id: 0x0831,
      encoded: stuck_recall.encode(recall),
      expected: unit.Recalling(recall),
      why: "0x0831 is the press of a recall button of the Stuck window",
    ),
    row(
      message_id: 0x0141,
      encoded: rapid_transport_request.encode(transport),
      expected: unit.RapidTransporting(transport),
      why: "0x0141 is the press of a rapid transport node of the taxi map",
    ),
    row(
      message_id: 0x0852,
      encoded: tradeskill_craft.encode(craft),
      expected: unit.Crafting(craft),
      why: "0x0852 is the press of Craft for a plain recipe at a station",
    ),
    row(
      message_id: 0x0850,
      encoded: tradeskill_grid_finish.encode(grid_finish),
      expected: unit.GridFinishing(grid_finish),
      why: "0x0850 is the finish of the grid craft held, at a station",
    ),
    row(
      message_id: 0x084F,
      encoded: tradeskill_circuit_finish.encode(circuit_finish),
      expected: unit.CircuitFinishing(circuit_finish),
      why: "0x084F is the finish of the circuit craft held, at a station",
    ),
    row(
      message_id: 0x009D,
      encoded: cast_objective_ability.encode(shortcut),
      expected: unit.ShortcutPressed(shortcut),
      why: "0x009D is the press of an objective's button",
    ),
    row(
      message_id: 0x00B3,
      encoded: client_activate_unit.encode(used),
      expected: unit.UnitActivated(used),
      why: "0x00B3 is the use of a unit with no activate spell",
    ),
    row(
      message_id: 0x0185,
      encoded: client_set_target.encode(ClientSetTarget(unit_id: 546)),
      expected: unit.TargetChosen(ClientSetTarget(unit_id: 546)),
      why: "0x0185 is the player's choice of the unit 546 as the target",
    ),
    row(
      message_id: 0x0185,
      encoded: client_set_target.encode(ClientSetTarget(unit_id: 0)),
      expected: unit.TargetChosen(ClientSetTarget(unit_id: 0)),
      why: "0x0185 with the unit 0 is the clear of the target",
    ),
    row(
      message_id: 0x0943,
      encoded: item_use.encode(item),
      expected: unit.ItemUsed(item),
      why: "0x0943 is the use of an item",
    ),
    row(
      message_id: 0x015A,
      encoded: choose_resurrection.encode(resurrection),
      expected: unit.ResurrectionChosen(resurrection),
      why: "0x015A is the choice of a resurrection",
    ),
    row(
      message_id: 0x016F,
      encoded: innate_index_chosen.encode(innate),
      expected: unit.InnateChosen(innate),
      why: "0x016F is the choice of an innate",
    ),
    row(
      message_id: 0x015C,
      encoded: dash.encode(Dash(direction: 1)),
      expected: unit.Dashing(kind: unit.Knockdown, direction: 1),
      why: "0x015C is the dash out of a knockdown",
    ),
    row(
      message_id: 0x00DE,
      encoded: dash_press.encode(DashPress(direction: 2)),
      expected: unit.Dashing(kind: unit.Press, direction: 2),
      why: "0x00DE is the dash key press",
    ),
    row(
      message_id: 0x017E,
      encoded: sprint.encode(Sprint(start: 1)),
      expected: unit.Sprinting(sprint: Sprint(start: 1)),
      why: "0x017E is the sprint key",
    ),
    row(
      message_id: 0x0177,
      encoded: toggle_weapons.encode(ToggleWeapons(sheathe: 1)),
      expected: unit.ToggledWeapons(toggle: ToggleWeapons(sheathe: 1)),
      why: "0x0177 is the weapons toggle, bit 1 sheathes",
    ),
    row(
      message_id: 0x0177,
      encoded: toggle_weapons.encode(ToggleWeapons(sheathe: 0)),
      expected: unit.ToggledWeapons(toggle: ToggleWeapons(sheathe: 0)),
      why: "0x0177 is the weapons toggle, bit 0 draws",
    ),
    row(
      message_id: 0x0163,
      encoded: instance_settings_chosen.encode(portal_answer),
      expected: unit.PortalChosen(choice: portal_answer),
      why: "0x0163 is Enter in the dialog of a dungeon's entrance",
    ),
    row(
      message_id: 0x00D2,
      encoded: instance_settings_closed.encode(InstanceSettingsClosed(
        unit_id: 9,
      )),
      expected: unit.PortalDialogClosed,
      why: "0x00D2 is the close of that dialog",
    ),
    row(
      message_id: 0x0153,
      encoded: instance_reset_request.encode(InstanceResetRequest(unit_id: 9)),
      expected: unit.PortalReset(choice: InstanceResetRequest(unit_id: 9)),
      why: "0x0153 is the Reset button of that dialog (opcode.0x153)",
    ),
  ]
}

pub fn every_row_of_the_routing_table_the_unit_owns_decodes_to_its_intent_or_is_refused_by_its_own_id_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(rows(), fn(row) {
    let named = "0x" <> int.to_base16(row.message_id) <> ": " <> row.why
    assert intent.for_unit(message_id: row.message_id, body: row.body)
      == Ok(row.expected)
      as { named <> " decodes to the row's intent" }
    case row.cut {
      NothingToCut -> Nil
      Refused -> {
        assert intent_support.refused_as_undecoded(
          outcome: intent.for_unit(
            message_id: row.message_id,
            body: intent_support.cut_short(row.body),
          ),
          message_id: row.message_id,
        )
          as { named <> " cut short is refused under its own id" }
      }
    }
  })
  // The rows are the table's rows of the unit, no more and no fewer; a message
  // with two bodies (0x0185 names a unit, or 0 for none) has two rows.
  let owned =
    routing.message_ids(arrival: InsideWorldMessage)
    |> list.filter(fn(message_id) {
      result.map(
        routing.placed(arrival: InsideWorldMessage, message_id:),
        fn(routed) { routed.owner },
      )
      == Ok(routing.Unit)
    })
    |> list.sort(int.compare)
  assert owned
    == list.map(rows(), fn(row) { row.message_id })
    |> list.unique
    |> list.sort(int.compare)
    as "the unit's rows of the routing table are the rows of this test (a message with two bodies has two rows here and one in the table)"
}

/// The click on a buff icon is the unit's cast intent, taken from the body the client's
/// writer gives (`opcode.0x802`), and a body of the wrong length ends the connection.
pub fn intent_cancel_buff_test() -> Nil {
  use <- owned_test.run(5000)
  assert intent.for_unit(message_id: 0x0802, body: <<0x38, 0x08, 0x00, 0x80>>)
    == Ok(
      unit.Casting(
        unit.BuffCancelled(cancel: CancelBuff(cast_id: 2_147_485_752)),
      ),
    )
    as "message 0x0802 is the unit's cast intent, which names the cast"
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_unit(message_id: 0x0802, body: <<0x38, 0x08, 0x00>>),
    message_id: 0x0802,
  )
    as "a body that ends inside the u32 is refused under its own id"
}
