//// The sprint on the game connection (genesis_prime/shared/spell/sprint): the rule decides when
//// the server's own cast of Spell4 80529 runs, and this starts or ends that cast from the
//// player's own unit, written to the player and told to its viewers as any cast of the cast
//// rule is (genesis_prime/unit/spell/casting). The cast's property change reaches the client as
//// the 0x93A that follows its 0x7ff, and its end takes the change off.

import genesis_prime/platform/step/step.{type Now, LogWarning}
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/sprint
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/sprint_spell
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/float
import gleam/int
import gleam/list

/// What an input of the sprint rule does to the unit: the rule's effects, carried out in order.
pub fn took(
  entered entered: unit_state.State,
  rules rules: UnitRules,
  now now: Now,
  input input: sprint.Input,
) -> #(unit_state.State, List(Out)) {
  let #(ruled, effects) = sprint.take(state: entered.sprint, input:)
  list.fold(
    effects,
    #(unit_state.State(..entered, sprint: ruled), []),
    fn(so_far, effect) {
      let #(entered, outs) = so_far
      let #(entered, more) = carried(entered:, rules:, now:, effect:)
      #(entered, list.append(outs, more))
    },
  )
}

/// What the effects of a step of the player's life did to the sprint, in the order player_life
/// gave them: the combat flag the player's own client is written starts or ends combat, the
/// death and the coming back it is written are the rule's `Died` and `Arrived`.
pub fn life_followed(
  entered entered: unit_state.State,
  rules rules: UnitRules,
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
      let #(entered, more) = took(entered:, rules:, now:, input:)
      #(entered, list.append(outs, more))
    },
  )
}

fn carried(
  entered entered: unit_state.State,
  rules rules: UnitRules,
  now now: Now,
  effect effect: sprint.Effect,
) -> #(unit_state.State, List(Out)) {
  case effect {
    sprint.StartCast ->
      cast_carried(
        entered:,
        rules:,
        now:,
        decided: cast.level_up_started(
          cast: entered.cast,
          caster: connection_casting.caster_of(tables: rules.tables, entered:),
          spell: sprint_spell.spell(tables: rules.tables),
          now:,
        ),
      )
    sprint.EndCast ->
      cast_carried(
        entered:,
        rules:,
        now:,
        decided: cast.sprint_ended(
          cast: entered.cast,
          spell: sprint_spell.spell(tables: rules.tables),
          now:,
        ),
      )
    sprint.StartCombatCast -> combat_cast_started(entered:, rules:, now:)
    sprint.EndCombatCast ->
      cast_carried(
        entered:,
        rules:,
        now:,
        decided: cast.sprint_ended(
          cast: entered.cast,
          spell: sprint_spell.combat_spell(tables: rules.tables),
          now:,
        ),
      )
  }
}

/// The cast rule's decision carried out with the cast state it gave.
fn cast_carried(
  entered entered: unit_state.State,
  rules rules: UnitRules,
  now now: Now,
  decided decided: #(cast_state.State, List(cast_state.Effect)),
) -> #(unit_state.State, List(Out)) {
  let #(started, effects) = decided
  connection_casting.cast_effects(
    entered: connection_casting.with_cast(entered:, cast: started),
    rules:,
    now:,
    effects:,
  )
}

/// The combat cast's press: the cast rule pays the 25 of slot 0 and starts the cast. A press the
/// energy cannot pay is dropped as the client's own check would have refused it: a warning, the
/// true value of the energy written again so the client's meter is corrected, and the rule told
/// the cast is gone so its next press asks again.
fn combat_cast_started(
  entered entered: unit_state.State,
  rules rules: UnitRules,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  case
    cast.sprint_started(
      cast: entered.cast,
      caster: connection_casting.caster_of(tables: rules.tables, entered:),
      spell: sprint_spell.combat_spell(tables: rules.tables),
      now:,
    )
  {
    Ok(decided) -> cast_carried(entered:, rules:, now:, decided:)
    Error(refusal) -> {
      let value =
        class_resource.value(
          resources: entered.resources,
          slot: class_resource.sprint_slot,
        )
      let #(entered, gone) =
        took(entered:, rules:, now:, input: sprint.CombatCastGone)
      #(
        entered,
        list.flatten([
          [
            out.Log(
              level: LogWarning,
              text: "The client's key frame 0x017E in combat asked for the combat sprint, which the sprint energy "
                <> float.to_string(value)
                <> " cannot pay (result "
                <> int.to_string(refusal.result)
                <> "): the client's own check refuses a cast below its cost, so its meter holds a stale value; the true value is sent again",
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
  rules rules: UnitRules,
  now now: Now,
) -> #(unit_state.State, List(Out)) {
  let gone =
    sprint.combat_cast(state: entered.sprint)
    && !cast.spell_stands(
      cast: entered.cast,
      spell: sprint_spell.combat_spell(tables: rules.tables),
    )
  use <- bool.guard(when: !gone, return: #(entered, []))
  took(entered:, rules:, now:, input: sprint.CombatCastGone)
}
