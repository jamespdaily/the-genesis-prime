//// The unit's intents (`genesis_prime/game/intent/unit`): the body of each
//// message the unit takes decodes to its intent, and the same body cut one byte
//// short is refused under that message's own id. Expected values come from these
//// places.
//// - The intent of each row is the one the routing table (`genesis_prime/game/routing`)
////   gives the message's feature: the table's ids of the unit are exactly the
////   rows here, and the table's feature names the kind of message.
//// - Each body is the generated encoder's of the row's record, whose layouts
////   `wire_client_message_test` checks against the bytes the client sent
////   (every message the client sent in the recordings encodes back to its body);
////   the row's record is written out here and is not taken from the decoder.
//// - The reader of the client stops with 0x80070026 when a body ends inside a
////   field (`character_message_vector_test`), so a body cut short is refused,
////   except where the body is empty (a row says so).

import genesis_prime/game/intent/unit
import genesis_prime/game/routing.{InsideWorldMessage}
import genesis_prime/message/ability_hold.{AbilityHold}
import genesis_prime/message/camp_finished.{CampFinished}
import genesis_prime/message/camp_request.{CampRequest}
import genesis_prime/message/cancel_cast.{CancelCast}
import genesis_prime/message/cast_ability.{CastAbility}
import genesis_prime/message/cast_activate.{CastActivate}
import genesis_prime/message/cast_objective_ability.{CastObjectiveAbility}
import genesis_prime/message/cast_result
import genesis_prime/message/choose_resurrection.{ChooseResurrection}
import genesis_prime/message/client_activate_unit.{ClientActivateUnit}
import genesis_prime/message/client_control_echoed.{ClientControlEchoed}
import genesis_prime/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/message/dash.{Dash}
import genesis_prime/message/dash_press.{DashPress}
import genesis_prime/message/fell_below_floor.{FellBelowFloor}
import genesis_prime/message/impact_severity.{ImpactSeverity}
import genesis_prime/message/innate_index_chosen.{InnateIndexChosen}
import genesis_prime/message/interaction_result
import genesis_prime/message/item_place.{ItemPlace}
import genesis_prime/message/item_use.{ItemUse}
import genesis_prime/message/move_speed_setting.{MoveSpeedSetting}
import genesis_prime/message/player_movement.{PlayerMovement}
import genesis_prime/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/message/world_entry_options.{WorldEntryOptions}
import genesis_prime/message/world_zone_changed.{WorldZoneChanged}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import owned_test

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
  let speed = MoveSpeedSetting(move_speed: 1)
  let terrain = TerrainLoaded(world_zone_id: 5)
  let impact = ImpactSeverity(impact_severity: 2)
  let fall = FellBelowFloor(no_ground: 1, camera_x: 2, camera_y: 3, camera_z: 4)
  let echoed = ClientControlEchoed(echo_value: 7)
  let camp = CampRequest(start: 1)
  let press =
    CastAbility(client_cast_id: 3, bag_index: 1, target_unit_id: 9, press: 1)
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
  [
    row(
      0x0637,
      player_movement.encode(moves),
      unit.Moving(unit.PlayerMoved(moves)),
      "0x0637 is the player's move",
    ),
    row(
      0x063A,
      world_zone_changed.encode(zone),
      unit.Moving(unit.ZoneChanged(zone)),
      "0x063A is the world zone changed",
    ),
    row(
      0x00D5,
      world_entry_options.encode(options),
      unit.Moving(unit.WorldEntryOptionsSent(options)),
      "0x00D5 is the client's world-entry options",
    ),
    row(
      0x063B,
      move_speed_setting.encode(speed),
      unit.Moving(unit.SpeedChosen(speed)),
      "0x063B is the move speed setting",
    ),
    row(
      0x00F2,
      terrain_loaded.encode(terrain),
      unit.Moving(unit.TerrainReady(terrain)),
      "0x00F2 is the terrain loaded",
    ),
    row(
      0x00FB,
      impact_severity.encode(impact),
      unit.Moving(unit.ImpactSeverityReported(impact)),
      "0x00FB is the impact severity",
    ),
    row(
      0x00FC,
      fell_below_floor.encode(fall),
      unit.Moving(unit.FellBelowFloor(fall)),
      "0x00FC is the fall below the floor",
    ),
    row(
      0x0635,
      client_control_echoed.encode(echoed),
      unit.Moving(unit.ControlEchoed(echoed)),
      "0x0635 is the echo of the control",
    ),
    row(
      0x00BF,
      camp_request.encode(camp),
      unit.Camping(unit.CampAsked(camp)),
      "0x00BF is the start or cancel of a camp",
    ),
    row(
      0x00C0,
      camp_finished.encode(CampFinished),
      unit.Camping(unit.CampOver(CampFinished)),
      "0x00C0 is the end of a camp, with an empty body",
    ),
    row(
      0x009A,
      cast_ability.encode(press),
      unit.Casting(unit.Pressed(press)),
      "0x009A is the press of an ability",
    ),
    row(
      0x04DB,
      ability_hold.encode(hold),
      unit.Casting(unit.KeyHeld(hold)),
      "0x04DB is the hold of an ability's key",
    ),
    row(
      0x0801,
      cancel_cast.encode(cancel),
      unit.Casting(unit.Cancelled(cancel)),
      "0x0801 is the cancel of a cast",
    ),
    row(
      0x0805,
      client_side_interaction_result.encode(answer),
      unit.Casting(unit.Answered(answer)),
      "0x0805 is the answer to a client-side interaction",
    ),
    row(
      0x0097,
      cast_activate.encode(activate),
      unit.Activating(activate),
      "0x0097 is the right-click of a unit",
    ),
    row(
      0x009D,
      cast_objective_ability.encode(shortcut),
      unit.ShortcutPressed(shortcut),
      "0x009D is the press of an objective's button",
    ),
    row(
      0x00B3,
      client_activate_unit.encode(used),
      unit.UnitActivated(used),
      "0x00B3 is the use of a unit with no activate spell",
    ),
    row(
      0x0943,
      item_use.encode(item),
      unit.ItemUsed(item),
      "0x0943 is the use of an item",
    ),
    row(
      0x015A,
      choose_resurrection.encode(resurrection),
      unit.ResurrectionChosen(resurrection),
      "0x015A is the choice of a resurrection",
    ),
    row(
      0x016F,
      innate_index_chosen.encode(innate),
      unit.InnateChosen(innate),
      "0x016F is the choice of an innate",
    ),
    row(
      0x015C,
      dash.encode(Dash(direction: 1)),
      unit.Dashing(unit.Knockdown(Dash(direction: 1))),
      "0x015C is the dash out of a knockdown",
    ),
    row(
      0x00DE,
      dash_press.encode(DashPress(direction: 2)),
      unit.Dashing(unit.Press(DashPress(direction: 2))),
      "0x00DE is the dash key press",
    ),
  ]
}

