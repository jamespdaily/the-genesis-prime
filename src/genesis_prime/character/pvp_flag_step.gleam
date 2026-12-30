//// The character's side of the PvP flag.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/data/message/pvp_flag_asked.{type PvpFlagAsked}
import genesis_prime/platform/step/step.{type Now}

pub fn asked(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  seq seq: Int,
  asked _asked: PvpFlagAsked,
) -> #(State, List(Out)) {
  character_step.answered_intent(state:, seq:, logged: [], frames: [])
}

pub fn timer_fired(
  state state: State,
  now _now: Now,
) -> #(State, List(Out)) {
  #(state, [])
}
