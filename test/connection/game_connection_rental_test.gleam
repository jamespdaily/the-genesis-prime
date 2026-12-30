//// The connection's timer for the end of a rented mount: started at the entry, cancelled with
//// the stay's other timers at a pause and started again by the resume. Spell4 77504 is a rented
//// mount (the UnlockMount row of the licence 77503).

import character/world_entry_support
import genesis_prime/connection/state as connection_state
import genesis_prime/platform/socket/exchange.{FromStore}
import genesis_prime/platform/step/step.{
  CancelTimer, OwnEffect, OwnEvent, WatchEnded, WatchId,
}
import genesis_prime/platform/store/store.{
  CharacterLoaded, CollectedSpell, ForWorld,
}
import gleam/list
import gleam/option.{Some}
import support/connection_rule_support as support
import support/game_connection_support as game
import tools/owned_test

const hour_ms = 3_600_000

pub fn a_rentals_end_has_a_timer_of_the_stay_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) =
    game.playing_from(in_character_select: game.in_select(), character_id: 42)
  let assert CharacterLoaded(..) as bare =
    world_entry_support.character_loaded(character: game.world_character())
  let #(state, taken) =
    game.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(ForWorld(
          CharacterLoaded(..bare, collected: [
            CollectedSpell(
              spell4_id: 77_504,
              position: 0,
              ends_at_unix_ms: Some(
                world_entry_support.saved_at_entry() + hour_ms,
              ),
            ),
          ]),
        )),
      ),
    )
  let #(state, joined) = game.map_joined(state:, taken:)
  let started = #(connection_state.rental_timer, hour_ms)
  assert list.contains(game.timers_started(joined), started)
    as "the entry starts it for the time left"
  let paused =
    game.at(state:, ms: 0, event: WatchEnded(WatchId(1), step.Crashed))
  assert list.contains(
    support.effects_of(paused.1),
    OwnEffect(CancelTimer(connection_state.rental_timer)),
  )
    as "the pause cancels it"
  let claiming =
    game.at(
      state: paused.0,
      ms: 0,
      event: OwnEvent(step.TimerFired(step.TimerId(1))),
    )
  let resumed = game.claimed(state: claiming.0, taken: claiming.1)
  assert list.contains(game.timers_started(resumed.1), started)
    as "and the resume starts it again"
}
