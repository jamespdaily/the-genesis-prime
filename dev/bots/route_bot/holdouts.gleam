//// The quest bot's Soldier holdouts: the start, the waves and the win or loss.

import bots/fight_plan
import bots/quest_plan
import bots/route_bot/bot_state.{
  type Bot, type Halt, type Point, Blocked, Bot, OnStep, Stopped, Units,
}
import bots/route_bot/dying
import bots/route_bot/fights
import bots/route_bot/finding.{StoredSpawn}
import bots/route_bot/hearing
import bots/route_bot/moving
import bots/route_bot/presses
import bots/route_bot/quests
import bots/route_bot/stops.{EventLost, EventNotStarted}
import bots/route_bot/waiting
import bots/soldier_hold
import genesis_prime/data/message/soldier_event_result.{type SoldierEventResult}
import genesis_prime/data/world/soldier_event
import gleam/bool
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set

/// Holds the event until it is won (`soldier_hold`), one start at its starter at a time, and
/// stops once `soldier_hold.most_losses` are lost. `lost` is the results of the losses so far,
/// the latest first. Before a start the bot is out of its fight and rested.
pub fn hold(
  bot: Bot,
  quest_id quest_id: Int,
  event event: soldier_event.Event,
  start start: quest_plan.Start,
  lost lost: List(SoldierEventResult),
) -> Result(Bot, Halt) {
  use <- bool.guard(
    when: list.length(lost) >= soldier_hold.most_losses,
    return: Error(Stopped(
      bot:,
      stop: EventLost(
        event_id: event.id.value,
        results: list.reverse(list.map(lost, soldier_event_result.to_value)),
      ),
    )),
  )
  use bot <- result.try(case dict.get(bot.holdouts, event.id) {
    Ok(soldier_hold.Running) -> Ok(bot)
    _ -> {
      let #(bot, _) = fights.out_of_combat(bot, tries: fights.save_combat_tries)
      result.try(fights.rested(bot:, before: None), fights.with_bar)
    }
  })
  use #(bot, starter) <- result.try(started(bot, event:, start:, uses: 1))
  use #(bot, ending) <- result.try(held(
    bot,
    quest_id:,
    event:,
    starter:,
    idle_ms: 0,
  ))
  case ending {
    None -> Ok(bot)
    Some(result) -> hold(bot, quest_id:, event:, start:, lost: [result, ..lost])
  }
}

