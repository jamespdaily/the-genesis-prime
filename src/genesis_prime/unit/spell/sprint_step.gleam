//// The sprint on the game connection (genesis_prime/shared/spell/sprint): the rule decides when
//// the server's own cast of Spell4 80529 runs, and this starts or ends that cast from the
//// player's own unit, written to the player and told to its viewers as any cast of the cast
//// rule is (genesis_prime/unit/spell/casting). The cast's property change reaches the client as
//// the 0x93A that follows its 0x7ff, and its end takes the change off.

import genesis_prime/data/message/cast_result
import genesis_prime/platform/step/step.{type Now, LogWarning}
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/sprint
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/sprint_spell
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bool
import gleam/float
import gleam/int
import gleam/list

/// What an input of the sprint rule does to the unit: the rule's effects, carried out in order.
pub fn took(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  input input: sprint.Input,
) -> #(unit_state.State, List(Out)) {
  let #(ruled, effects) = sprint.take(state: entered.sprint, input:)
  list.fold(
    effects,
    #(unit_state.State(..entered, sprint: ruled), []),
    fn(so_far, effect) {
      let #(entered, outs) = so_far
      let #(entered, more) = carried(entered:, unit_settings:, now:, effect:)
      #(entered, list.append(outs, more))
    },
  )
}

/// What the effects of a step of the player's life did to the sprint, in the order player_life
/// gave them: the combat flag the player's own client is written starts or ends combat, the
/// death and the coming back it is written are the rule's `Died` and `Arrived`.
pub fn life_followed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  effects effects: List(player_life.Effect),
) -> #(unit_state.State, List(Out)) {
  list.fold(
    player_life.life_events(effects:),
    #(entered, []),
    fn(so_far, event) {
      let #(entered, outs) = so_far
      let input = case event {
        player_life.CombatChanged(in_combat:) ->
          sprint.CombatChanged(in_combat:)
        player_life.Died -> sprint.Died
        player_life.CameBack -> sprint.Arrived(in_combat: False)
      }
      let #(entered, more) = took(entered:, unit_settings:, now:, input:)
      #(entered, list.append(outs, more))
    },
  )
}

fn carried(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  effect effect: sprint.Effect,
) -> #(unit_state.State, List(Out)) {
  case effect {
    sprint.StartCast(riding:) ->
      connection_casting.cast_carried(
        entered:,
        unit_settings:,
        now:,
        taken: cast.level_up_started(
          cast: entered.cast,
          caster: connection_casting.caster_of(
            tables: unit_settings.tables,
            entered:,
          ),
          spell: sprint_spell.spell(tables: unit_settings.tables, riding:),
          now:,
        ),
      )
    sprint.EndCast(riding:) ->
      connection_casting.cast_carried(
        entered:,
        unit_settings:,
        now:,
        taken: cast.sprint_ended(
          cast: entered.cast,
          spell: sprint_spell.spell(tables: unit_settings.tables, riding:),
          now:,
        ),
      )
    sprint.StartCombatCast(riding:) ->
      combat_cast_started(entered:, unit_settings:, now:, riding:)
    sprint.EndCombatCast(riding:) ->
      connection_casting.cast_carried(
        entered:,
        unit_settings:,
        now:,
        taken: cast.sprint_ended(
          cast: entered.cast,
          spell: sprint_spell.combat_spell(
            tables: unit_settings.tables,
            riding:,
          ),
          now:,
        ),
      )
  }
}

/// The combat cast's press: the cast rule checks it as it checks a press (`cast.sprint_started`),
/// pays the 25 of slot 0 and starts the cast. A press it refuses is dropped as the client's own
/// check would have refused it where the client holds the same state: a warning, the true value of
/// the energy written again so the client's meter is corrected (the energy below the cost is the
/// usual cause), and the rule told the cast is gone so its next press asks again.
fn combat_cast_started(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  riding riding: sprint.Riding,
) -> #(unit_state.State, List(Out)) {
  case
    cast.sprint_started(
      cast: entered.cast,
      caster: connection_casting.caster_of(
        tables: unit_settings.tables,
        entered:,
      ),
      spell: sprint_spell.combat_spell(tables: unit_settings.tables, riding:),
      now:,
    )
  {
    Ok(decided) ->
      connection_casting.cast_carried(
        entered:,
        unit_settings:,
        now:,
        taken: decided,
      )
    Error(refusal) -> {
      let #(result, detail) = case refusal {
        cast_state.PressRefused(result:) -> #(result, "")
        cast_state.PressNotBuilt(result:, why:) -> #(
          result,
          ": the spell " <> why,
        )
      }
      let value =
        class_resource.value(
          resources: entered.resources,
          slot: class_resource.sprint_slot,
        )
      let #(entered, gone) =
        took(entered:, unit_settings:, now:, input: sprint.CombatCastGone)
      #(
        entered,
        list.flatten([
          [
            out.Log(
              level: LogWarning,
              text: "The client's key frame 0x017E in combat asked for the combat sprint, and the cast rule refused the press (result "
                <> int.to_string(cast_result.to_value(result))
                <> detail
                <> "): no cast starts, and the sprint energy "
                <> float.to_string(value)
                <> " is sent again so the client's meter shows the true value",
            ),
            out.Write(frame: connection_frames.resource_frame(
              unit_id: entered.unit_id,
              slot: class_resource.sprint_slot,
              value:,
            )),
          ],
          gone,
        ]),
      )
    }
  }
}

/// What the cast rule's persistence check did to the combat cast, given back to the rule: a
/// cast the rule holds as running that no longer stands (its persistence ended it) is the
/// rule's `CombatCastGone`, so the next press starts it again.
pub fn settled(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let gone =
    sprint.combat_cast(state: entered.sprint)
    && !cast.spell_stands(
      cast: entered.cast,
      spell: sprint_spell.combat_spell(
        tables: unit_settings.tables,
        riding: sprint.OnFoot,
      ),
    )
  use <- bool.guard(when: !gone, return: #(entered, []))
  took(entered:, unit_settings:, now:, input: sprint.CombatCastGone)
}
