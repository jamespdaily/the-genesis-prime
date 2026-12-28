//// The character's key bindings: a set asked for, saved or chosen.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/keys/keys
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/store/store
import gleam/list

/// The answer to an ask of this feature (`character_ask.KeysReading`).
pub fn answered(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  reading reading: character_ask.KeysReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadKeySetLoaded(set_id:, answer:) ->
      keys_told(state:, effects: keys.loaded(set_id:, answer:))
    character_ask.ReadKeySetSaved(answer:) ->
      keys_told(state:, effects: keys.saved(answer:))
    character_ask.ReadKeySetKindSaved(kind:, answer:) ->
      key_set_kind_saved(state:, kind:, answer:)
  }
}

/// The client asked for a key set, saved one or chose the set it uses. A refusal is logged at
/// once with no ask, and the client expects no answer to it; a request that passes asks the store,
/// and the load's answer is the 0x056F the client is sent.
pub fn keys_asked(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  asked asked: keys.Asked,
) -> #(State, List(Out)) {
  case
    keys.plan(
      asked:,
      tables: rules.tables,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    )
  {
    keys.Settled(effects:) -> keys_told(state:, effects:)
    keys.Load(set_id:, request:) ->
      character_step.asks_store(
        state:,
        request:,
        kind: character_ask.LoadingKeySet(set_id:),
      )
    keys.Save(request:) ->
      character_step.asks_store(
        state:,
        request:,
        kind: character_ask.SavingKeySet,
      )
    keys.Choose(kind:, request:) ->
      character_step.asks_store(
        state:,
        request:,
        kind: character_ask.SavingKeySetKind(kind:),
      )
  }
}

/// The log lines and the frames of the key bindings rule's effects, in that order.
pub fn keys_told(
  state state: State,
  effects effects: List(keys.Effect),
) -> #(State, List(Out)) {
  let logs =
    list.filter_map(effects, fn(effect) {
      case effect {
        keys.Log(level:, text:) -> Ok(Log(level:, text:))
        keys.Send(..) -> Error(Nil)
      }
    })
  let frames =
    list.filter_map(effects, fn(effect) {
      case effect {
        keys.Send(frame:) -> Ok(frame)
        keys.Log(..) -> Error(Nil)
      }
    })
  let #(state, written) = character_step.writing(state:, frames:)
  #(state, list.append(logs, written))
}

/// The store's answer to the save of the kind of key set the client chose: a kind saved is the
/// kind the character holds, any other answer is logged and changes nothing.
pub fn key_set_kind_saved(
  state state: State,
  kind kind: Int,
  answer answer: store.KeySetsAnswer,
) -> #(State, List(Out)) {
  let held = case answer {
    store.KeySetSaved ->
      State(
        ..state,
        loaded: store.Character(..state.loaded, input_key_set: kind),
      )
    store.KeySetLoaded(..) | store.KeySetNotHeld | store.KeySetRefused(..) ->
      state
  }
  keys_told(state: held, effects: keys.saved(answer:))
}