/// The bot with the event running, and where its starter stands. An event that does not run,
/// one whose use by a goal of its own did not already start it, is started at the starter
/// (`start`), and `uses` counts those.
fn started(
  bot: Bot,
  event event: soldier_event.Event,
  start start: quest_plan.Start,
  uses uses: Int,
) -> Result(#(Bot, Point), Halt) {
  let starter = event.starter.value
  let bot = Bot(..bot, units: Units(..bot.units, spent: set.new()))
  use #(bot, _, at) <- result.try(finding.find(bot, [starter], StoredSpawn))
  case dict.get(bot.holdouts, event.id) {
    Ok(soldier_hold.Running) -> Ok(#(bot, at))
    _ -> {
      let bot = Bot(..bot, holdouts: dict.delete(bot.holdouts, event.id))
      use bot <- result.try(used_starter(bot, starter:, start:))
      let bot = waiting.answered(bot, event_id: event.id)
      case dict.has_key(bot.holdouts, event.id) {
        True -> Ok(#(bot, at))
        False if uses < soldier_hold.most_uses ->
          started(bot, event:, start:, uses: uses + 1)
        False ->
          Error(Stopped(
            bot:,
            stop: EventNotStarted(event_id: event.id.value, starter:),
          ))
      }
    }
  }
}

/// Asks the starter to start the event, through to the go of its cast for a use.
fn used_starter(
  bot: Bot,
  starter starter: Int,
  start start: quest_plan.Start,
) -> Result(Bot, Halt) {
  case start {
    quest_plan.ByTalk ->
      quests.talked_to(bot:, creatures: [starter])
      |> result.map(fn(talked) { talked.0 })
    quest_plan.ByPress(cast_ms:) -> pressed_starter(bot, starter:, cast_ms:)
  }
}

/// Uses the starter, through to the go of its cast.
fn pressed_starter(
  bot: Bot,
  starter starter: Int,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  use bot <- result.try(presses.cleared(
    bot,
    creatures: [starter],
    kills_left: presses.kills_to_clear,
  ))
  use #(bot, cast_id, creature) <- result.map(
    presses.pressed_for_goal(bot, creatures: [starter]),
  )
  let cast_ms = presses.cast_ms_for(bot, creature:, planned: cast_ms)
  case
    quest_plan.cast_interaction_base(
      sources: bot.env.sources,
      log: bot.log,
      creature:,
    )
  {
    Ok(spell4_base_id) ->
      presses.windowed(bot:, cast_id:, spell4_base_id:, cast_ms:).0
    Error(Nil) -> {
      bot.env.advance(cast_ms)
      hearing.settle(bot)
    }
  }
}

/// Fights the running event until the server ends it: `None` for a win, else the result of the
/// loss. `idle_ms` is how long no attacker has been in reach, which the event's own time limit
/// bounds.
fn held(
  bot: Bot,
  quest_id quest_id: Int,
  event event: soldier_event.Event,
  starter starter: Point,
  idle_ms idle_ms: Int,
) -> Result(#(Bot, Option(SoldierEventResult)), Halt) {
  use plan <- result.try(fights.plan_of(bot))
  let killer = plan.killer
  let units =
    finding.wanted_in_sight(
      units: bot.units,
      from: starter,
      creatures: soldier_hold.attackers(event:),
    )
    |> list.map(fn(held) {
      #(held.0, moving.place_now(bot:, unit_id: held.0, seen_at: held.1))
    })
  case
    soldier_hold.next(
      told: dict.get(bot.holdouts, event.id),
      dead: bot_state.is_dead(bot:),
      units:,
      starter:,
      from: bot.at,
      stand_metres: killer.stand_metres,
    )
  {
    soldier_hold.Done -> Ok(#(bot, None))
    soldier_hold.Retry(result:) -> Ok(#(bot, Some(result)))
    soldier_hold.Revive(result:) -> {
      use bot <- result.map(dying.answer_the_death(
        bot:,
        died: OnStep(quest_id: Some(quest_id)),
        halt: fights.died(bot),
      ))
      #(bot, Some(result))
    }
    soldier_hold.Strike(unit_id:, unit:, from:) ->
      case struck(bot, unit_id:, unit:, from:, starter:, killer:) {
        Ok(bot) -> held(bot, quest_id:, event:, starter:, idle_ms: 0)
        // A death in the fight is the event's: the next look answers it.
        Error(halt) ->
          case bot_state.is_dead(bot: bot_state.halted_bot(halt)) {
            True ->
              held(
                bot_state.halted_bot(halt),
                quest_id:,
                event:,
                starter:,
                idle_ms: 0,
              )
            False -> Error(halt)
          }
      }
    soldier_hold.Wait -> {
      use <- bool.guard(
        when: idle_ms > event.limit_ms,
        return: Error(Blocked(
          bot:,
          reason: "the event sent no end within its time limit",
        )),
      )
      bot.env.advance(fights.rest_step_ms)
      held(
        hearing.settle_answering_controls(bot),
        quest_id:,
        event:,
        starter:,
        idle_ms: idle_ms + fights.rest_step_ms,
      )
    }
  }
}

/// The fight of one attacker from `from`, as a route fights (`fight_by_turns`). A unit gone
/// before the first press is left. The bot is `holding` the starter for this fight alone.
fn struck(
  bot: Bot,
  unit_id unit_id: Int,
  unit unit: Point,
  from from: Point,
  starter starter: Point,
  killer killer: fight_plan.Press,
) -> Result(Bot, Halt) {
  let fought = {
    let bot = Bot(..bot, holding: Some(starter))
    use ready <- result.try(fights.ready_at(
      bot,
      unit_id:,
      unit:,
      from:,
      killer:,
    ))
    use bot, from <- fights.when_there(ready:, gone: Ok)
    fights.fight_by_turns(
      bot,
      unit_id:,
      from:,
      unit:,
      killer:,
      turns: fights.turns_at_most,
    )
  }
  let let_go = fn(bot) { Bot(..bot, holding: None) }
  fought
  |> result.map(let_go)
  |> result.map_error(bot_state.in_halt(halt: _, change: let_go))
}
