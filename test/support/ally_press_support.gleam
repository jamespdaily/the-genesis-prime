//// A cast pressed at another player, the ally: unit 40, in connection 2's stay 2, seen by the
//// Esper who casts (the default caster's unit 7).

import connection/intent_support
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/spell_plan.{type Plans}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/sight/player_address.{
  type PlayerAddress, PlayerAddress,
}
import gleam/dict
import gleam/list
import map/map_support
import support/attacker_support
import support/player_state_support
import unit/cast/cast_support as support

/// The ally's unit.
pub const ally = 40

pub fn address() -> PlayerAddress {
  PlayerAddress(address: map_support.address(number: 2), unit_id: ally)
}

/// The Novice Esper, who holds 1000 Focus (Phantasmal Armor's cost) and sees these players.
pub fn esper_seeing(players players: List(Int)) -> Caster {
  cast_state.Caster(
    ..support.caster(),
    resources: support.holding_focus(class_id: 3, focus: 1000.0),
    stats: attacker_support.novice(),
    other_players: player_state_support.in_range_of_the_caster(units: players),
    players_in_sight: dict.from_list(
      list.map(players, fn(unit_id) {
        #(unit_id, PlayerAddress(..address(), unit_id:))
      }),
    ),
  )
}

/// What each unit is to the caster: the ally a player, any other unit unseen.
pub fn picture(unit_id: Int) -> activate.Target {
  case unit_id == ally {
    True -> activate.AnotherPlayer
    False -> activate.Unseen
  }
}

/// A 0x9a at the unit `target` of the ability in bag slot `bag` of `plans`, taken by the rule.
pub fn pressed_at_in(
  plans plans: Plans,
  bag bag: Int,
  target target: Int,
  state state: State,
  caster caster: Caster,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    cast.take(
      cast: state,
      asked: intent_support.pressed(body: support.press_body(
        client_cast_id: 9,
        bag_index: bag,
        target:,
        press: 1,
      )),
      caster:,
      plans:,
      target_of: picture,
      now: support.at(ms:),
    )
    as "the press in sight is taken"
  taken
}
