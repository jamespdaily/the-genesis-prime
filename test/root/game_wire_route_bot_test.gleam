//// The route bot's change of leg on a whole server. The fare's rule and the ride's cast are
//// the rapid transport's own tests; what only the bot does is play on in the world it arrives
//// in.

import bots/route_bot
import bots/route_bot/report
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/already_there
import support/client_tables
import support/quest_walk_support
import support/route_bot_support
import tools/owned_test
import unitest

// Whole server: the ride moves the character to another world's map, and only a started server gives the bot that world's entry, its unit and its control to go on with
/// A level 40 Medic made ready in Algoroc (World 51), where this world stands no creature,
/// with a next leg at TaxiNode 195 (World 1061, fare 54670: the rapid transport test's own).
/// The fare is granted, the bot rides, and it takes its next turn in World 1061.
pub fn after_a_ride_the_route_bot_plays_on_in_the_new_world_whole_server_test() -> Nil {
  use <- owned_test.run(120_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(algoroc) =
    list.find(route_bot.legs(side: route_bot.Exile), fn(leg) { leg.level == 6 })
    as "the Exile's route has its level 6 leg"
  let far =
    route_bot.Leg(
      side: route_bot.Exile,
      zone: 1843,
      name: "TaxiNode 195",
      world: 1061,
      level: 40,
      node: Some(195),
      fare: 54_670,
    )
  let stood = process.new_subject()
  let world =
    quest_walk_support.start(folder: quest_walk_support.fixture_folder)
  let ending =
    route_bot_support.play(
      world:,
      play: route_bot_support.Play(
        creation_id: 477,
        name: "Zed Qu",
        prepared: Some(#(algoroc, 40)),
        onward: fn(leg) {
          case leg == algoroc {
            True -> Some(far)
            False -> None
          }
        },
        limits: route_bot.Limits(
          quests: None,
          minutes: 2,
          one_leg: False,
          grant_fare: True,
        ),
      ),
      tell: fn(_) { Nil },
      stood: fn(standing) { process.send(stood, standing) },
    )
  quest_walk_support.stop(world:)
  assert ending
    == report.RuleStopped(route_bot.LevelShort(why: route_bot.NoPrey))
    as string.inspect(ending)
  let turns =
    already_there.drained(
      from: stood,
      because: "the route's turns were taken in this process",
    )
  assert list.any(turns, fn(standing) {
    standing.leg == 1 && standing.world == 1061
  })
    as { "a turn in the new world: " <> string.inspect(turns) }
}
