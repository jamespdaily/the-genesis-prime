//// The only code that goes through a door: a start zone's exit and the doors of
//// `bots/route_bot/doors`.
////
//// ```
//// wait out the fight ─▶ a creature: press ─▶ a question? yes (0x805) : its cast time passes
////                    ├▶ a portal: use (0xB3)
////                    └▶ a pad: within 2 m? step off ─▶ step on
////                   ─▶ the timers of 0 ms ─▶ wait for a 0xAD
//// ```
////
//// This module enters no world: `entering.followed` does, at the bot's next turn, for a
//// move read here or later.
////
//// | What goes wrong | What happens |
//// |---|---|
//// | A fight does not end, no unit stands, a refused press, a broken cast, nobody is moved | A door is tried twice, then its quest is set aside by the door's name. A start exit is tried once and marked tried. |
//// | A door on the way back to the leg's ground fails | The run stops and says so. |
//// | The bot dies at the door | The death is answered, and the three-deaths rule stays. |
//// | The bot dies on the way back | The death is answered, and the third stops the run. |
//// | A move is read in the rest steps or in the step off a pad | Nothing more is pressed or stepped on. |
//// | The move comes after the bot gave up | `entering.followed` enters that world. |

import bots/aside_kind
import bots/quest_bot
import bots/quest_plan
import bots/route_bot/bot_state.{
  type Bot, type Halt, AtExit, Blocked, Bot, Going, OnStep, Stopped, Units,
}
import bots/route_bot/doors.{type Door, Door, Pressed, Stepped}
import bots/route_bot/dying
import bots/route_bot/entering
import bots/route_bot/fights
import bots/route_bot/hearing
import bots/route_bot/moving
import bots/route_bot/presses
import bots/route_bot/quests
import bots/route_bot/stops.{StuckAfterTheLanding}
import bots/route_bot/waiting
import bots/silence
import genesis_prime/data/message/interaction_result
import genesis_prime/data/world/start_place.{type Place}
import gleam/bool
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set

/// The tries of a door, as a ride's: a hit breaks a cast.
const door_tries = 2

/// A bot this near a pad stands on it: it steps off before it steps on.
const on_pad_metres = 2.0

/// How far off a pad the bot steps.
const off_pad_metres = 3.0

/// Leaves by a start zone's exit, with the units used for the goals before it free again. A
/// death there is answered as a hunt's is, and the third leaves the exit tried for this zone,
/// as does every other way of not moving: no unit stands, no answer, a refused press, a yes
/// that moves nobody (`zone_exit.StepsUndone`).
pub fn leave(bot: Bot, creature creature: Int) -> Result(Bot, Halt) {
  let #(bot, moved) = taken(bot, press_through(_, creature:), left: 1)
  case moved {
    Ok(Nil) -> Ok(bot)
    Error(halt) -> {
      use <- bool.lazy_guard(when: !bot_state.is_dead(bot:), return: fn() {
        Ok(exit_tried(bot))
      })
      dying.answered_up_to_the_limit(
        bot:,
        died: AtExit,
        halt:,
        at_the_limit: fn(bot) { Ok(exit_tried(bot)) },
      )
    }
  }
}

/// Goes through the door the action needs. A door that moves nobody sets the action's quest
/// aside, named by the door.
pub fn through(
  bot: Bot,
  door door: Door,
  action action: quest_plan.Action,
) -> Result(Bot, Halt) {
  let #(bot, moved) = taken(bot, by(_, door:), left: door_tries)
  case moved {
    Ok(Nil) -> Ok(bot)
    Error(halt) -> {
      use <- bool.lazy_guard(when: bot_state.is_dead(bot:), return: fn() {
        let quest_id = option.map(quest_plan.named(action:), fn(at) { at.0 })
        let died = OnStep(quest_id:)
        use bot <- result.map(dying.answer_the_death(bot:, died:, halt:))
        dying.given_up(bot, action:, died:)
      })
      case
        quest_plan.passing(
          action:,
          kind: aside_kind.NeedsRide,
          reason: doors.name(door:) <> " moved the bot nowhere: " <> why(halt),
        )
      {
        Some(pass) ->
          Ok(Bot(..bot, log: quest_plan.sent(log: bot.log, action: pass)))
        None -> Error(halt)
      }
    }
  }
}

/// Takes a door of the way back to the leg's ground, which everything done there needs: a
/// run that cannot stops, and so does one whose bot dies on the way as often as `dying`
/// allows.
pub fn back(bot: Bot, door door: Door) -> Result(Bot, Halt) {
  let #(bot, moved) = taken(bot, by(_, door:), left: door_tries)
  case moved {
    Ok(Nil) -> Ok(bot)
    Error(halt) -> {
      use <- bool.lazy_guard(when: !bot_state.is_dead(bot:), return: fn() {
        Error(no_way_back(bot, reason: why(halt)))
      })
      dying.answered_up_to_the_limit(
        bot:,
        died: OnStep(quest_id: None),
        halt:,
        at_the_limit: fn(bot) {
          Error(no_way_back(bot, reason: "the bot's unit died on it too often"))
        },
      )
    }
  }
}

fn no_way_back(bot: Bot, reason reason: String) -> Halt {
  Stopped(bot:, stop: StuckAfterTheLanding(step: "the way back", reason:))
}

