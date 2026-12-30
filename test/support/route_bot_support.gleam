//// Plays one route of a new or a made-ready character on a whole server.

import bots/route_bot
import bots/route_bot/report
import bots/tutorial_bot
import gleam/option.{type Option}
import support/quest_walk_support

/// What to play: the character's CharacterCreation row and name, the leg and level it is made
/// ready at (none for one played from its creation), the leg after each leg, and the bounds.
pub type Play {
  Play(
    creation_id: Int,
    name: String,
    prepared: Option(#(route_bot.Leg, Int)),
    onward: fn(route_bot.Leg) -> Option(route_bot.Leg),
    limits: route_bot.Limits,
  )
}

/// Plays the route on the world. `tell` is told what the report is gathered from, and `stood`
/// where the bot stands at each turn.
pub fn play(
  world _world: quest_walk_support.World,
  play _play: Play,
  tell _tell: fn(report.Note) -> Nil,
  stood _stood: fn(tutorial_bot.Standing) -> Nil,
) -> report.Ending {
  report.BotCrashed(words: "no route is played yet")
}
