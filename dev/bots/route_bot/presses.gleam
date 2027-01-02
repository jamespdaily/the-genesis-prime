//// The quest bot's presses of a step: an activation, a tool, a cast, a zone and a departure.

import bots/bot_frames
import bots/fight_bot
import bots/fight_plan
import bots/game_client
import bots/press_clearing
import bots/quest_bot
import bots/quest_plan
import bots/route_bot/bot_state.{
  type Bot, type Halt, type Point, Blocked, Bot, Stopped, Units,
}
import bots/route_bot/fights
import bots/route_bot/finding.{StoredSpawn}
import bots/route_bot/hearing
import bots/route_bot/moving
import bots/route_bot/stops.{NoUnitStands, PressRefused}
import bots/route_bot/waiting
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/interaction_result.{type InteractionResult}
import genesis_prime/data/message/quest_objective_progress.{
  type QuestObjectiveProgress,
}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/spell_plan.{type Limits}
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set

/// How the server answered one press: its confirmation (0x7fd), the results of its refusal
/// (0x7fc) matched by the client cast id, or neither.
pub type PressAnswer {
  PressConfirmed(server_cast_id: Int)
  PressRefusedWith(results: List(Int))
  PressUnanswered
}

/// The server's answer to the press with this client cast id among the frames.
pub fn press_answer(
  frames frames: List(Frame),
  client_cast_id client_cast_id: Int,
) -> PressAnswer {
  let confirmed =
    list.filter_map(game_client.casts_in(frames:), fn(event) {
      case event {
        game_client.CastConfirmed(client_cast_id: id, server_cast_id:)
          if id == client_cast_id
        -> Ok(server_cast_id)
        _ -> Error(Nil)
      }
    })
  case confirmed, fight_bot.refusals_in(frames:, cast_id: client_cast_id) {
    [server_cast_id, ..], _ -> PressConfirmed(server_cast_id:)
    [], [_, ..] as results -> PressRefusedWith(results:)
    [], [] -> PressUnanswered
  }
}

/// Presses the activate spell of the nearest unit not yet pressed of any of the ways' creatures,
/// lets the cast time of that unit's creature pass and reads what its go counts.
pub fn press(
  bot bot: Bot,
  ways ways: List(quest_plan.Way),
) -> Result(Bot, Halt) {
  let subject =
    quest_plan.pressing_subject(sources: bot.env.sources, log: bot.log)
  let creatures = list.map(ways, fn(way) { way.creature })
  use bot <- result.try(cleared(bot, creatures:, kills_left: kills_to_clear))
  use #(bot, server_cast_id, creature) <- result.try(pressed_for_goal(
    bot,
    creatures:,
  ))
  use way <- result.try(
    list.find(ways, fn(way) { way.creature == creature })
    |> result.replace_error(Blocked(
      bot:,
      reason: "the unit pressed is of Creature2 "
        <> int.to_string(creature)
        <> ", which no way names",
    )),
  )
  // The cast time of the column the server casts for this player, which the plan, with no
  // log to check it for, may not name.
  let cast_ms = cast_ms_for(bot, creature:, planned: way.cast_ms)
  case
    quest_plan.cast_interaction_base(
      sources: bot.env.sources,
      log: bot.log,
      creature:,
    )
  {
    Ok(spell4_base_id) -> {
      use bot <- result.map(interacted(
        bot:,
        cast_id: server_cast_id,
        spell4_base_id:,
        cast_ms:,
      ))
      // On a route the yes may be an exit's, whose move has to be read before the next
      // action is planned (`followed`).
      case bot.going {
        Some(_) -> hearing.timers_fired(bot)
        None -> bot
      }
    }
    Error(Nil) -> {
      let tables = bot.env.sources.tables
      let death_ms =
        quest_plan.activation_death_ms(tables:, creature:, subject:)
      waiting.gone(bot:, cast_ms: cast_ms + death_ms)
    }
  }
}

/// The cast time of the creature's activate cast for the bot's player, `planned` where it
/// cannot tell one.
pub fn cast_ms_for(
  bot: Bot,
  creature creature: Int,
  planned planned: Int,
) -> Int {
  quest_plan.activation_cast_ms(
    tables: bot.env.sources.tables,
    creature:,
    subject: quest_plan.pressing_subject(sources: bot.env.sources, log: bot.log),
  )
  |> result.unwrap(or: planned)
}

/// The most units the bot kills before one press: a bound of its own, a guess.
pub const kills_to_clear = 12

