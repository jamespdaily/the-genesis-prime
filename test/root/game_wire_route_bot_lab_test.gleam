//// The route bot's way into Exo-Lab XC42 and out, on a whole server. Expected values come
//// from these places.
//// - Creature2 35945 (Flame-Watcher) gives Quest2 7375; 42670 (Dorian Walker) receives it
////   and gives 7376; 36236 (Unstable Ground) is the way into World 1833.
//// - 7375 asks for the lab's zone and is handed in over the communicator (flags 0x8); 7376
////   asks for a kill of Kevo (36265), who stands in the lab's place file, which this world
////   holds none of.
//// - The way out is the pad at WorldLocation2 29589 (migration 0205).

import bots/route_bot
import bots/route_bot/report
import genesis_prime/data/message/quest_state
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/already_there
import support/client_tables
import support/exo_lab_support
import support/quest_walk_support
import support/route_bot_support
import tools/owned_test
import unitest

// Whole server: the press and the pad move the character between two worlds' maps, and only a started server gives the bot each world's entry, its count and the hand-in
pub fn the_route_bot_goes_into_the_lab_and_out_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(malgrave) =
    list.find(route_bot.legs(side: route_bot.Exile), fn(leg) { leg.zone == 377 })
    as "the Exile's route has its Malgrave leg"
  let stood = process.new_subject()
  let completed = process.new_subject()
  let world =
    quest_walk_support.start_adding(
      folder: quest_walk_support.fixture_folder,
      add: exo_lab_support.stand_the_way_in,
    )
  let ending =
    route_bot_support.play(
      world:,
      play: route_bot_support.Play(
        creation_id: 477,
        name: "Zed Qu",
        prepared: Some(#(malgrave, 45)),
        onward: fn(_) { None },
        limits: route_bot.Limits(
          quests: Some(2),
          minutes: 5,
          one_leg: True,
          grant_fare: False,
        ),
        done: [7374],
        only: Some(set.from_list([7375, 7376])),
      ),
      tell: fn(note) {
        case note {
          report.Heard(frames:, ..) ->
            list.each(frames, fn(frame) {
              case frame.message_id == quest_state.message_id {
                False -> Nil
                True ->
                  case quest_state.decode(frame.body) {
                    Ok(told) if told.state == 3 ->
                      process.send(completed, told.quest_id)
                    _ -> Nil
                  }
              }
            })
          _ -> Nil
        }
      },
      stood: fn(standing) { process.send(stood, standing) },
    )
  quest_walk_support.stop(world:)
  assert ending == report.RuleStopped(route_bot.QuestBound(quests: 2))
    as string.inspect(ending)
  let turns =
    already_there.drained(
      from: stood,
      because: "the route's turns were taken in this process",
    )
  let completed =
    already_there.drained(
      from: completed,
      because: "the route told its notes in this process",
    )
  assert list.contains(completed, 7375) as "7375 is handed in"
  let assert Ok(handed_in) =
    list.find(turns, fn(standing) { standing.quests_ended == 1 })
    as "a turn after the hand-in"
  assert handed_in.world == 1833 as "in the lab, over the communicator"
  let worlds =
    list.map(turns, fn(standing) { standing.world })
    |> list.chunk(fn(world) { world })
    |> list.flat_map(list.take(_, 1))
  assert list.contains(worlds, 1833)
    && list.contains(list.drop_while(worlds, fn(world) { world != 1833 }), 1061)
    as { "in by the door and out by the pad: " <> string.inspect(worlds) }
}
