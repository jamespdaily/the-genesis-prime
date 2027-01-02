//// The route bot's round of "Refrigerator Raiders" (Quest2 8848), run over a scripted peer:
//// the refrigerator, then the tube it shows. Expected values come from these places.
//// - Slot 0 is the checklist of sample tubes (Creature2 51319) and slot 1 the optional one
////   of refrigerators (51176). A tube is shown once its refrigerator is counted
////   (Prerequisite 22090).
//// - A refrigerator's activate spell 51348 opens a window; a tube's, 35764, opens none.
//// - A recorded play of this server shows the two presses in this order.

import bots/bot_frames
import bots/route_bot/bot_state
import bots/socket_read
import bots/tutorial_bot_test.{Played}
import genesis_prime/data/message/cast_activate
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/erlang/process
import gleam/list
import gleam/string
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

const refrigerator = 0x2001

const tube = 0x2002

pub fn the_bot_opens_a_refrigerator_and_takes_its_tube_test() -> Nil {
  use <- owned_test.run(60_000)
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let turns = process.new_subject()
  let answer = fn(sent: List(Frame)) {
    let confirmed =
      bot_frames.decoded(sent, cast_activate.message_id, cast_activate.decode)
      |> list.flat_map(fn(press) {
        let confirm = fn(spell4_id) {
          tutorial_bot_support.confirmed_press(
            client_cast_id: press.client_cast_id,
            spell4_id:,
          )
        }
        case press.target_unit_id == refrigerator {
          True -> [confirm(51_348)]
          False -> [
            confirm(35_764),
            quest_plan_support.credited(quest: 8848, slot: 0, progress: 1),
          ]
        }
      })
    // The window of the refrigerator: its yes counts it, and the map then shows its tube.
    let opened = case tutorial_bot_test.yeses_in(sent) {
      0 -> []
      _ -> [
        quest_plan_support.credited(quest: 8848, slot: 1, progress: 1),
        ..tutorial_bot_support.standing_at(
          unit_id: tube,
          creature_id: 51_319,
          x: 4590.0,
        )
      ]
    }
    list.append(confirmed, opened)
  }
  let #(run, _) =
    tutorial_bot_test.route_run(
      peer:,
      entry: tutorial_bot_test.ready_entry([
        quest_plan_support.told(quest: 8848, state: 1),
        ..tutorial_bot_support.standing_beside_the_player(
          unit_id: refrigerator,
          creature_id: 51_176,
        )
      ]),
      sources: tutorial_bot_support.wilds_sources(
        name: "sample_tube",
        edits: [],
        spawned: [51_176, 51_319],
      ),
      turn: fn(_) {
        process.send(turns, Nil)
        case tutorial_bot_support.count(of: turns) <= 2 {
          True -> bot_state.PlayQuest
          False -> bot_state.EndRoute
        }
      },
      watching: tutorial_bot_test.raw_socket(),
      answer:,
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert tutorial_bot_test.pressed_units(sent: run.sent) == [refrigerator, tube]
}