/// On a route past the landing, the bot beside the unit it is to press once it killed what
/// fights it there (`press_clearing`), when the press is one the server refuses in a fight.
/// Any other press goes out in the fight, since each enemy killed on the way costs the bot
/// health. A fight it cannot end halts the step.
pub fn cleared(
  bot: Bot,
  creatures creatures: List(Int),
  kills_left kills_left: Int,
) -> Result(Bot, Halt) {
  let refused_in_a_fight = fn(creature) {
    quest_plan.activation_needs_calm_caster(
      tables: bot.env.sources.tables,
      creature:,
      subject: quest_plan.pressing_subject(
        sources: bot.env.sources,
        log: bot.log,
      ),
    )
  }
  use <- bool.guard(
    when: option.is_none(bot.going)
      || !bot.landed
      || kills_left == 0
      || !list.any(creatures, refused_in_a_fight),
    return: Ok(bot),
  )
  use #(bot, _) <- result.try(finding.approach_one_of(
    bot,
    creatures,
    present: True,
  ))
  bot.env.advance(fights.rest_step_ms)
  let bot = hearing.heard_all(bot)
  case
    press_clearing.before(
      own: bot.own,
      fighting: bot.units.fighting,
      hostiles: finding.hostile_units(bot) |> result.unwrap([]),
      creatures: bot.units.creatures,
      pressed: creatures,
      from: bot.at,
    )
  {
    press_clearing.Press -> Ok(bot)
    press_clearing.Wait ->
      Ok(fights.out_of_combat(bot, tries: fights.approach_tries).0)
    press_clearing.Kill(creature:) -> {
      use bot <- result.try(fights.slay(
        bot:,
        creatures: [creature],
        kills: 1,
        slaying: fight_plan.ForHunt,
      ))
      cleared(bot, creatures:, kills_left: kills_left - 1)
    }
  }
}

/// The press whose cast the client opens an interaction for, answered as the client answers
/// it: the window began (result 3), the cast time passes, the player succeeded (result 1),
/// at which the server sends the go. Progress the answer's read already holds is the go's.
fn interacted(
  bot bot: Bot,
  cast_id cast_id: Int,
  spell4_base_id spell4_base_id: Int,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  let #(bot, progress) = windowed(bot:, cast_id:, spell4_base_id:, cast_ms:)
  case progress, bot_state.is_dead(bot:) {
    [_, ..], _ -> Ok(bot)
    [], True ->
      Error(Blocked(
        bot:,
        reason: "the bot's own unit died (0x88c) in the interaction, which wrote no objective progress (0x361)",
      ))
    [], False -> waiting.went(bot:)
  }
}

/// The bot after it answered the window of the cast as the client does: it began, the cast
/// time passes and the player succeeded, at which the server sends the go; and the objective
/// progress the last answer's read holds.
pub fn windowed(
  bot bot: Bot,
  cast_id cast_id: Int,
  spell4_base_id spell4_base_id: Int,
  cast_ms cast_ms: Int,
) -> #(Bot, List(QuestObjectiveProgress)) {
  let answer = fn(bot: Bot, result: InteractionResult) {
    let #(answered, have) =
      quest_bot.answer_window(
        game: bot.game,
        have: bot.have,
        read: bot.env.reading,
        cast_id:,
        spell4_base_id:,
        result:,
      )
    #(hearing.took(bot:, frames: answered.frames, have:), answered.progress)
  }
  let #(bot, _) = answer(bot, interaction_result.Started)
  bot.env.advance(cast_ms)
  answer(bot, interaction_result.Succeeded)
}

/// Presses the button of the tool's spell at the nearest unit not yet pressed of any of the
/// creatures (the client's 0x9d, with the unit's position), lets the cast time pass and reads
/// what its go counts. The window a spell opens at the client is answered as the client
/// answers it (`windowed`). A spell that asks for a calm target (`quest_plan.needs_calm_target`)
/// is not pressed at a unit that fights (`find_calm`), and the bot stands at the place beside
/// the unit with the fewest hostile units within their aggro range (`quiet_place`). A press
/// the server refuses ends the path with its refusal.
pub fn use_tool(
  bot bot: Bot,
  spell4_id spell4_id: Int,
  creatures creatures: List(Int),
  cast_ms cast_ms: Int,
  limits limits: Limits,
  wound wound: Option(Int),
) -> Result(Bot, Halt) {
  case wound {
    Some(percent) ->
      use_tool_wounded(
        bot,
        Tool(spell4_id:, creatures:, cast_ms:, limits:),
        until: fights.Wound(percent:, health: None),
      )
    None ->
      use_tool_as_it_is(
        bot:,
        spell4_id:,
        creatures:,
        cast_ms:,
        limits:,
        again: presses_again,
      )
  }
}

/// A tool whose spell asks for a wounded target.
type Tool {
  Tool(spell4_id: Int, creatures: List(Int), cast_ms: Int, limits: Limits)
}

