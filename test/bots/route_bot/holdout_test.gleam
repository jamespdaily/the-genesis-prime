//// The route bot's strikes in a Soldier holdout, run by the bot over a scripted peer. The
//// event is the server's row of event 99 (`priv/places/algoroc_events.sql`) with one
//// attacker, Creature2 20971; Creature2 27376 of faction 1121 is a beast hostile to an Exile
//// that is no attacker of the event.

import bots/tutorial_bot_test
import genesis_prime/data/message/soldier_event_result
import gleam/list
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

const attacker = 0x2400

const stored = 0x2500

/// The event attacker and the stored creature, each on its own side of the starter and out of
/// the other's reach.
const attacker_x = 4625.65

const stored_x = 4575.65

/// The units the bot struck, in order: for each press of an ability (0x9a), the one nearest
/// the place of its last move before it.
fn struck_units(run run: tutorial_bot_test.PeerRun) -> List(Int) {
  list.fold(run.sent, #([], []), fn(held, frame) {
    let #(moves, struck) = held
    case frame.message_id {
      0x009A -> #(moves, [
        tutorial_bot_support.beside(
          units: [#(attacker, attacker_x), #(stored, stored_x)],
          moves: list.reverse(moves),
        ),
        ..struck
      ])
      _ -> #(
        list.fold(
          tutorial_bot_support.moved_places(frame),
          moves,
          fn(moves, at) { [at.0, ..moves] },
        ),
        struck,
      )
    }
  }).1
  |> list.reverse
}

pub fn a_holdouts_fight_strikes_the_stored_creature_that_strikes_the_bot_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 4978 slot 1 is PathSoldierEvent 99. After the first strike on the event's attacker
  // the stored beast takes the bot as its target: it is struck and killed, then the attacker.
  let run =
    tutorial_bot_test.holdout_run(
      event: tutorial_bot_test.holdout(
        event: 99,
        starter: 20_727,
        attacker: 20_971,
      ),
      starter: 20_727,
      held: quest_plan_support.holding(quest: 4978, credits: [#(0, 1)]),
      turns: 1,
      pressed: fn(_) {
        list.flatten([
          [tutorial_bot_test.holdout_running(event: 99)],
          tutorial_bot_support.standing_at(
            unit_id: attacker,
            creature_id: 20_971,
            x: attacker_x,
          ),
          tutorial_bot_support.standing_of(
            unit_id: stored,
            creature_id: 27_376,
            faction_id: 1121,
            health: 100,
            x: stored_x,
            z: tutorial_bot_support.line_z,
          ),
        ])
      },
      succeeded: [],
      struck: fn(_, strike) {
        case strike {
          1 -> [
            tutorial_bot_test.go_of(cast_id: 90, units: [attacker]),
            tutorial_bot_test.combat(
              unit_id: tutorial_bot_support.player,
              in_combat: 1,
            ),
            tutorial_bot_test.combat(unit_id: stored, in_combat: 1),
            tutorial_bot_test.targets_the_player(unit_id: stored),
          ]
          // The go answers a press of either unit; only the stored one dies of it.
          2 -> [
            tutorial_bot_test.go_of(cast_id: 90, units: [attacker, stored]),
            tutorial_bot_support.death(unit_id: stored, dead: 1),
            tutorial_bot_test.combat(unit_id: stored, in_combat: 0),
          ]
          _ ->
            list.append(tutorial_bot_test.holdout_kill(attacker), [
              tutorial_bot_test.holdout_ended(
                event: 99,
                result: soldier_event_result.Success,
              ),
              quest_plan_support.credited(quest: 4978, slot: 1, progress: 1),
            ])
        }
      },
      chosen: [],
    )
  let assert tutorial_bot_test.Played(played) = run.ended
  assert played.aside == []
  assert struck_units(run:) == [attacker, stored, attacker]
}
