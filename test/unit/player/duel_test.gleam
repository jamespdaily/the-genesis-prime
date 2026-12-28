//// The unit's side of a duel (genesis_prime/unit/player/duel), taken as the unit's rule takes
//// it: what the map is told of a player's challenge. Expected values come from these places.
//// - `opcode.0xec`: the message has no body, so the opponent is the player's target.
//// - `enum.DuelFailure`: 3 is the asker in combat and 4 the target, so the two flags the map is
////   told are not alike.

import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/shared/combat/strike_tell
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/out
import genesis_prime/unit/sight/shown.{ShownPlayer}
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import root/unit_take_support
import support/player_state_support
import tools/owned_test

/// The unit of the player the asker targets.
const them = 7001

pub fn a_challenge_tells_the_map_who_is_in_combat_test() -> Nil {
  use <- owned_test.run(10_000)
  let calm =
    unit_state.State(
      ..unit_take_support.entered(),
      shown: dict.from_list([
        #(them, ShownPlayer(state: player_state_support.a_player())),
      ]),
      held_target: Some(them),
    )
  let fighting =
    unit_take_support.take(
      state: calm,
      input: unit_input.Sent(
        address: calm.address,
        sent: exchange.SentByFoe(fight: strike_tell.Threatened(
          unit_id: 9,
          life: 3,
        )),
      ),
    ).0
  let at_a_fighter =
    unit_state.State(
      ..calm,
      shown: shown.with_in_combat(
        picture: calm.shown,
        unit_id: them,
        in_combat: True,
      ),
    )
  list.each(
    [
      #(calm, Some(them), False, False, "neither fights"),
      #(fighting, Some(them), True, False, "the asker fights"),
      #(at_a_fighter, Some(them), False, True, "the target fights"),
      #(
        unit_state.State(..calm, held_target: None),
        None,
        False,
        False,
        "no target",
      ),
    ],
    fn(row) {
      let #(state, target, in_combat, target_in_combat, why) = row
      let #(_, outs) =
        unit_take_support.take(
          state:,
          input: unit_input.Intended(intent: intent_unit.DuelRequested),
        )
      assert outs
        == [
          out.TellMap(
            request: connection_exchange.AskGame(
              exchange.TellMap(told: map_message.DuelAsked(
                from: state.address,
                target:,
                in_combat:,
                target_in_combat:,
              )),
            ),
          ),
        ]
        as why
    },
  )
}
