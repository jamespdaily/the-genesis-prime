//// The player's random roll.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/roll/roll
import genesis_prime/data/message/random_roll_request.{type RandomRollRequest}
import genesis_prime/platform/random
import genesis_prime/platform/step/step.{type Now, LogWarning}
import genesis_prime/platform/store/store

/// The player's random roll: a request the client would not send is logged and dropped, and any
/// other asks the host for one word of its stream, which `roll_drawn` turns into the number.
pub fn roll_requested(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  request request: RandomRollRequest,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  case roll.range(request:) {
    Error(refusal) -> #(state, [
      Log(level: LogWarning, text: roll.describe(refusal:)),
    ])
    Ok(range) ->
      character_step.draws_or(
        state:,
        count: random.word_bytes,
        waiting: character.WaitingRoll(realm: own_realm, range:),
        otherwise: fn(state) { #(state, []) },
      )
  }
}

/// The host drew the word of a random roll: the roller's own result is written, under the
/// character's own realm and id whatever identity the request held.
pub fn roll_drawn(
  state state: State,
  realm realm: Int,
  range range: roll.Range,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  character_step.writing(state, [
    roll.frame(
      realm:,
      character_id: store.character_id_number(id: state.character_id),
      range:,
      result: roll.result(range:, word: random.first_word(bytes: entropy)),
    ),
  ])
}