fn why(halt: Halt) -> String {
  case halt {
    Blocked(reason:, ..) -> reason
    Stopped(stop:, ..) -> stops.describe(stop:)
  }
}

/// The bot holds no unit as used: it takes no slot's work through a door.
fn freed(bot: Bot) -> Bot {
  Bot(..bot, working: None, units: Units(..bot.units, spent: set.new()))
}

/// `tried`, with what it read folded into the log of the bot and of the halt.
fn taken(
  bot: Bot,
  way: fn(Bot) -> Result(Bot, Halt),
  left left: Int,
) -> #(Bot, Result(Nil, Halt)) {
  let began = list.length(bot.chunks)
  let #(bot, moved) = tried(bot, way, left:)
  #(
    hearing.heard_since(bot:, began:),
    result.map_error(moved, hearing.heard_by_halt(_, began:)),
  )
}

/// Tries the way until the bot reads a move, `left` times at most and no more once its unit
/// is dead: the bot after the last try, and why it moved nowhere.
fn tried(
  bot: Bot,
  way: fn(Bot) -> Result(Bot, Halt),
  left left: Int,
) -> #(Bot, Result(Nil, Halt)) {
  let #(bot, halt) = case once(bot, way) {
    Ok(bot) -> #(bot, Blocked(bot:, reason: "nobody was moved"))
    Error(halt) -> #(bot_state.halted_bot(halt), halt)
  }
  case entering.moved_on(bot:), bot_state.is_dead(bot:) || left <= 1 {
    True, _ -> #(bot, Ok(Nil))
    False, True -> #(bot, Error(halt))
    False, False -> tried(bot, way, left: left - 1)
  }
}

/// One try of the way, out of a fight and with no unit held as used, as the try before it
/// holds the one it pressed.
fn once(bot: Bot, way: fn(Bot) -> Result(Bot, Halt)) -> Result(Bot, Halt) {
  let #(bot, peaceful) =
    fights.out_of_combat(freed(bot), tries: fights.approach_tries)
  // A move read in the rest steps: the way's units are of the world left.
  use <- bool.guard(when: entering.moved_on(bot:), return: Ok(bot))
  case peaceful {
    False -> Error(Blocked(bot:, reason: "the fight does not end"))
    True -> way(bot)
  }
}

fn by(bot: Bot, door door: Door) -> Result(Bot, Halt) {
  case door {
    Door(way: Pressed(creature:), ..) ->
      case quest_plan.portal(tables: bot.env.sources.tables, creature:) {
        // A portal has no spell to cast: the client uses it.
        True ->
          quests.use_creature(bot:, creature:)
          |> result.map(moved_after_the_timers)
        False -> press_through(bot, creature:)
      }
    Door(way: Stepped(pad:), ..) -> step_onto(bot, pad:)
  }
}

/// Presses the creature, says yes where its cast asks (0x805 with result 1), else lets the
/// cast time pass, and looks for the move (0xAD). Where the silence is `Open` the move is
/// looked for until the wait runs out.
fn press_through(bot: Bot, creature creature: Int) -> Result(Bot, Halt) {
  use #(bot, cast_id, _) <- result.map(
    presses.pressed(bot, creatures: [creature]),
  )
  let bot = case
    quest_plan.cast_interaction_base(
      sources: bot.env.sources,
      log: bot.log,
      creature:,
    )
  {
    Ok(spell4_base_id) -> {
      let #(answered, have) =
        quest_bot.answer_window(
          game: bot.game,
          have: bot.have,
          read: bot.env.reading,
          cast_id:,
          spell4_base_id:,
          result: interaction_result.Succeeded,
        )
      hearing.took(bot:, frames: answered.frames, have:)
    }
    Error(Nil) -> {
      bot.env.advance(presses.cast_ms_for(bot, creature:, planned: 0))
      bot
    }
  }
  moved_after_the_timers(bot)
}

/// Steps onto the pad: the server moves a player who steps onto one, not one who stands on it.
fn step_onto(bot: Bot, pad pad: Place) -> Result(Bot, Halt) {
  let onto = #(start_place.x(pad), start_place.y(pad), start_place.z(pad))
  use bot <- result.try(
    case
      moving.squared_distance(bot.at, onto) <=. on_pad_metres *. on_pad_metres
    {
      True -> moving.move(bot, to: #(onto.0 +. off_pad_metres, onto.1, onto.2))
      False -> Ok(bot)
    },
  )
  // A move read in the step off: the pad is in the world left.
  use <- bool.guard(when: entering.moved_on(bot:), return: Ok(bot))
  use bot <- result.map(moving.move(bot, to: onto))
  moved_after_the_timers(bot)
}

fn moved_after_the_timers(bot: Bot) -> Bot {
  let bot = hearing.timers_fired(bot)
  case
    waiting.waited_out_since(
      bot:,
      since: silence.clock(silence: bot.env.silence),
      found: entering.moved_on,
    )
  {
    Ok(bot) -> bot
    Error(unfound) -> unfound.state
  }
}

fn exit_tried(bot: Bot) -> Bot {
  use going <- entering.going_on(bot)
  Going(..going, exit_tried: True)
}
