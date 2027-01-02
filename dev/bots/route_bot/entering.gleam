//// How the quest bot enters a world: the entry, the landing and a move the server makes.

import bots/bot_frames
import bots/fight_plan
import bots/game_client
import bots/quest_plan
import bots/route_bot/bot_state.{
  type Bot, type Going, type Halt, type Onward, AtExit, Blocked, Bot, Env, Going,
  Hunting, Kept, NewLeg, OnStep, SameLeg,
}
import bots/route_bot/hearing
import bots/route_bot/moving
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The bot with its route's state changed; a bot with no route has none to change.
pub fn going_on(bot: Bot, change: fn(Going) -> Going) -> Bot {
  Bot(..bot, going: option.map(bot.going, change))
}

/// The route with these creatures left out of the zone's hunts, each one not left out
/// before told with why.
pub fn leave_out(
  bot: Bot,
  creatures creatures: Set(Int),
  why why: fight_plan.LeftOut,
) -> Bot {
  use going <- going_on(bot)
  set.difference(from: creatures, minus: going.left_out_of_hunts)
  |> set.to_list
  |> list.sort(int.compare)
  |> list.each(fn(creature_id) {
    bot.env.told(bot_state.LeftAlone(creature_id:, why:))
  })
  let left_out_of_hunts = set.union(going.left_out_of_hunts, creatures)
  Going(..going, left_out_of_hunts:)
}

/// The quests never offered in the zone the bot is leaving.
pub fn left_behind(bot: Bot) -> Result(quest_plan.Refusals, quest_plan.Reason) {
  quest_plan.refused(sources: bot.env.sources, log: bot.log)
}

/// The bot in the zone it goes on in, with that zone's sources loaded. In a new leg the route
/// is told what the bot leaves behind and the hunt begins afresh; in the same leg, on the
/// other side of a door, both go on.
pub fn arrived(
  bot: Bot,
  onward onward: Onward,
  refusals refusals: Result(quest_plan.Refusals, quest_plan.Reason),
) -> Bot {
  let bot = case onward.leg {
    NewLeg -> next_leg(bot, refusals:)
    SameLeg -> bot
  }
  Bot(
    ..bot,
    empty: dict.new(),
    env: Env(
      ..bot.env,
      sources: onward.sources,
      spawns: onward.spawns,
      places: onward.places,
    ),
  )
}

/// The bot as a new leg begins: the route told what the old one left, its hunts and its
/// tried exit forgotten, and the deaths of both.
fn next_leg(
  bot: Bot,
  refusals refusals: Result(quest_plan.Refusals, quest_plan.Reason),
) -> Bot {
  case bot.going {
    Some(going) -> going.route.left(refusals, quest_plan.aside(log: bot.log))
    None -> Nil
  }
  let bot =
    going_on(bot, fn(going) {
      Going(
        ..going,
        leg: going.leg + 1,
        kills_in_leg: 0,
        level_kills: #(0, 0),
        hunt_over: None,
        failed_hunts: 0,
        left_out_of_hunts: set.new(),
        exit_tried: False,
      )
    })
  let deaths =
    dict.filter(bot.deaths, fn(died, _) {
      case died {
        Hunting(..) | AtExit -> False
        OnStep(..) -> True
      }
    })
  Bot(..bot, deaths:)
}

/// The maximum health in the player's creation, cut to whole points as
/// `game_client.sheet` cuts it: zero, so that no rest follows, when the creation sets none.
pub fn max_health_of(unit unit: UnitCreatePlayer) -> Int {
  game_client.property_of(unit:, property_id: 7)
  |> result.unwrap(0.0)
  |> float.truncate
}

/// The client's answer to the entry: 0x635 for the 0x636 it holds, and the first 0xF2
/// of the zone, which puts the player in the rings.
pub fn entered(bot: Bot) -> Result(Bot, Halt) {
  answer_the_grant(bot, frames: list.flatten(bot.chunks), what: "the entry")
}

/// The answer to the first 0x636 among the frames: 0x635 and the 0xF2 of the bot's zone,
/// then every read the connection wrote in answer.
fn answer_the_grant(
  bot: Bot,
  frames frames: List(Frame),
  what what: String,
) -> Result(Bot, Halt) {
  let granted =
    bot_frames.decoded(
      frames,
      client_control_granted.message_id,
      client_control_granted.decode,
    )
  case granted {
    [granted, ..] -> {
      game_client.echo_control(game: bot.game, echo_value: granted.echo_value)
      moving.load_terrain(bot, zone: bot.zone)
      let began = list.length(bot.chunks)
      Ok(hearing.heard_since(bot: hearing.settle(bot), began:))
    }
    [] -> Error(Blocked(bot:, reason: what <> " held no 0x636 to answer"))
  }
}