/// The most tries in a row one quest slot's wounded press may lose: a bound of this bot's
/// own, a guess.
const wound_tries_most = 3

/// How a try of a wounded press is lost.
type Loss {
  /// The unit died before the go counted it.
  DiedBeforeCount
  /// The press was refused for its target's condition (281), of a unit that holds no tool.
  RefusedTooHealthy
  /// A unit that holds the tool outlived the bot's fight to kill it.
  HeldUnitLived
}

/// Wounds a unit, presses the tool on it while it lives and then kills it. Before it picks a
/// unit the bot fights nothing, is at full health and has its bar saved, and a unit in sight
/// that holds the tool is killed, not pressed: the spell may refuse it a second time with the
/// same result as a unit too healthy. A count gives the tries back, and with the tries spent
/// the step is blocked.
fn use_tool_wounded(
  bot: Bot,
  tool: Tool,
  until until: fights.Wound,
) -> Result(Bot, Halt) {
  let next = fn(bot: Bot) {
    use_tool_wounded(bot, tool, until: fights.Wound(..until, health: None))
  }
  use bot <- result.try(result.try(
    fights.alone_and_rested(bot:),
    fights.with_bar,
  ))
  case holder_in_sight(bot, tool) {
    Ok(#(unit_id, _)) -> {
      use bot <- result.try(fights.finish(bot, unit_id:))
      case standing(bot, unit_id:) {
        True -> result.try(lost_a_try(bot, HeldUnitLived), next)
        False -> next(bot)
      }
    }
    Error(Nil) -> {
      use #(bot, unit_id, at) <- result.try(wounded_target(bot, tool.creatures))
      wounded_press(
        bot,
        tool,
        unit_id:,
        at:,
        until:,
        next:,
        again: presses_again,
      )
    }
  }
}

