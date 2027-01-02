//// What the quest bot does when its unit dies: the server's offer, the choice and the limit.

import bots/aside_kind
import bots/death_answer
import bots/fight_plan
import bots/game_client
import bots/quest_plan
import bots/route_bot/bot_state.{
  type Bot, type Died, type Halt, AtExit, Bot, Hunting, OnStep, Stopped,
}
import bots/route_bot/entering
import bots/route_bot/fights
import bots/route_bot/hearing
import bots/route_bot/stops.{ChoiceRefused, NoChoiceOffered, RepeatedDeath}
import bots/route_bot/waiting
import bots/silence
import genesis_prime/data/message/resurrection_window.{type ResurrectionWindow}
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set

/// The bot brought back from a death that is no quest's: at the limit of them, what it died
/// at is given up.
pub fn answered_up_to_the_limit(
  bot bot: Bot,
  died died: Died,
  halt halt: Halt,
  at_the_limit at_the_limit: fn(Bot) -> Result(Bot, Halt),
) -> Result(Bot, Halt) {
  use bot <- result.try(answer_the_death(bot:, died:, halt:))
  case times_died(bot:, died:) >= death_limit {
    True -> at_the_limit(bot)
    False -> Ok(bot)
  }
}

fn times_died(bot bot: Bot, died died: Died) -> Int {
  result.unwrap(dict.get(bot.deaths, died), or: 0)
}

/// The most deaths on one quest the bot plays through: the third ends the run, or on a route
/// sets the quest aside. A guess, that a bot dying three times in one quest's steps will not
/// get through them; no frame says so.
const death_limit = 3

/// On a route, the bot with the action's quest set aside once its deaths on it give it up
/// (`quest_plan.lost_to_deaths`, with `death_limit`).
pub fn given_up(
  bot: Bot,
  action action: quest_plan.Action,
  died died: Died,
) -> Bot {
  let deaths = times_died(bot:, died:)
  let quest_id = case died {
    OnStep(quest_id:) -> quest_id
    Hunting(..) | AtExit -> None
  }
  let too_often = case quest_id, bot.going {
    Some(quest_id), Some(_) ->
      quest_plan.lost_to_deaths(
        log: bot.log,
        quest_id:,
        deaths:,
        limit: death_limit,
      )
    _, _ -> False
  }
  use <- bool.guard(when: !too_often, return: bot)
  let reason =
    stops.describe(stop: RepeatedDeath(
      quest_id:,
      deaths:,
      killer: hearing.killer_of(bot:),
    ))
    <> " at level "
    <> int.to_string(quest_plan.level(log: bot.log))
  case quest_plan.passing(action:, kind: aside_kind.RepeatedDeath, reason:) {
    Some(pass) -> Bot(..bot, log: quest_plan.sent(log: bot.log, action: pass))
    None -> bot
  }
}

/// The bot after its own unit died in this action's step and the server brought it back: it
/// answers the 0x636 the server gave the ghost, as the client does (`opcode.0x635`), then the
/// offer of the death (`answering`). The run goes on from the bot, whose plan names the same
/// quest.
pub fn answer_the_death(
  bot bot: Bot,
  died died: Died,
  halt halt: Halt,
) -> Result(Bot, Halt) {
  let began = list.length(bot.chunks)
  hearing.echo_controls(
    bot:,
    frames: game_client.after_death_of(
      frames: bot_state.frames_of(bot),
      unit: bot.own,
    ),
  )
  use answered <- result.try(answering(bot:, died:, halt:))
  let bot = hearing.heard_since(bot: answered, began:)
  // A route wakes among what killed it: it leaves before it fights again.
  case bot.going, bot_state.is_dead(bot:) {
    Some(_), False -> fights.walked_off(bot)
    _, _ -> Ok(bot)
  }
}

/// The bot once it told the death in hand with the creatures that struck it since it was last
/// alone and rested, which it begins to count again, and those creatures.
fn told_the_death(bot bot: Bot, died died: Died) -> #(Bot, List(Int)) {
  let strikers =
    set.to_list(bot.foes.strikers)
    |> list.filter_map(dict.get(bot.units.creatures, _))
    |> list.unique
    |> list.sort(int.compare)
  let level = quest_plan.level(log: bot.log)
  bot.env.told(bot_state.Fell(died:, level:, strikers:))
  let foes = fight_plan.Foes(..bot.foes, strikers: set.new())
  #(Bot(..bot, foes:), strikers)
}