/// The bot in the landing, entered as the first world was (`entered_world`), in the landing
/// zone. From here a step that cannot go on is a stop.
pub fn entered_the_landing(
  bot: Bot,
  family family: quest_plan.Family,
) -> Result(Bot, Halt) {
  let bot = Bot(..bot, landed: True)
  use zone <- result.try(
    list.first(family.zones)
    |> result.replace_error(Blocked(
      bot:,
      reason: "the zone family names no landing zone",
    )),
  )
  use bot <- result.map(entered_world(bot, zone:, what: "the landing"))
  Bot(..bot, world: bot.now_world)
}

/// The bot in the world its last 0xAD entered: what it held of the world it left (its own
/// unit, position, zone and the units it saw) is dropped for what the frames since that 0xAD
/// tell, and its 0x636 is answered with 0x635 and the terrain of `zone` loaded with 0xF2.
pub fn entered_world(
  bot: Bot,
  zone zone: Int,
  what what: String,
) -> Result(Bot, Halt) {
  let heard = bot_state.frames_of(bot)
  let worlds = bot_frames.enter_worlds_in(heard)
  let frames = bot_frames.at_enter_world(heard, nth: worlds).1
  use own <- result.try(
    game_client.player_created_in(frames:)
    |> result.replace_error(Blocked(
      bot:,
      reason: what <> " held no 0x262 of the player",
    )),
  )
  let bot =
    Bot(
      ..bot,
      worlds:,
      own: own.unit_id,
      max_health: hearing.full_health(
        bot,
        frames:,
        own: own.unit_id,
        or: max_health_of(unit: own),
      ),
      health: bot_frames.own_health_in(frames:, own: own.unit_id, or: None),
      kept: Kept(..bot.kept, moves: dict.new(), killer: None),
      at: game_client.placed_at(unit: own),
      zone:,
      visiting_from: None,
      // Unit ids start again in a new world, so an old one would name another unit.
      slots: dict.map_values(bot.slots, fn(_, slot) {
        bot_state.Slot(..slot, used: set.new())
      }),
      waited: set.new(),
      pools: hearing.pools_after(dict.new(), frames:, own: own.unit_id),
      map_ahead_ms: hearing.ahead(
        of: bot.env.now(),
        held: own.tail.server_time_estimate_start - bot.env.now(),
        frames:,
      ),
      units: hearing.hear(units: bot_state.no_units(), frames:),
    )
  answer_the_grant(bot, frames:, what:)
}

/// The bot once it has entered every world the server moved it to, which a 0xAD past the last
/// one it entered says: the move home at a use of the housing hologram, a Holocrypt's join,
/// or the yes at a zone's exit. It waits for the new world's 0x636. The frames name no zone,
/// so it reports the one it was in, unless the route goes on in another in that world
/// (`Route.moved`): then it enters that zone and `arrived` in it.
pub fn followed(bot: Bot) -> Result(Bot, Halt) {
  use <- bool.guard(when: !moved_on(bot:), return: Ok(bot))
  let grants = fn(frames: List(Frame)) {
    list.any(frames, fn(frame) {
      frame.message_id == client_control_granted.message_id
    })
  }
  let entered = bot_frames.enter_worlds_in(bot_state.frames_of(bot))
  let bot = case
    grants(bot_frames.at_enter_world(bot_state.frames_of(bot), nth: entered).1)
  {
    True -> bot
    False ->
      hearing.read_until(bot, what: "0x636 of the new world", found: grants)
  }
  case onward_of(bot) {
    None -> entered_world(bot, zone: bot.zone, what: "the new world")
    Some(onward) -> {
      // Only a new leg tells what is left behind, and asking costs a check of every quest.
      let refusals = case onward.leg {
        NewLeg -> left_behind(bot)
        SameLeg -> Ok(quest_plan.no_refusals)
      }
      use bot <- result.map(entered_world(
        bot,
        zone: onward.zone,
        what: "the next zone's world",
      ))
      arrived(bot, onward:, refusals:)
    }
  }
}

/// The zone the route goes on in, in the World the server last moved the bot to.
fn onward_of(bot: Bot) -> Option(Onward) {
  use going <- option.then(bot.going)
  use world_id <- option.then(bot.now_world)
  use at <- option.then(bot.now_at)
  going.route.moved(world_id, at)
}

/// Whether the bot read a 0xAD of a world it has not entered.
pub fn moved_on(bot bot: Bot) -> Bool {
  bot_frames.enter_worlds_in(bot_state.frames_of(bot)) > bot.worlds
}