/// The nearest unit of the tool's creatures that holds the tool.
fn holder_in_sight(bot: Bot, tool: Tool) -> Result(#(Int, Point), Nil) {
  let others =
    dict.filter(bot.units.others, fn(unit_id, _) {
      set.contains(bot.units.holding_tool, #(unit_id, tool.spell4_id))
    })
  finding.nearest(
    units: Units(..bot.units, others:),
    from: bot.at,
    creatures: tool.creatures,
  )
}

/// Whether the unit is still there and alive.
fn standing(bot: Bot, unit_id unit_id: Int) -> Bool {
  dict.has_key(bot.units.others, unit_id)
  && !set.contains(bot.units.dead, unit_id)
}

/// The bot with one more try of the slot lost, or, with the tries spent, the halt that names
/// how the last one was.
fn lost_a_try(bot: Bot, loss: Loss) -> Result(Bot, Halt) {
  let lost = bot_state.slot_of(bot:, at: bot.working).lost + 1
  let bot =
    bot_state.with_slot(bot:, at: bot.working, change: fn(slot) {
      bot_state.Slot(..slot, lost:)
    })
  use <- bool.guard(when: lost < wound_tries_most, return: Ok(bot))
  let last = case loss {
    DiedBeforeCount -> "a unit died before the tool counted"
    RefusedTooHealthy -> "a unit was refused the tool as too healthy"
    HeldUnitLived -> "a unit that holds the tool would not die"
  }
  Error(Blocked(
    bot:,
    reason: int.to_string(wound_tries_most)
      <> " tries in a row were lost (the bot's own bound, a guess), the last as "
      <> last,
  ))
}

/// Wounds this unit and presses the tool on it. One refused as too healthy is wounded further
/// and pressed again here: the start of a round would kill it.
fn wounded_press(
  bot: Bot,
  tool: Tool,
  unit_id unit_id: Int,
  at at: Point,
  until until: fights.Wound,
  next next: fn(Bot) -> Result(Bot, Halt),
  again again: Int,
) -> Result(Bot, Halt) {
  use bot <- result.try(fights.wound(bot, unit_id:, at:, until:))
  // The wait is taken with the unit wounded, and what was written meanwhile is read.
  use bot <- result.try(cooled(bot:, spell4_id: tool.spell4_id))
  use <- bool.lazy_guard(when: !standing(bot, unit_id:), return: fn() {
    result.try(lost_a_try(bot, DiedBeforeCount), next)
  })
  let at = moving.place_now(bot:, unit_id:, seen_at: at)
  let metres = moving.tool_distance(limits: tool.limits)
  use bot <- result.try(moving.move(
    bot,
    to: fight_plan.stand_place(unit: at, stand_metres: metres),
  ))
  let client_cast_id = bot.cast_id
  let began = list.length(bot.chunks)
  let bot = press_button(bot:, spell4_id: tool.spell4_id, unit_id:, at:)
  let #(bot, answered) =
    button_answered(bot:, client_cast_id:, spell4_id: tool.spell4_id)
  let too_healthy = cast_result.to_value(cast_result.PrereqTargetCast)
  case answered {
    PressRefusedWith(results:) ->
      case list.contains(results, too_healthy) {
        True -> {
          // The told health was too high: fight on from under what it is now.
          let health =
            dict.get(bot.foes.health, unit_id)
            |> result.map(int.subtract(_, 1))
            |> option.from_result
          use bot <- result.try(lost_a_try(bot, RefusedTooHealthy))
          let until = fights.Wound(..until, health:)
          wounded_press(bot, tool, unit_id:, at:, until:, next:, again:)
        }
        False if again > 0 ->
          case refused_for_a_state(results) {
            True ->
              wounded_press(
                pressing_again(bot),
                tool,
                unit_id:,
                at:,
                until:,
                next:,
                again: again - 1,
              )
            False ->
              played_press(
                bot:,
                answered:,
                client_cast_id:,
                spell4_id: tool.spell4_id,
                cast_ms: tool.cast_ms,
              )
          }
        False ->
          played_press(
            bot:,
            answered:,
            client_cast_id:,
            spell4_id: tool.spell4_id,
            cast_ms: tool.cast_ms,
          )
      }
    PressConfirmed(server_cast_id:) -> {
      // A window's answers take the cast time, and the go they bring is read below.
      let #(bot, cast_ms) = case
        quest_plan.spell_interaction_base(
          tables: bot.env.sources.tables,
          spell4_id: tool.spell4_id,
        )
      {
        Ok(spell4_base_id) -> #(
          windowed(
            bot:,
            cast_id: server_cast_id,
            spell4_base_id:,
            cast_ms: tool.cast_ms,
          ).0,
          0,
        )
        Error(Nil) -> #(bot, tool.cast_ms)
      }
      let #(bot, go) = after_the_cast(bot:, began:, unit_id:, cast_ms:)
      let counted = fn(bot: Bot) {
        let bot =
          bot_state.with_slot(bot:, at: bot.working, change: fn(slot) {
            bot_state.Slot(..slot, lost: 0)
          })
        let holding_tool =
          set.insert(bot.units.holding_tool, #(unit_id, tool.spell4_id))
        let bot = Bot(..bot, units: Units(..bot.units, holding_tool:))
        fights.finish(hearing.spend(bot, unit_id), unit_id:)
      }
      case go {
        Counted -> counted(bot)
        UnitDied -> result.try(lost_a_try(bot, DiedBeforeCount), next)
        Untold -> result.try(waiting.went(bot:), counted)
      }
    }
    PressUnanswered ->
      played_press(
        bot:,
        answered:,
        client_cast_id:,
        spell4_id: tool.spell4_id,
        cast_ms: tool.cast_ms,
      )
  }
}

/// What the bot has read of a confirmed wounded press once its cast time has passed.
type Go {
  /// The go wrote the objective's progress.
  Counted
  /// The unit died and no progress came: the server counts nothing on a dead unit, which is
  /// one unit lost.
  UnitDied
  /// Neither, or the bot's own unit died: `waiting.went` reads the go.
  Untold
}

/// The bot after the cast time, read until the go's progress (0x361) since `began` chunks ago
/// or the unit's death: a unit that dies in the cast may leave a go that writes no progress.
fn after_the_cast(
  bot bot: Bot,
  began began: Int,
  unit_id unit_id: Int,
  cast_ms cast_ms: Int,
) -> #(Bot, Go) {
  let progressed = fn(bot: Bot) {
    list.any(hearing.read_since(bot:, began:), fn(frame) {
      frame.message_id == quest_objective_progress.message_id
    })
  }
  let told = fn(bot: Bot) {
    progressed(bot)
    || bot_state.is_dead(bot:)
    || set.contains(bot.units.dead, unit_id)
  }
  bot.env.advance(cast_ms)
  let bot = hearing.settle(bot)
  let bot = case told(bot) {
    True -> bot
    False ->
      waiting.waited_for(
        bot:,
        found: told,
        waiting_for: "the progress of the tool's go, or the death of its unit",
      )
      |> result.unwrap(or: bot)
  }
  let go = case progressed(bot), bot_state.is_dead(bot:) {
    True, _ -> Counted
    False, False ->
      case set.contains(bot.units.dead, unit_id) {
        True -> UnitDied
        False -> Untold
      }
    False, True -> Untold
  }
  #(bot, go)
}