fn cut_short(body: BitArray) -> BitArray {
  let assert Ok(shorter) =
    bit_array.slice(body, 0, bit_array.byte_size(body) - 1)
    as "a body with a byte to cut"
  shorter
}

fn refused_as_undecoded(
  outcome: Result(unit.Intent, unit.Refusal),
  message_id: Int,
) -> Bool {
  case outcome {
    Error(unit.NotDecoded(undecoded)) -> undecoded.message_id == message_id
    _ -> False
  }
}

pub fn every_row_of_the_routing_table_the_unit_owns_decodes_to_its_intent_or_is_refused_by_its_own_id_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(rows(), fn(row) {
    let named = "0x" <> int.to_base16(row.message_id) <> ": " <> row.why
    assert unit.decode(message_id: row.message_id, body: row.body)
      == Ok(row.expected)
      as { named <> " decodes to the row's intent" }
    case row.cut {
      NothingToCut -> Nil
      Refused -> {
        assert refused_as_undecoded(
          unit.decode(message_id: row.message_id, body: cut_short(row.body)),
          row.message_id,
        )
          as { named <> " cut short is refused under its own id" }
      }
    }
  })
  // The rows are the table's rows of the unit, no more and no fewer.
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
    == list.map(rows(), fn(row) { row.message_id }) |> list.sort(int.compare)
    as "the unit's rows of the routing table are the rows of this test"
  assert unit.decode(message_id: 0x0167, body: <<>>)
    == Error(unit.NotTheUnits(message_id: 0x0167))
    as "0x0167, the sale of junk, is the character's, not the unit's"
}
