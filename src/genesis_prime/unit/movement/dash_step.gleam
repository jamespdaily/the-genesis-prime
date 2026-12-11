//// The player's dash on the game connection (genesis_prime/unit/movement/dash): the rule decides, and
//// this pays the dash from the dash energy through the connection's resource step, which
//// writes 0x935 of stat 9 to the player's own client only, or drops the dash with a log
//// line and writes the true energy again, or ends the connection with the sentence the
//// rule gives. The client moves itself and reports the move in 0x637, so no viewer is
//// told here.

import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/spell/class_resource
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/player_life
import genesis_prime/unit/life/resource as connection_resource
import genesis_prime/unit/movement/dash
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/option.{None}

/// What the 0x015C or 0x00DE taken from inside 0x038C with the player in the world does.
pub fn take_message(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  kind kind: intent_unit.Kind,
  direction direction: Int,
) -> #(unit_state.State, List(Out)) {
  case
    dash.take(
      dashes: dash.dashes(tables: unit_settings.tables),
      kind:,
      life: player_life.state(life: entered.life),
      resources: entered.resources,
      direction:,
    )
  {
    Ok(dash.Pays(payments:)) -> connection_resource.paid(entered:, payments:)
    Ok(dash.Dropped(reason:)) -> #(entered, [
      out.Log(level: LogWarning, text: dash.describe_dropped(kind:, reason:)),
      out.Write(frame: connection_frames.resource_frame(
        unit_id: entered.unit_id,
        slot: class_resource.dash_slot,
        value: class_resource.value(
          resources: entered.resources,
          slot: class_resource.dash_slot,
        ),
      )),
    ])
    Error(refusal) -> #(entered, [
      out.End(text: dash.describe(refusal:), notice: None),
    ])
  }
}