/// The unit to wound: the nearest of the creatures the bot has not used, else one found at
/// their places, after one respawn's wait when none stands. Each such search may wait, since
/// the slot's count comes from the same stands again and again; a wait that brings no unit
/// ends it. The bot waits away from where it found none (`fights.walked_off`): the units
/// come back where they stood, around a bot that reads nothing while it waits.
fn wounded_target(
  bot: Bot,
  creatures: List(Int),
) -> Result(#(Bot, Int, Point), Halt) {
  let look = finding.walk_for(_, creatures, or_stop: True)
  let first = case look(bot) {
    Error(Stopped(bot: empty, stop: NoUnitStands(..) as stop)) -> {
      // A dead bot is not moved, and waits for nothing.
      use away <- result.try(case bot_state.is_dead(bot: empty) {
        True -> Ok(empty)
        False -> fights.walked_off(empty)
      })
      Error(Stopped(bot: away, stop:))
    }
    found -> found
  }
  finding.after_a_respawn(first, waits: fn(_) { True }, again: fn(empty) {
    look(hearing.settle(empty))
  })
}

/// `use_tool` of a spell that asks for no wound.
fn use_tool_as_it_is(
  bot bot: Bot,
  spell4_id spell4_id: Int,
  creatures creatures: List(Int),
  cast_ms cast_ms: Int,
  limits limits: Limits,
  again again: Int,
) -> Result(Bot, Halt) {
  // The wait is taken before the bot looks for the unit, and what was written meanwhile is
  // read: a unit walks on, and one gone to before the wait would be out of range after it,
  // or would reach the bot and fight.
  use bot <- result.try(cooled(bot:, spell4_id:))
  let calm =
    quest_plan.needs_calm_target(tables: bot.env.sources.tables, spell4_id:)
  use #(bot, unit_id, at) <- result.try(case calm {
    True -> finding.find_calm(bot, creatures, passed: set.new(), waited: 0)
    False -> finding.find(bot, creatures, StoredSpawn)
  })
  let at = moving.place_now(bot:, unit_id:, seen_at: at)
  let metres = moving.tool_distance(limits:)
  let stand = case calm {
    True -> finding.quiet_place(bot:, unit: at, metres:)
    False -> fight_plan.stand_place(unit: at, stand_metres: metres)
  }
  use bot <- result.try(moving.move(bot, to: stand))
  let client_cast_id = bot.cast_id
  let bot = press_button(bot:, spell4_id:, unit_id:, at:)
  let #(bot, answered) = button_answered(bot:, client_cast_id:, spell4_id:)
  case again > 0 && answered_for_a_state(answered) {
    True ->
      use_tool_as_it_is(
        bot: pressing_again(bot),
        spell4_id:,
        creatures:,
        cast_ms:,
        limits:,
        again: again - 1,
      )
    False ->
      played_press(
        bot: hearing.spend(bot, unit_id),
        answered:,
        client_cast_id:,
        spell4_id:,
        cast_ms:,
      )
  }
}

/// Walks to the marker of a cast goal with no unit to aim at and presses the button of its
/// spell with no target (0x9d, unit 0) from where the bot stands. A press the server refuses
/// ends the path with its refusal: the bot guesses no target.
pub fn use_tool_alone(
  bot bot: Bot,
  spell4_id spell4_id: Int,
  place place: Point,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  pressed_alone(bot:, spell4_id:, place:, cast_ms:, again: presses_again)
}

/// `use_tool_alone` with this many presses left to send again.
fn pressed_alone(
  bot bot: Bot,
  spell4_id spell4_id: Int,
  place place: Point,
  cast_ms cast_ms: Int,
  again again: Int,
) -> Result(Bot, Halt) {
  use bot <- result.try(moving.visit(bot:, place:))
  use bot <- result.try(cooled(bot:, spell4_id:))
  let client_cast_id = bot.cast_id
  let bot = press_button(bot:, spell4_id:, unit_id: 0, at: bot.at)
  let #(bot, answered) = button_answered(bot:, client_cast_id:, spell4_id:)
  case again > 0 && answered_for_a_state(answered) {
    True ->
      pressed_alone(
        bot: pressing_again(bot),
        spell4_id:,
        place:,
        cast_ms:,
        again: again - 1,
      )
    False ->
      played_press(bot:, answered:, client_cast_id:, spell4_id:, cast_ms:)
  }
}

/// Whether the press was refused for a state on the caster (`refused_for_a_state`).
fn answered_for_a_state(answered: PressAnswer) -> Bool {
  case answered {
    PressRefusedWith(results:) -> refused_for_a_state(results)
    PressConfirmed(..) | PressUnanswered -> False
  }
}

