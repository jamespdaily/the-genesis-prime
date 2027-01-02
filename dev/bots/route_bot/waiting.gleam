//// How the quest bot waits for what it did to show, and what it makes of a quiet read.

import bots/bag_keeping
import bots/fight_bot
import bots/quest_bot
import bots/quest_plan
import bots/route_bot/bot_state.{type Bot, type Halt, Blocked, Stopped}
import bots/route_bot/hearing
import bots/route_bot/stops.{
  EventWonUncounted, ServerRefused, StuckAfterTheLanding,
}
import bots/silence
import bots/socket_failure
import bots/soldier_hold
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/table/id.{type PathSoldierEventId}
import gleam/bool
import gleam/dict
import gleam/list
import gleam/option
import gleam/result

/// The halt of a step whose accept or hand-in the server answered with a generic error, which
/// names the error's code; any other halt as it is.
pub fn naming_the_refusal(
  halt halt: Halt,
  action action: quest_plan.Action,
) -> Halt {
  let bot = bot_state.halted_bot(halt)
  let refusal =
    option.to_result(bot.asked, Nil)
    |> result.try(fn(began) {
      bag_keeping.refusal_in(hearing.read_since(bot:, began:))
    })
  case refusal, bot.landed {
    Error(Nil), _ -> halt
    Ok(code), True ->
      Stopped(bot:, stop: ServerRefused(step: stops.name_of(action:), code:))
    Ok(code), False -> Blocked(bot:, reason: bag_keeping.words(code:))
  }
}

/// Goes on once the log shows the change the action was for. Evidence is judged before time.
/// Where the silence is `Final` the plan's bound on reads decides an absence; where it is
/// `Open` the absence is pending, whatever the plan's read count says, until the silence's
/// wait runs out (`awaited`).
pub fn judged(
  bot bot: Bot,
  action action: quest_plan.Action,
  before before: quest_plan.Log,
) -> Result(Bot, Halt) {
  judged_since(
    bot:,
    action:,
    before:,
    since: silence.clock(silence: bot.env.silence),
  )
}

/// `judged` for an action whose first judgement was `since` milliseconds on the silence's clock.
fn judged_since(
  bot bot: Bot,
  action action: quest_plan.Action,
  before before: quest_plan.Log,
  since since: Int,
) -> Result(Bot, Halt) {
  let judgement = quest_plan.judge(action:, before:, after: bot.log)
  use <- bool.guard(when: judgement == quest_plan.Brought, return: Ok(bot))
  let verdict = awaited(bot:, since:, news_decides: bot_state.is_dead(bot:))
  let read_again = fn() {
    let began = list.length(bot.chunks)
    judged_since(
      bot: hearing.heard_since(bot: hearing.settle(bot), began:),
      action:,
      before:,
      since:,
    )
  }
  case verdict, judgement {
    silence.Pending, _ | silence.PlanDecides, quest_plan.ReadAgain ->
      read_again()
    // A wait for the grant that ends on no grant plans the same wait again while the plan's
    // reads are not spent, so its reads are the least a wait for the grant makes.
    silence.TimedOut(..), quest_plan.ReadAgain
      if action == quest_plan.AwaitUpdate(quest_plan.Grant)
    -> read_again()
    silence.TimedOut(wait_ms:), _ -> timed_out(bot:, action:, wait_ms:)
    silence.PlanDecides, _ -> exhausted(bot:, action:)
  }
}

/// What the silence of the bot's env makes of a read that held no evidence, `since`
/// milliseconds on its clock after the action was sent. `news_decides` is whether what the
/// bot already read settles the absence (its own unit marked dead: the death flow takes it).
fn awaited(
  bot bot: Bot,
  since since: Int,
  news_decides news_decides: Bool,
) -> silence.Verdict {
  silence.next(
    silence: bot.env.silence,
    elapsed_ms: silence.clock(silence: bot.env.silence) - since,
    news_decides:,
  )
}

/// The bot after the first read that satisfies `found`, where the silence is `Open`: it reads
/// again, answering each 0x636 the read holds, until a read does or the silence's wait, which
/// began when the bot came here, runs out. That raises `socket_failure.Silent` for `waiting_for`:
/// the tool's timeout, never a game verdict. Evidence is judged before time, so a read that
/// satisfies `found` in the last moment of the wait counts. Where the silence is `Final` the
/// bot reads nothing and the bot as it is comes back as the `Error`, for the caller's rule to
/// decide from the absence. The caller folds the reads into the log (`heard_since`).
pub fn waited_for(
  bot bot: Bot,
  found found: fn(Bot) -> Bool,
  waiting_for waiting_for: String,
) -> Result(Bot, Bot) {
  waited_since(
    bot:,
    since: silence.clock(silence: bot.env.silence),
    found:,
    waiting_for:,
  )
}

/// `waited_for` for a wait that began `since` milliseconds on the silence's clock: the wait
/// that ran out is the tool's timeout.
pub fn waited_since(
  bot bot: Bot,
  since since: Int,
  found found: fn(Bot) -> Bool,
  waiting_for waiting_for: String,
) -> Result(Bot, Bot) {
  waited_out_since(bot:, since:, found:)
  |> fight_bot.silent_when_out(waiting_for:)
}

/// The wait of `fight_bot.waited_out` over reads that answer each 0x636, that began `since`
/// milliseconds on the silence's clock: its end with no evidence comes back as the `Error`,
/// for the caller that has another place to try.
pub fn waited_out_since(
  bot bot: Bot,
  since since: Int,
  found found: fn(Bot) -> Bool,
) -> Result(Bot, fight_bot.Unfound(Bot)) {
  fight_bot.waited_out(
    state: bot,
    silence: bot.env.silence,
    since:,
    read: hearing.settle_answering_controls,
    found:,
  )
}