/// The bot with the death in hand counted. A hunt's death is not counted when a creature of
/// its prey that the zone's hunts still picked struck the bot: each such creature is left out
/// of them instead, however much of the harm another unit did. So each death of a hunt that is
/// not counted leaves one creature fewer to die to.
fn judged(bot bot: Bot, died died: Died, strikers strikers: List(Int)) -> Bot {
  let counted = fn() {
    let deaths = times_died(bot:, died:) + 1
    Bot(..bot, deaths: dict.insert(bot.deaths, died, deaths))
  }
  case died, bot.going {
    Hunting(..), Some(going) -> {
      let killers = set.intersection(set.from_list(strikers), going.prey)
      case set.is_subset(killers, of: going.left_out_of_hunts) {
        True -> counted()
        False ->
          entering.leave_out(
            bot,
            creatures: killers,
            why: fight_plan.KilledTheBot,
          )
      }
    }
    _, _ -> counted()
  }
}

/// The bot after it answered the offer of its unit's death: with one 0x15a of its own unit
/// (`death_answer`: Wake Here, or Holocrypt when Wake Here is not offered, after the offer's
/// countdown), and again with the next offer when the server brought the unit back and killed
/// it again in the frames it wrote after the choice. The halt stands when the server made no
/// offer (a bot that cannot be brought back cannot go on). The run ends in a stop when this is
/// the third death on the quest (`death_limit`), when the offer holds no choice the bot takes,
/// or when the unit is dead after the choice and no 0x88c brought it back: a refused 0x15a is
/// a warning in the log and no frame (`life.life_message`), so the stop names what it wrote.
fn answering(
  bot bot: Bot,
  died died: Died,
  halt halt: Halt,
) -> Result(Bot, Halt) {
  case bot.offer {
    None ->
      without_offer(
        bot:,
        died:,
        halt:,
        waiting_for: "the offer for the death of the bot's unit",
      )
    Some(offer) -> {
      let #(bot, strikers) = told_the_death(bot:, died:)
      let bot = judged(bot:, died:, strikers:)
      let deaths = times_died(bot:, died:)
      // A route answers every death, and gives up what the bot died at (`given_up`,
      // `died_hunting`).
      let ends_the_run = deaths >= death_limit && option.is_none(bot.going)
      use <- bool.guard(
        when: ends_the_run,
        return: Error(Stopped(
          bot:,
          stop: RepeatedDeath(
            quest_id: case died {
              OnStep(quest_id:) -> quest_id
              Hunting(..) | AtExit -> None
            },
            deaths:,
            killer: hearing.killer_of(bot:),
          ),
        )),
      )
      use chosen <- result.try(chosen(bot:, offer:, waited_ms: 0))
      case chosen {
        Closed(bot:) ->
          without_offer(
            bot:,
            died:,
            halt:,
            waiting_for: "the bot's unit alive after its offer closed",
          )
        Chose(bot:, offer:, choice:) ->
          after_the_choice(bot:, offer:, choice:, died:, halt:)
      }
    }
  }
}

/// The bot after it sent its choice of the offer, and read what the server wrote in answer: the
/// 0x88c of its unit alive means the server took the choice, and a unit dead again in the same
/// frames is a new death (`answering`); a unit dead with no 0x88c alive is a refused choice
/// where the read is final, and the answer not yet come where it is not (`the_answer`).
fn after_the_choice(
  bot bot: Bot,
  offer offer: ResurrectionWindow,
  choice choice: Int,
  died died: Died,
  halt halt: Halt,
) -> Result(Bot, Halt) {
  game_client.choose_resurrection(game: bot.game, unit_id: bot.own, choice:)
  let since = silence.clock(silence: bot.env.silence)
  the_answer(
    bot: hearing.settle_answering_controls(Bot(..bot, offer: None)),
    offer:,
    choice:,
    died:,
    halt:,
    since:,
  )
}