/// Whether a result of the refusal is the one some state on the caster gives
/// (`crowd_control.caster_result`): the server held one that took hold after the bot's last
/// read.
fn refused_for_a_state(results: List(Int)) -> Bool {
  int.range(
    from: 0,
    to: crowd_control_state.to_value(crowd_control_state.AbilityRestriction) + 1,
    with: False,
    run: fn(found, number) {
      found
      || list.contains(
        results,
        crowd_control.caster_result(state: crowd_control_state.from_value(
          number,
        )),
      )
    },
  )
}

/// The bot after the wait before a refused press is sent again, with what was written
/// meanwhile read: the state that refused it among it.
fn pressing_again(bot: Bot) -> Bot {
  bot.env.advance(press_again_ms)
  hearing.settle(bot)
}

/// The bot after the wait that keeps an earlier press from holding the press of this spell,
/// with what was written meanwhile read, and after the end of a state that refuses it.
fn cooled(bot bot: Bot, spell4_id spell4_id: Int) -> Result(Bot, Halt) {
  let tables = bot.env.sources.tables
  use cooldown_ms <- result.try(
    quest_plan.spell_cooldown_ms(tables:, spell4_id:)
    |> result.map_error(fn(error) {
      Blocked(bot:, reason: quest_plan.describe_cooldown(error:))
    }),
  )
  bot.env.advance(quest_plan.spell_wait_ms(tables:, spell4_id:, cooldown_ms:))
  hearing.settle(Bot(..bot, held_ms: cooldown_ms))
  |> moving.released(from: moving.refusing(spell4_id:), waited_ms: 0)
}

/// The bot after it pressed the button of the spell at the unit, 0 for none, from `at`.
fn press_button(
  bot bot: Bot,
  spell4_id spell4_id: Int,
  unit_id unit_id: Int,
  at at: Point,
) -> Bot {
  let #(answer, have) =
    quest_bot.press_tool(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      client_cast_id: bot.cast_id,
      spell4_id:,
      unit_id:,
      at:,
    )
  Bot(
    ..hearing.took(bot:, frames: answer.frames, have:),
    cast_id: bot.cast_id + 1,
  )
}

/// The server's answer to the press of the tool's button.
fn button_answered(
  bot bot: Bot,
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
) -> #(Bot, PressAnswer) {
  press_answered(
    bot:,
    client_cast_id:,
    waiting_for: "the confirmation or refusal of the press of tool spell "
      <> int.to_string(spell4_id),
  )
}

/// The bot after the server answered the button's press: the go of a confirmed cast, or the
/// halt of a refused or unanswered one.
fn played_press(
  bot bot: Bot,
  answered answered: PressAnswer,
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  case answered {
    PressConfirmed(server_cast_id:) ->
      case
        quest_plan.spell_interaction_base(
          tables: bot.env.sources.tables,
          spell4_id:,
        )
      {
        Ok(spell4_base_id) ->
          interacted(bot:, cast_id: server_cast_id, spell4_base_id:, cast_ms:)
        Error(Nil) -> waiting.gone(bot:, cast_ms:)
      }
    PressRefusedWith(results:) -> {
      let stop = fights.refusal(bot:, client_cast_id:, results:)
      Error(ending_the_goal(Stopped(bot:, stop:)))
    }
    PressUnanswered ->
      Error(Blocked(
        bot:,
        reason: "the press of tool spell "
          <> int.to_string(spell4_id)
          <> " was neither confirmed with a 0x7fd nor refused with a 0x7fc",
      ))
  }
}

/// The halt of a goal's press as the goal takes it: on a route past the landing a refusal
/// ends the goal, which sets the quest aside, and not the run. A dead bot's refusal is
/// `PressRefusedDead`, the stop the death is answered from, and a play that is no route ends
/// with its refusal.
fn ending_the_goal(halt: Halt) -> Halt {
  case halt {
    Stopped(bot:, stop: PressRefused(..) as stop) ->
      case option.is_some(bot.going) && bot.landed {
        True -> Blocked(bot:, reason: stops.describe(stop:))
        False -> halt
      }
    Stopped(..) | Blocked(..) -> halt
  }
}

/// `pressed` for a goal of a quest (`ending_the_goal`).
pub fn pressed_for_goal(
  bot: Bot,
  creatures creatures: List(Int),
) -> Result(#(Bot, Int, Int), Halt) {
  pressed(bot, creatures:) |> result.map_error(ending_the_goal)
}

