//// The sprint on the game connection (genesis_prime/shared/spell/sprint): the rule decides when
//// the server's own cast of Spell4 80529 runs, and this starts or ends that cast from the
//// player's own unit, written to the player and told to its viewers as any cast of the cast
//// rule is (genesis_prime/unit/spell/casting). The cast's property change reaches the client as
//// the 0x93A that follows its 0x7ff, and its end takes the change off.

import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/spell/sprint
import genesis_prime/unit/cast/cast
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/spell/casting as connection_casting
import genesis_prime/unit/spell/sprint_spell
import genesis_prime/unit/state as unit_state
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
  list.fold(effects, #(entered, []), fn(so_far, effect) {
    let #(entered, outs) = so_far
    let input = case effect {
      player_life.ToClient(written:) ->
        case written {
          player_life.OwnCombatState(in_combat:) ->
            Ok(sprint.CombatChanged(in_combat:))
          player_life.OwnDeathState(dead: True) -> Ok(sprint.Died)
          player_life.OwnDeathState(dead: False) ->
            Ok(sprint.Arrived(in_combat: False))
          player_life.OwnShield(..)
          | player_life.OwnInterruptArmor(..)
          | player_life.OwnAbsorption(..)
          | player_life.OwnHealth(..)
          | player_life.OwnDeathLogged
          | player_life.OwnCameBackLogged
          | player_life.GhostCreated(..)
          | player_life.OwnResurrectionWindow(..)
          | player_life.GhostRemoved
          | player_life.ControlGiven(..) -> Error(Nil)
        }
      player_life.ToViewers(..)
      | player_life.Answer(..)
      | player_life.StreamTo(..)
      | player_life.BlowTaken(..)
      | player_life.CombatLeft
      | player_life.EndCasts
      | player_life.GoToHolocrypt
      | player_life.TellMap(..)
      | player_life.StartTimer(..)
      | player_life.CancelTimer(..) -> Error(Nil)
    }
    case input {
      Ok(input) -> {
        let #(entered, more) = took(entered:, rules:, now:, input:)
        #(entered, list.append(outs, more))
      }
      Error(Nil) -> so_far
    }
  })
}

fn carried(
  entered entered: unit_state.State,
  rules rules: UnitRules,
  now now: Now,
  effect effect: sprint.Effect,
) -> #(unit_state.State, List(Out)) {
  let spell = sprint_spell.spell(tables: rules.tables)
  let #(started, decided) = case effect {
    sprint.StartCast ->
      cast.sprint_started(
        cast: entered.cast,
        caster: connection_casting.caster_of(tables: rules.tables, entered:),
        spell:,
        now:,
      )
    sprint.EndCast -> cast.sprint_ended(cast: entered.cast, spell:, now:)
  }
  connection_casting.cast_effects(
    entered: connection_casting.with_cast(entered:, cast: started),
    rules:,
    now:,
    effects: decided,
  )
}
