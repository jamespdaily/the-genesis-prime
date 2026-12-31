//// The PvP flag over a map change (`world_entry.rejoining`). The next stay's unit is built from
//// `character.loaded`, the character as the login read it, so a change of the flag is written
//// there (a server choice).

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/pvp_flag
import genesis_prime/character/world_entry
import genesis_prime/data/message/client_request
import genesis_prime/data/message/pvp_flag_asked
import genesis_prime/data/message/pvp_flag_set.{PvpFlagSet}
import genesis_prime/map/message as map_message
import genesis_prime/platform/store/store
import gleam/list
import root/unit_take_support
import support/facts_support
import support/friendship_support
import tools/owned_test

fn taken(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
  after_ms after_ms: Int,
) -> State {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.after(ms: after_ms),
    message:,
  ).0
}

fn wish(on on: Int) -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent: intent_character.AfterUnit(
      client_request.PvpFlag(
        asked: pvp_flag_asked.PvpFlagSet(message: PvpFlagSet(on:)),
      ),
    ),
    facts: facts_support.none(),
  )
}

/// The flags of the character the next map is asked to take.
fn flags_joining(state state: State) -> List(Int) {
  let #(_, effects) =
    world_entry_support.rejoin_asked(
      character: state,
      entered: unit_take_support.entered(),
      landing: world_entry_support.landing_place(),
    )
  list.filter_map(effects, fn(effect) {
    case effect {
      world_entry.AskMap(message: map_message.Join(character:, ..), ..) ->
        Ok(character.pvp_flags)
      _ -> Error(Nil)
    }
  })
}

pub fn a_flag_turned_on_after_the_login_stands_on_the_next_map_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = friendship_support.a_player()
  assert flags_joining(state:) == [0] as "the login read no flag"
  let on = taken(state:, rules:, message: wish(on: 1), after_ms: 0)
  assert flags_joining(state: on) == [1] as "turned on after the login"
  // And one turned off stays off: a login that read the flag, turned off and gone.
  let read_on =
    State(
      ..state,
      pvp_flag: pvp_flag.On,
      loaded: store.Character(..state.loaded, pvp_flags: 1),
    )
  let going = taken(state: read_on, rules:, message: wish(on: 0), after_ms: 0)
  assert flags_joining(state: going) == [1] as "still on while the time runs"
  let off =
    taken(
      state: going,
      rules:,
      message: character_message.Timer(timer: character_message.PvpFlagTimer),
      after_ms: 300_000,
    )
  assert flags_joining(state: off) == [0] as "the login's flag does not return"
}