/// Walks to the marker of a zone goal and reports the zone it entered (0x63A), from the one it
/// last reported. A marker that is a teleporter's pad moves the player, so the 0x636 of that
/// move is answered, and one read after the report too: the server drops the bot's moves
/// until it is.
pub fn visit_zone(
  bot bot: Bot,
  place place: Point,
  zone zone: Int,
) -> Result(Bot, Halt) {
  use bot <- result.map(moving.visit(bot:, place:))
  game_client.report_zone(game: bot.game, old: bot.zone, new: zone)
  hearing.settle_answering_controls(
    Bot(..bot, zone:, visiting_from: Some(bot.zone)),
  )
}

/// The server's answer to the press with this client cast id, from the bot's newest read, which
/// is the press's own, and the bot that read it. Where the silence is `Open` a read that holds
/// neither the confirmation nor the refusal is pending: the bot reads again until one does
/// or the wait ends (`waited_for`, which names `waiting_for` then). Where it is `Final` that
/// read is the `PressUnanswered` it is today.
fn press_answered(
  bot bot: Bot,
  client_cast_id client_cast_id: Int,
  waiting_for waiting_for: String,
) -> #(Bot, PressAnswer) {
  let answer_of = fn(bot: Bot) {
    press_answer(frames: hearing.newest_read(bot:), client_cast_id:)
  }
  let bot = case answer_of(bot) {
    PressUnanswered ->
      waiting.waited_for(
        bot:,
        found: fn(read) { answer_of(read) != PressUnanswered },
        waiting_for:,
      )
      |> result.unwrap(or: bot)
    PressConfirmed(..) | PressRefusedWith(..) -> bot
  }
  #(bot, answer_of(bot))
}

/// The bot turned to the unit, where its path has it now (`place_now`), from where it stands,
/// as a player faces what it right-clicks: a spell's persistence condition may end a cast
/// whose caster looks away. A unit the bot holds no place of leaves it as it is.
fn facing(bot: Bot, unit_id unit_id: Int) -> Bot {
  case dict.get(bot.units.others, unit_id) {
    Ok(seen_at) -> {
      moving.face(
        bot:,
        from: bot.at,
        target: moving.place_now(bot:, unit_id:, seen_at:),
      )
      Bot(..bot, clock: bot.clock + 100)
    }
    Error(Nil) -> bot
  }
}

/// How often the bot sends a refused press again, and how long it waits before: guesses.
const presses_again = 3

const press_again_ms = 1000

/// Presses the activate spell of the nearest unit not yet pressed of any of the creatures, and
/// gives what the server confirmed of the cast and the creature of the unit pressed. A route
/// presses again after a refusal with result 100 (TargetIsNotUseable) or for a held state.
pub fn pressed(
  bot: Bot,
  creatures creatures: List(Int),
) -> Result(#(Bot, Int, Int), Halt) {
  pressed_with(bot, creatures:, again: presses_again)
}

/// The state that refuses the bot the activate spell of the unit, as `moving.released` asks.
fn refusing_press(unit_id: Int) -> fn(Bot) -> Option(CrowdControlState) {
  fn(bot: Bot) {
    {
      use creature <- result.try(dict.get(bot.units.creatures, unit_id))
      quest_plan.activation_spell(
        tables: bot.env.sources.tables,
        creature:,
        subject: quest_plan.pressing_subject(
          sources: bot.env.sources,
          log: bot.log,
        ),
      )
    }
    |> option.from_result
    |> option.then(fn(spell4_id) { moving.refusing(spell4_id:)(bot) })
  }
}

