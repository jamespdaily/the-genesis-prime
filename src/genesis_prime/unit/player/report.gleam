//// The unit's side of the character's pull of its place and health on the game connection: the
//// character asks when it saves, and the unit answers with its own, which the character takes
//// before the host takes its next input.
////
//// ```
//// ToUnit(ReportNow(request)) ─▶ pulled ─▶ ToCharacter(Reported(from: the unit, request, Report(revision, place, health)))
//// ```
////
//// - **The revision is the unit's count of its reports** (`unit/state.State.report_seq`): it goes up
////   with each report, and a health change with no move is a new report, so the character can
////   tell a resend from a newer one.
//// - **The place is `movement.place` and the health `player_life.saved_health`**, read at this
////   moment: a few ms after the timer that asked, not at it
////   (`unit/state.reported`).
//// - **A grouped player's values go unasked**, after the input that changed them (`to_group`):
////   the character tells them to its group (genesis_prime/character/group/group).

import genesis_prime/character/message as character_message
import genesis_prime/data/world/start_place
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/spell/class_resource
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/group_report
import genesis_prime/unit/readiness
import genesis_prime/unit/stage.{Ended, Entered, Entering, Stopped}
import genesis_prime/unit/state as unit_state
import gleam/list

/// The unit's map ended (the watch on the map's run ended): the unit's last report, which the
/// character saves before the connection ends.
pub fn map_ended(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  let #(entered, report) = unit_state.reported(entered:)
  #(entered, [
    out.ToCharacter(character_message.MapEnded(from: entered.address, report:)),
  ])
}

/// The answer to `ReportNow(request)`, from the unit of `entered`: the unit with its report
/// counter raised, and the report for the character.
pub fn pulled(
  entered entered: unit_state.State,
  request request: Int,
) -> #(unit_state.State, List(Out)) {
  let #(entered, report) = unit_state.reported(entered:)
  #(entered, [
    out.ToCharacter(character_message.Reported(
      from: entered.address,
      request:,
      report:,
    )),
  ])
}

/// After an input the unit took: its values told to its character when its group is due them,
/// and the timer for the ones that wait (genesis_prime/unit/player/group_report).
pub fn to_group(
  entered entered: unit_state.State,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  case entered.stage {
    Entered -> {
      let #(group_report, effects) =
        group_report.settled(
          state: entered.group_report,
          group_id: entered.unit.group_id,
          values: fn() { member_values(entered:) },
          now_ms: now.monotonic_ms,
        )
      let outs =
        list.map(effects, fn(effect) {
          case effect {
            group_report.Reports(values:) ->
              out.ToCharacter(character_message.MemberReport(
                from: entered.address,
                values:,
              ))
            group_report.StartsTimer(after_ms:) ->
              out.StartTimer(timer: group_report.timer, after_ms:)
            group_report.CancelsTimer -> out.CancelTimer(group_report.timer)
          }
        })
      #(unit_state.State(..entered, group_report:), outs)
    }
    Entering(..) | Ended | Stopped -> #(entered, [])
  }
}

/// What a party frame and the map show of the player, as the unit holds it now. Mana is the
/// Focus, 0 of 0 for a class that holds none.
fn member_values(
  entered entered: unit_state.State,
) -> groups_rule.MemberValues {
  let life = entered.life
  let resources = entered.resources
  let place = movement.place(state: entered.movement)
  groups_rule.MemberValues(
    level: unit_state.level_of(entered:),
    path: entered.copies.path,
    health: player_life.health(life:),
    max_health: player_life.max_health(life:),
    shield: player_life.shield(life:),
    max_shield: player_life.max_shield(life:),
    interrupt_armor: player_life.interrupt_armor(life:),
    max_interrupt_armor: player_life.interrupt_armor_maximum(life:),
    absorption: player_life.absorption(life:),
    max_absorption: player_life.absorption_maximum(life:),
    mana: class_resource.value(resources:, slot: class_resource.focus_slot),
    max_mana: class_resource.max(resources:, slot: class_resource.focus_slot),
    world_id: start_place.world_id(place),
    world_zone_id: start_place.world_zone_id(place),
    x: start_place.x(place),
    y: start_place.y(place),
    z: start_place.z(place),
    in_combat: player_life.in_combat(life:),
    terrain_loaded: readiness.told_ready(readiness: entered.readiness),
  )
}