/// The bot after the server's answer to the choice, which the newest read holds or the
/// reads after it will: a new death goes on to the next offer (`answering`), and a unit dead
/// with no 0x88c alive is silence. Where the silence is `Final` that is the refused choice.
/// Where it is `Open` the bot reads again until the unit is alive or the wait that began
/// `since` milliseconds ago on the clock runs out, which raises `Silent`: a refused 0x15a is a
/// warning in the log and no frame (`life.life_message`), so a refusal and an answer not yet
/// come look the same.
fn the_answer(
  bot answered: Bot,
  offer offer: ResurrectionWindow,
  choice choice: Int,
  died died: Died,
  halt halt: Halt,
  since since: Int,
) -> Result(Bot, Halt) {
  case bot_state.is_dead(bot: answered), unit_came_back(bot: answered) {
    True, False ->
      case
        waiting.waited_since(
          bot: answered,
          since:,
          found: fn(read) {
            !bot_state.is_dead(bot: read) || unit_came_back(bot: read)
          },
          waiting_for: "the answer to resurrection choice "
            <> int.to_string(choice),
        )
      {
        Ok(read) -> the_answer(bot: read, offer:, choice:, died:, halt:, since:)
        Error(bot) ->
          Error(Stopped(
            bot:,
            stop: ChoiceRefused(
              choice:,
              offered: offer.choices,
              frame_count: list.length(hearing.newest_read(bot:)),
            ),
          ))
      }
    True, True -> answering(bot: answered, died:, halt:)
    False, _ -> Ok(answered)
  }
}

/// Whether the newest read holds the 0x88c that brings the bot's own unit back (the dead bit
/// clear).
fn unit_came_back(bot bot: Bot) -> Bool {
  list.contains(game_client.deaths_in(frames: hearing.newest_read(bot:)), #(
    bot.own,
    False,
  ))
}

/// The bot that holds no offer to answer: alive, it goes on. Dead, where the silence is `Final`
/// the halt stands, from this bot, since a bot that cannot be brought back cannot go on. Where
/// it is `Open` the bot reads again for an offer or its unit alive (`waited_for`, which names
/// `waiting_for` when the wait runs out): an offer is answered (`answering`), a unit alive goes
/// on.
fn without_offer(
  bot bot: Bot,
  died died: Died,
  halt halt: Halt,
  waiting_for waiting_for: String,
) -> Result(Bot, Halt) {
  use <- bool.guard(when: !bot_state.is_dead(bot:), return: Ok(bot))
  let offered_or_alive = fn(read: Bot) {
    option.is_some(read.offer) || !bot_state.is_dead(bot: read)
  }
  case waiting.waited_for(bot:, found: offered_or_alive, waiting_for:) {
    Error(bot) -> Error(bot_state.in_halt(halt:, change: fn(_) { bot }))
    Ok(read) ->
      case bot_state.is_dead(bot: read) {
        True -> answering(bot: read, died:, halt:)
        False -> Ok(read)
      }
  }
}

/// What the wait for an offer's countdown came to.
type Chosen {
  /// The countdown has run: the bot sends this choice of this offer, the newest it holds.
  Chose(bot: Bot, offer: ResurrectionWindow, choice: Int)
  /// The server closed the window while the bot waited, and holds no offer.
  Closed(bot: Bot)
}

/// The choice the offer gives once its countdown has run: each wait the rule names moves the
/// clock by that many milliseconds and reads, and the rule is asked again with the time waited
/// and the offer the bot holds after the read, so it ends in a choice, a stop, or a window the
/// server closed.
fn chosen(
  bot bot: Bot,
  offer offer: ResurrectionWindow,
  waited_ms waited_ms: Int,
) -> Result(Chosen, Halt) {
  case death_answer.answer(offer:, waited_ms:) {
    death_answer.Choose(choice:) -> Ok(Chose(bot:, offer:, choice:))
    death_answer.Wait(ms:) -> {
      bot.env.advance(ms)
      let waited = hearing.settle_answering_controls(bot)
      case waited.offer {
        Some(offer) -> chosen(bot: waited, offer:, waited_ms: waited_ms + ms)
        None -> Ok(Closed(bot: waited))
      }
    }
    death_answer.Stop(choices:) ->
      Error(Stopped(bot:, stop: NoChoiceOffered(choices:)))
  }
}