fn pressed_with(
  bot: Bot,
  creatures creatures: List(Int),
  again again: Int,
) -> Result(#(Bot, Int, Int), Halt) {
  use #(bot, unit_id) <- result.try(finding.approach_one_of(
    bot,
    creatures,
    present: option.is_some(bot.going),
  ))
  // The unit may be gone once a state that refuses the press has ended, so it is found again.
  let refusing = refusing_press(unit_id)
  use <- bool.lazy_guard(
    when: !bot_state.is_dead(bot:) && option.is_some(refusing(bot)),
    return: fn() {
      use bot <- result.try(moving.released(bot, from: refusing, waited_ms: 0))
      pressed_with(bot, creatures:, again:)
    },
  )
  use creature <- result.try(
    dict.get(bot.units.creatures, unit_id)
    |> result.replace_error(Blocked(
      bot:,
      reason: "no creature is known of unit " <> int.to_string(unit_id),
    )),
  )
  let subject =
    quest_plan.pressing_subject(sources: bot.env.sources, log: bot.log)
  use cooldown_ms <- result.try(
    quest_plan.activation_cooldown_ms(
      tables: bot.env.sources.tables,
      creature:,
      subject:,
    )
    |> result.map_error(fn(error) {
      Blocked(bot:, reason: quest_plan.describe_cooldown(error:))
    }),
  )
  bot.env.advance(quest_plan.activation_wait_ms(
    tables: bot.env.sources.tables,
    creature:,
    subject:,
    cooldown_ms:,
  ))
  let bot = facing(Bot(..bot, held_ms: cooldown_ms), unit_id:)
  let stand =
    dict.get(bot.units.others, unit_id)
    |> result.map(moving.place_now(bot:, unit_id:, seen_at: _))
    |> option.from_result
  let bot = Bot(..bot, stand:)
  let client_cast_id = bot.cast_id
  let #(answer, have) =
    quest_bot.activate(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      client_cast_id:,
      unit_id:,
    )
  let bot =
    Bot(
      ..hearing.took(bot:, frames: answer.frames, have:),
      cast_id: bot.cast_id + 1,
    )
    |> hearing.spend(unit_id)
  let #(bot, answered) =
    press_answered(
      bot:,
      client_cast_id:,
      waiting_for: "the confirmation or refusal of the press on Creature2 "
        <> int.to_string(creature),
    )
  case answered {
    PressConfirmed(server_cast_id:) -> Ok(#(bot, server_cast_id, creature))
    PressRefusedWith(results:) -> {
      let not_useable = cast_result.to_value(cast_result.TargetIsNotUseable)
      case
        option.is_some(bot.going)
        && again > 0
        && {
          list.contains(results, not_useable) || refused_for_a_state(results)
        }
      {
        True -> {
          let spent = set.delete(bot.units.spent, unit_id)
          pressed_with(
            pressing_again(Bot(..bot, units: Units(..bot.units, spent:))),
            creatures:,
            again: again - 1,
          )
        }
        False ->
          Error(Stopped(
            bot:,
            stop: fights.refusal(bot:, client_cast_id:, results:),
          ))
      }
    }
    PressUnanswered ->
      Error(Blocked(
        bot:,
        reason: "the press on Creature2 "
          <> int.to_string(creature)
          <> " was neither confirmed with a 0x7fd nor refused with a 0x7fc",
      ))
  }
}

/// Presses a projector, lets its cast time pass and does what the client does at the
/// landing: answers the 0x636 of the move with 0x635, stands at the landing, reports
/// the zone it left and entered (0x63A) and its terrain (0xF2).
pub fn project(
  bot: Bot,
  creature creature: Int,
  landing landing: Place,
  cast_ms cast_ms: Int,
) -> Result(Bot, Halt) {
  let bot = hearing.dismounted(bot)
  use #(bot, _, _) <- result.try(pressed_for_goal(bot, creatures: [creature]))
  bot.env.advance(cast_ms)
  let bot =
    hearing.read_until(
      bot,
      what: "0x636 after the projector's go",
      found: fn(frames) {
        list.any(frames, fn(frame) {
          frame.message_id == client_control_granted.message_id
        })
      },
    )
  let granted =
    bot_frames.decoded(
      list.flatten(list.reverse(bot.chunks)),
      client_control_granted.message_id,
      client_control_granted.decode,
    )
  case list.last(granted) {
    Error(Nil) ->
      Error(Blocked(bot:, reason: "the projector's go wrote no 0x636"))
    Ok(granted) -> {
      let zone = start_place.world_zone_id(landing)
      game_client.echo_control(game: bot.game, echo_value: granted.echo_value)
      use bot <- result.try(moving.move(
        bot,
        to: game_client.point_of(place: landing),
      ))
      game_client.report_zone(game: bot.game, old: bot.zone, new: zone)
      moving.load_terrain(bot, zone:)
      Ok(hearing.settle(Bot(..bot, zone:)))
    }
  }
}

/// Presses the terminal, answers its window with yes and reads the move to the
/// landing, up to its last message of the entry and the pong after it.
pub fn depart(
  bot: Bot,
  terminal terminal: Int,
  window_base window_base: Int,
) -> Result(Bot, Halt) {
  use #(bot, server_cast_id, _) <- result.try(
    pressed_for_goal(bot, creatures: [terminal]),
  )
  let #(answered, have) =
    quest_bot.answer_window(
      game: bot.game,
      have: bot.have,
      read: bot.env.reading,
      cast_id: server_cast_id,
      spell4_base_id: window_base,
      result: interaction_result.Succeeded,
    )
  let bot = hearing.took(bot:, frames: answered.frames, have:)
  // The yes starts the departure's timer, which fires with no delay.
  bot.env.advance(0)
  // The settle reads the entry's writes up to the pong, so the clock moves on only after
  // the connection has written all of them.
  Ok(
    hearing.settle(hearing.read_until(
      bot,
      what: "0x1bc of the landing",
      found: game_client.entry_ended,
    )),
  )
}