/// The end of a wait for the action's evidence that ran out after `wait_ms`: the tool's
/// timeout, a `socket_failure.Silent` that names the step, and never a game verdict. The wait
/// for the next quest's grant is no failure: an end of the route has no grant, as under `Final`.
fn timed_out(
  bot bot: Bot,
  action action: quest_plan.Action,
  wait_ms wait_ms: Int,
) -> Result(Bot, Halt) {
  case action {
    quest_plan.AwaitUpdate(quest_plan.Grant) -> Ok(bot)
    _ ->
      socket_failure.fail(socket_failure.Silent(
        waiting_for: stops.name_of(action:),
        wait_ms:,
      ))
  }
}

/// The bot, or its halt, once the plan's bound on reads is spent with no evidence of the
/// action's change.
fn exhausted(
  bot bot: Bot,
  action action: quest_plan.Action,
) -> Result(Bot, Halt) {
  case action {
    quest_plan.AwaitUpdate(quest_plan.Grant) -> Ok(bot)
    quest_plan.Hold(event:, ..) ->
      Error(Stopped(bot:, stop: EventWonUncounted(event_id: event.id.value)))
    quest_plan.Accept(..)
    | quest_plan.AcceptByCall(..)
    | quest_plan.Visit(..)
    | quest_plan.Talk(..)
    | quest_plan.UseUnit(..)
    | quest_plan.Press(..)
    | quest_plan.PressOneOf(..)
    | quest_plan.PressElseSlay(..)
    | quest_plan.UseTool(..)
    | quest_plan.UseToolAlone(..)
    | quest_plan.VisitZone(..)
    | quest_plan.Project(..)
    | quest_plan.Slay(..)
    | quest_plan.PassThrough(..)
    | quest_plan.DestroyTurret(..)
    | quest_plan.Depart(..)
    | quest_plan.TurnIn(..)
    | quest_plan.AwaitUpdate(quest_plan.StateOf(..))
    | quest_plan.AwaitUpdate(quest_plan.StandIn(..)) ->
      case bot.landed {
        True ->
          Error(Stopped(
            bot:,
            stop: StuckAfterTheLanding(
              step: stops.name_of(action:),
              reason: "brought no relevant change",
            ),
          ))
        False ->
          Error(Blocked(
            bot:,
            reason: stops.name_of(action:) <> " brought no relevant change",
          ))
      }
    quest_plan.Pass(..) | quest_plan.Finished | quest_plan.Stop(..) -> Ok(bot)
  }
}

/// The bot after the go of a cast of this cast time. A cast with none goes at once, and one
/// with several goes may write its progress with the first, so either has its progress in
/// the read that confirmed the press: the cast time passes, and what its later goes wrote is
/// read with nothing asked of it. Else the cast time passes and the go is read (`went`).
pub fn gone(bot bot: Bot, cast_ms cast_ms: Int) -> Result(Bot, Halt) {
  let progressed =
    list.any(hearing.newest_read(bot:), fn(frame) {
      frame.message_id == quest_objective_progress.message_id
    })
  case progressed, cast_ms {
    True, 0 -> Ok(bot)
    True, _ -> {
      bot.env.advance(cast_ms)
      Ok(hearing.settle(bot))
    }
    False, _ -> {
      bot.env.advance(cast_ms)
      went(bot:)
    }
  }
}

/// The bot after the go of the cast it let the cast time of pass, read for the objective's new
/// progress. A cast that wrote none because the bot's own unit died, or because the server has
/// nothing more to write, is the halt of the bot as it read it (`unwent`).
pub fn went(bot bot: Bot) -> Result(Bot, Halt) {
  case
    quest_bot.went(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      silence: bot.env.silence,
      own: bot.own,
    )
  {
    Ok(#(went, have)) -> Ok(hearing.took(bot:, frames: went.frames, have:))
    Error(unmet) -> Error(unwent(bot:, unmet:))
  }
}

/// The halt of a go that wrote no objective progress. The bot has read what it did write, so
/// a bot whose own unit died is a dead bot's halt, which the death flow takes past the landing.
fn unwent(bot bot: Bot, unmet unmet: quest_bot.Unmet) -> Halt {
  case unmet {
    quest_bot.Died(frames:, have:) ->
      Blocked(
        bot: hearing.took(bot:, frames:, have:),
        reason: "the bot's own unit died (0x88c) in the cast, which wrote no objective progress (0x361)",
      )
    quest_bot.NothingMore(frames:, have:) ->
      Blocked(
        bot: hearing.took(bot:, frames:, have:),
        reason: "the cast's go wrote no objective progress (0x361) and the server has nothing more to write",
      )
  }
}

/// The bot after it read for what the server tells of the event: at once, then after
/// `soldier_hold.answer_wait_ms` of the bot's time. Under an open silence an absence is still
/// pending until that wait ends.
pub fn answered(bot: Bot, event_id event_id: PathSoldierEventId) -> Bot {
  let told = fn(bot: Bot) { dict.has_key(bot.holdouts, event_id) }
  let bot = hearing.settle(bot)
  use <- bool.guard(when: told(bot), return: bot)
  bot.env.advance(soldier_hold.answer_wait_ms)
  let bot = hearing.settle(bot)
  use <- bool.guard(when: told(bot), return: bot)
  case
    waited_out_since(
      bot:,
      since: silence.clock(silence: bot.env.silence),
      found: told,
    )
  {
    Ok(bot) -> bot
    Error(unfound) -> unfound.state
  }
}
