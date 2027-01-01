//// The quest bot's fights: the slay, the presses of a fight and the wait between them.

import bots/fight_bot
import bots/fight_plan
import bots/game_client
import bots/quest_plan
import bots/route_bot/bot_state.{
  type Bot, type Halt, type Point, Barred, Blocked, Bot, Stopped,
}
import bots/route_bot/finding.{PlacedByObjective}
import bots/route_bot/hearing
import bots/route_bot/moving
import bots/route_bot/stops.{
  type Stop, BarRefused, NoUnitStands, PressRefused, PressRefusedDead,
}
import bots/route_bot/waiting
import bots/silence
import bots/soldier_hold
import genesis_prime/character/ability/limited_action_set
import genesis_prime/data/table/class
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/unit/unit_fields
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set

/// The bot once no 0x89a says its unit is in a fight, waiting at most `tries` rest steps, and
/// whether it is out of it.
pub fn out_of_combat(bot: Bot, tries tries: Int) -> #(Bot, Bool) {
  case set.contains(bot.units.fighting, bot.own) {
    False -> #(bot, True)
    True if tries == 0 -> #(bot, False)
    True -> {
      bot.env.advance(rest_step_ms)
      out_of_combat(hearing.heard_all(bot), tries: tries - 1)
    }
  }
}

/// The abilities the bot's bag holds, as (bag index, Spell4Base).
pub fn bag_of(bot: Bot) -> List(#(Int, Int)) {
  game_client.loadout_in(frames: list.append(
    bot.kept.loadout,
    bot_state.frames_of(bot),
  )).abilities
}

/// What the fights press: the plan of the entry's loadout.
pub fn plan_of(bot: Bot) -> Result(fight_plan.Plan, Halt) {
  result.map_error(bot.plan, Blocked(bot:, reason: _))
}

/// The ability of the fight bot that a press of the plan is.
pub fn ability_of(press press: fight_plan.Press) -> fight_bot.Ability {
  fight_bot.Ability(
    bag_index: press.bag_index,
    cast_ms: press.lands_ms,
    lingers_ms: press.wait_ms - press.lands_ms,
    strikes_most: press.strikes_most,
  )
}

/// Kills at least `kills` units of the creatures: it rests to full health, stands at the
/// killer's distance from the unit it picks (`loneliest`), faces it and presses the killer
/// until it dies. The press strikes every unit inside its cone and its box, so each unit of
/// the creatures marked dead since the slay began is a kill, as the quest counts it,
/// whichever read brought the news.
pub fn slay(
  bot bot: Bot,
  creatures creatures: List(Int),
  kills kills: Int,
  slaying slaying: fight_plan.Slaying,
) -> Result(Bot, Halt) {
  // Past the landing a route's quest looks for the weakest creatures that count first.
  let groups = case bot.going, bot.landed {
    Some(_), True ->
      fight_plan.weakest_first(
        tables: bot.env.sources.tables,
        creatures:,
        spawned: bot.env.spawns,
        slaying:,
      )
      |> fight_plan.standing_groups(empty: bot.empty, now_ms: bot.env.now())
    _, _ -> [creatures]
  }
  slay_since(bot:, creatures:, groups:, kills:, before: bot.units.deaths)
}

/// Goes on with the fight unless the unit is made for a group, before any press on it.
fn unless_for_a_group(
  bot bot: Bot,
  unit_id unit_id: Int,
  fight fight: fn() -> Result(Bot, Halt),
) -> Result(Bot, Halt) {
  case finding.group_stop_of(bot:, unit_id:) {
    Some(stop) -> Error(Stopped(bot:, stop:))
    None -> fight()
  }
}

/// The slay of `kills` units from the deaths the bot had seen when it began, looking for the
/// creatures of the first of `groups` that stands.
fn slay_since(
  bot bot: Bot,
  creatures creatures: List(Int),
  groups groups: List(List(Int)),
  kills kills: Int,
  before before: Dict(Int, Int),
) -> Result(Bot, Halt) {
  use <- bool.guard(
    when: hearing.kills_since(units: bot.units, creatures:, before:) >= kills,
    return: Ok(bot),
  )
  use bot <- result.try(rested(bot:, before: None))
  use bot <- result.try(with_bar(bot))
  use #(bot, found, found_at, groups) <- result.try(find_first(
    bot,
    groups:,
    creatures:,
  ))
  let wanted = result.unwrap(list.first(groups), creatures)
  use plan <- result.try(plan_of(bot))
  let killer = plan.killer
  let #(unit_id, at) =
    finding.loneliest(
      bot:,
      creatures: wanted,
      stand_metres: killer.stand_metres,
    )
    |> result.unwrap(#(found, found_at))
  use <- unless_for_a_group(bot:, unit_id:)
  let unit = moving.place_now(bot:, unit_id:, seen_at: at)
  let stands = fight_plan.stand_place(unit:, stand_metres: killer.stand_metres)
  use ready <- result.try(ready_at(bot, unit_id:, unit:, from: stands, killer:))
  let again = fn(bot: Bot) {
    slay_since(bot: hearing.settle(bot), creatures:, groups:, kills:, before:)
  }
  use bot, stands <- when_there(ready:, gone: fn(bot) {
    slay_since(bot:, creatures:, groups:, kills:, before:)
  })
  case bot.going {
    Some(_) -> {
      use bot <- result.try(fight_by_turns(
        bot,
        unit_id:,
        from: stands,
        unit:,
        killer:,
        turns: turns_at_most,
      ))
      again(bot)
    }
    None -> {
      use bot <- result.try(killed_by_the_killer(
        bot,
        unit_id:,
        from: stands,
        killer:,
      ))
      again(bot)
    }
  }
}

/// The bot stood at `from` facing the unit, once the last press lets the next one go and the
/// unit is in reach (`ready_to_strike`). A press within the last press's cooldown is held, and
/// answers nothing until it ends: the wait of the plan's killer holds the cooldown of its own
/// spell, and an activation press before it holds the next press by its own spell's.
pub fn ready_at(
  bot: Bot,
  unit_id unit_id: Int,
  unit unit: Point,
  from from: Point,
  killer killer: fight_plan.Press,
) -> Result(Ready, Halt) {
  let bot = moving.stand(bot:, from:, facing: unit)
  bot.env.advance(int.max(killer.wait_ms, bot.held_ms))
  ready_to_strike(
    bot: hearing.settle(Bot(..bot, held_ms: 0)),
    unit_id:,
    press: killer,
    from:,
    unit:,
    tries: approach_tries,
  )
}

/// A unit of the first group that has one, the groups from that one on. A group none of whose
/// units stands is left out for the rest of the slay; the last is looked for as `find` does.
fn find_first(
  bot: Bot,
  groups groups: List(List(Int)),
  creatures creatures: List(Int),
) -> Result(#(Bot, Int, Point, List(List(Int))), Halt) {
  case groups {
    [group, next, ..rest] ->
      case finding.find_by_walking(bot, group, or_stop: True) {
        Ok(#(bot, unit_id, at)) -> Ok(#(bot, unit_id, at, groups))
        Error(Stopped(bot: looked, stop: NoUnitStands(..)) as halt) ->
          case bot_state.is_dead(bot: looked) {
            True -> Error(halt)
            False -> {
              let empty =
                fight_plan.emptied(
                  empty: looked.empty,
                  group:,
                  until_ms: looked.env.now() + finding.corpse_respawn_ms,
                )
              find_first(
                Bot(..looked, empty:),
                groups: [next, ..rest],
                creatures:,
              )
            }
          }
        Error(halt) -> Error(halt)
      }
    _ ->
      case
        finding.find(
          bot,
          result.unwrap(list.first(groups), creatures),
          PlacedByObjective,
        )
      {
        Ok(#(bot, unit_id, at)) -> Ok(#(bot, unit_id, at, groups))
        // The stop names every creature that counts, not the last group's alone.
        Error(Stopped(bot:, stop: NoUnitStands(..))) ->
          Error(Stopped(bot:, stop: NoUnitStands(creature_ids: creatures)))
        Error(halt) -> Error(halt)
      }
  }
}

/// Presses the plan's killer at the unit until its death is read: the fight of a play that is
/// no route.
fn killed_by_the_killer(
  bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
  killer killer: fight_plan.Press,
) -> Result(Bot, Halt) {
  let aim = moving.facing_the_unit(bot:, unit_id:, from:)
  aim([])
  use #(seen, have) <- result.try(
    result.map_error(
      fight_bot.presses_until_the_target_dies(
        ability: ability_of(press: killer),
        aim:,
        reading: bot.env.reading,
        advance: bot.env.advance,
        recharge_ms: 0,
        game: bot.game,
        have: bot.have,
        caster: bot.own,
        target: unit_id,
        cast_id: bot.cast_id,
        seen: [],
        silence: bot.env.silence,
      ),
      refused(bot, _),
    ),
  )
  let bot =
    Bot(..hearing.took(bot:, frames: seen, have:), cast_id: bot.cast_id + 100)
  case set.contains(bot.units.dead, unit_id) {
    True -> Ok(bot)
    False ->
      Error(Blocked(
        bot:,
        reason: "the unit " <> int.to_string(unit_id) <> " did not die",
      ))
  }
}

/// The turns of one route fight, and the wait of a turn with nothing to press: bounds of this
/// bot's own, guesses.
pub const turns_at_most = 200

const turn_wait_ms = 250

/// A route's fight: each turn it stands where the plan's killer reaches and presses what
/// `fight_plan.turn` picks from the bar it saved (the killer alone with none), until the unit is
/// dead or gone. An unanswered press or a refused free strike ends the fight.
pub fn fight_by_turns(
  bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
  unit unit: Point,
  killer killer: fight_plan.Press,
  turns turns: Int,
) -> Result(Bot, Halt) {
  use <- bool.guard(
    when: set.contains(bot.units.dead, unit_id),
    return: Ok(bot),
  )
  use <- bool.guard(when: bot_state.is_dead(bot:), return: Error(died(bot)))
  use <- bool.guard(
    when: turns == 0,
    return: Error(Blocked(
      bot:,
      reason: "the unit "
        <> int.to_string(unit_id)
        <> " did not die in "
        <> int.to_string(turns_at_most)
        <> " turns",
    )),
  )
  use ready <- result.try(ready_to_strike(
    bot:,
    unit_id:,
    press: killer,
    from:,
    unit:,
    tries: approach_tries,
  ))
  use bot, from <- when_there(ready:, gone: Ok)
  let unit = moving.place_now(bot:, unit_id:, seen_at: unit)
  let bar = case bot.bar {
    Some(barred) -> barred.abilities
    None ->
      result.values([
        fight_plan.slotted(
          bag_index: killer.bag_index,
          base: killer.spell4_base_id,
          rows: bot.env.rows,
        ),
      ])
  }
  let seen =
    fight_plan.Seen(
      health: health_of(bot:),
      most: bot.max_health,
      pools: seen_pools(bot),
      now_ms: bot.env.now(),
      ready_ms: bot.ready_ms,
      metres: creature_route.distance(from, unit),
      held: [],
      barred: set.new(),
    )
  use bot <- result.try(case fight_plan.turn(bar:, seen:) {
    None -> {
      bot.env.advance(turn_wait_ms)
      Ok(hearing.settle(bot))
    }
    Some(ability) -> pressed_in_turn(bot, unit_id:, from:, ability:)
  })
  fight_by_turns(bot, unit_id:, from:, unit:, killer:, turns: turns - 1)
}

/// What the turn rule reads of the bot's resources.
fn seen_pools(bot: Bot) -> fight_plan.Pools {
  let vitals =
    option.to_result(bot.env.sources.zone_family, Nil)
    |> result.try(fn(family) {
      class.get(tables: bot.env.sources.tables, id: family.class_id)
      |> result.replace_error(Nil)
    })
    |> result.map(class_resource.vitals_of)
    |> result.unwrap([])
  let slots =
    list.index_map(vitals, fn(_, slot) {
      dict.get(bot.pools, unit_fields.resource_stat_id(slot:))
      |> result.map(fn(value) { #(slot, value) })
    })
    |> result.values
    |> dict.from_list
  fight_plan.Pools(
    slots:,
    vitals:,
    focus: result.unwrap(
      dict.get(
        bot.pools,
        unit_fields.resource_stat_id(slot: class_resource.focus_slot),
      ),
      0.0,
    ),
  )
}

/// The halt of a fight in which the bot's unit died.
pub fn died(bot: Bot) -> Halt {
  Blocked(bot:, reason: "the bot's unit died in the fight")
}

/// One press of an ability of the bar at the unit. An accepted press holds the ability for its
/// recharge, a refused one for `fight_plan.refused_wait_ms`; the free strike refused
/// `fight_plan.strikes_refused_most` times in a row ends the fight.
fn pressed_in_turn(
  bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
  ability ability: fight_plan.Slotted,
) -> Result(Bot, Halt) {
  moving.facing_the_unit(bot:, unit_id:, from:)([])
  let cast_id = bot.cast_id
  let pressed_ms = bot.env.now()
  let answered = fn(frames) {
    fight_bot.refusals_in(frames:, cast_id:) != []
    || list.any(game_client.casts_in(frames:), fn(event) {
      case event {
        game_client.CastConfirmed(client_cast_id:, ..) ->
          client_cast_id == cast_id
        _ -> False
      }
    })
    || fight_bot.answers_the_press(
      seen: frames,
      started: frames,
      caster: bot.own,
      target: unit_id,
      strikes_most: ability.strikes_most,
    )
    || list.any(game_client.deaths_in(frames:), fn(death) {
      death.1 && { death.0 == unit_id || death.0 == bot.own }
    })
  }
  let #(frames, have) =
    fight_bot.press_through_a_hold(
      bag_index: ability.bag_index,
      cast_ms: ability.lands_ms,
      reading: bot.env.reading,
      advance: bot.env.advance,
      game: bot.game,
      have: bot.have,
      cast_id:,
      silence: bot.env.silence,
      answered:,
      waiting_for: "the answer to the press with client cast id "
        <> int.to_string(cast_id),
    )
  let bot = Bot(..hearing.took(bot:, frames:, have:), cast_id: cast_id + 1)
  use <- bool.guard(
    when: !answered(frames),
    return: Error(Blocked(
      bot:,
      reason: "the press with client cast id "
        <> int.to_string(cast_id)
        <> " had no answer",
    )),
  )
  let held_until = fn(bot: Bot, ms) {
    Bot(..bot, ready_ms: dict.insert(bot.ready_ms, ability.spell4_base_id, ms))
  }
  case fight_bot.refusals_in(frames:, cast_id:) {
    [] -> {
      bot.env.advance(int.max(0, ability.free_ms - ability.lands_ms))
      let bot = Bot(..bot, strikes_refused: 0)
      // Only a recharge holds the ability back: the wait above has spent the rest.
      Ok(
        hearing.settle(case ability.recharge_ms {
          0 -> bot
          recharge_ms ->
            held_until(bot, pressed_ms + ability.lands_ms + recharge_ms)
        }),
      )
    }
    results -> {
      use <- bool.guard(when: bot_state.is_dead(bot:), return: Error(died(bot)))
      case fight_plan.refused(ability:, before: bot.strikes_refused) {
        Error(Nil) ->
          Error(Blocked(
            bot:,
            reason: stops.describe(stop: refusal(
              bot:,
              client_cast_id: cast_id,
              results:,
            )),
          ))
        Ok(strikes_refused) ->
          Ok(held_until(
            Bot(..bot, strikes_refused:),
            bot.env.now() + fight_plan.refused_wait_ms,
          ))
      }
    }
  }
}

/// How many rest steps a save waits for a fight to end, a guess.
pub const save_combat_tries = 10

/// The bot once its unit is out of its fight, or as soon as it is struck in the wait
/// (`fight_plan.calm`), and whether it is out of it.
fn calm_for_a_save(
  bot: Bot,
  before before: Int,
  tries tries: Int,
) -> #(Bot, Bool) {
  case
    fight_plan.calm(
      in_combat: set.contains(bot.units.fighting, bot.own),
      health: health_of(bot:),
      before:,
      tries:,
    )
  {
    fight_plan.Calm -> #(bot, True)
    fight_plan.NoCalm -> #(bot, False)
    fight_plan.CalmOn -> {
      bot.env.advance(rest_step_ms)
      calm_for_a_save(hearing.heard_all(bot), before:, tries: tries - 1)
    }
  }
}

/// On a route with a zone family, the bot with a bar saved for its level: the level's open
/// slots filled from its bag (`fight_plan.bar`), saved out of combat (0x00B1). One refused for a
/// fight (30) or a dead player (27), or a fight that goes on, leaves the old bar and tries
/// again before the next. Under blows it does not wait for the fight's end.
pub fn with_bar(bot: Bot) -> Result(Bot, Halt) {
  let level = quest_plan.level(log: bot.log)
  let saved = option.map(bot.bar, fn(barred) { barred.level })
  case bot.going, bot.env.sources.zone_family {
    Some(_), Some(family) if saved != Some(level) -> {
      let #(bot, peaceful) =
        calm_for_a_save(bot, before: health_of(bot:), tries: save_combat_tries)
      // The server refuses a dead player's save (27).
      use <- bool.guard(
        when: !peaceful || bot_state.is_dead(bot:),
        return: Ok(bot),
      )
      let open =
        limited_action_set.open_slots(
          limited_action_set.unlocks(tables: bot.env.sources.tables),
          level:,
        )
      let abilities =
        fight_plan.bar(
          bag: bag_of(bot),
          loadout: family.loadout,
          open: list.length(open),
          rows: bot.env.rows,
        )
      game_client.save_tiers(
        game: bot.game,
        bar: fight_plan.action_set(bar: abilities, open_slots: open),
        changes: [],
      )
      let began = list.length(bot.chunks)
      let results = fn(bot: Bot) {
        game_client.action_set_results_in(frames: hearing.read_since(
          bot:,
          began:,
        ))
      }
      let bot = hearing.settle(bot)
      let bot = case results(bot) {
        [] ->
          case
            waiting.waited_out_since(
              bot:,
              since: silence.clock(silence: bot.env.silence),
              found: fn(read) { results(read) != [] },
            )
          {
            Ok(bot) -> bot
            Error(unfound) -> unfound.state
          }
        _ -> bot
      }
      case results(bot) {
        [1, ..] -> Ok(Bot(..bot, bar: Some(Barred(level:, abilities:))))
        [30, ..] | [27, ..] -> Ok(bot)
        [] -> Error(Blocked(bot:, reason: "the save of the bar had no answer"))
        [result, ..] -> Error(Stopped(bot:, stop: BarRefused(result:)))
      }
    }
    _, _ -> Ok(bot)
  }
}

/// One wait of a rest, in milliseconds: two ticks of the server's health regeneration, so a
/// wait that brings no health means none comes. The tick is the `health_regen_tick_ms` game
/// number, 500 ms in the world database's seed (migration 0015), and this repeats it: the bot
/// is not given the game numbers. The client says only that health comes back slowly out of
/// combat (text 149418).
pub const rest_step_ms = 1000

/// The bot before a fight, resting until the health the server last told it is full, so the
/// fight begins with all of it whatever hurt the bot since the last one. A dead unit and a
/// unit in a fight do not rest, and a rest that stops gaining health stops the step. `before`
/// is the health at the last wait.
pub fn rested(bot bot: Bot, before before: Option(Int)) -> Result(Bot, Halt) {
  use <- bool.guard(when: bot_state.is_dead(bot:), return: Ok(bot))
  let health = health_of(bot:)
  case
    fight_plan.rest(
      health:,
      most: bot.max_health,
      before:,
      in_combat: set.contains(bot.units.fighting, bot.own),
    )
  {
    fight_plan.Rested | fight_plan.FightingNow -> Ok(bot)
    fight_plan.RestOn -> {
      bot.env.advance(rest_step_ms)
      rested(bot: hearing.settle(bot), before: Some(health))
    }
    fight_plan.HealthStopped(health:, most:) ->
      Error(Blocked(
        bot:,
        reason: "the health stopped rising at "
          <> int.to_string(health)
          <> " of "
          <> int.to_string(most),
      ))
  }
}

/// The health in the last 0x92f the bot read for its unit, full before it read one.
fn health_of(bot bot: Bot) -> Int {
  option.unwrap(bot.health, bot.max_health)
}

/// How many times the walker waits or stands again before one press, and how long one wait
/// is: bounds of this bot's own, guesses. With none left the slay stops with the reason.
pub const approach_tries = 200

const approach_wait_ms = 500

/// What a wait for a unit to press came to.
pub type Ready {
  /// The unit is in reach of the place the bot stands at.
  Ready(bot: Bot, from: Point)
  /// The unit died or left the bot's sight before the first press.
  Gone(bot: Bot)
}

/// Goes on with the fight at a unit in reach, or with `gone` when the unit is no more.
pub fn when_there(
  ready ready: Ready,
  gone gone: fn(Bot) -> Result(Bot, Halt),
  fight fight: fn(Bot, Point) -> Result(Bot, Halt),
) -> Result(Bot, Halt) {
  case ready {
    Ready(bot:, from:) -> fight(bot, from)
    Gone(bot:) -> gone(bot)
  }
}

/// Waits and stands again until `fight_plan.approach` says to strike the unit from where the
/// bot stands, and gives that place. `unit` is where the unit was last known to be, and stays
/// so for a unit whose frames tell no motion.
fn ready_to_strike(
  bot bot: Bot,
  unit_id unit_id: Int,
  press press: fight_plan.Press,
  from from: Point,
  unit unit: Point,
  tries tries: Int,
) -> Result(Ready, Halt) {
  use <- bool.guard(
    when: !dict.has_key(bot.units.others, unit_id)
      || set.contains(bot.units.dead, unit_id),
    return: Ok(Gone(bot:)),
  )
  let now_ms = moving.map_now(bot:)
  // A route judges the reach where the unit will be when the press lands: a wandering
  // creature can walk out of it in that time, and the press then strikes nothing.
  let lands_ms = case bot.going {
    Some(_) -> press.lands_ms
    None -> 0
  }
  let #(unit, walking_home) = case moving.motion_of(bot:, unit_id:) {
    Ok(motion) -> #(
      game_client.place_of(motion:, now_ms: now_ms + lands_ms),
      game_client.walking_home(
        motion:,
        in_combat: set.contains(bot.units.fighting, unit_id),
        now_ms:,
      ),
    )
    Error(Nil) -> #(unit, False)
  }
  let approach = fight_plan.approach(press:, from:, unit:, walking_home:)
  use <- bool.guard(
    when: tries <= 0 && approach != fight_plan.Strike,
    return: Error(Blocked(
      bot:,
      reason: "the unit "
        <> int.to_string(unit_id)
        <> " did not come in reach in "
        <> int.to_string(approach_tries)
        <> " waits or stands",
    )),
  )
  case approach {
    fight_plan.Strike -> Ok(Ready(bot:, from:))
    fight_plan.Wait -> {
      bot.env.advance(approach_wait_ms)
      ready_to_strike(
        bot: hearing.settle(bot),
        unit_id:,
        press:,
        from:,
        unit:,
        tries: tries - 1,
      )
    }
    fight_plan.StandAt(place:) -> {
      let place =
        option.map(bot.holding, soldier_hold.stand_toward(
          unit:,
          starter: _,
          stand_metres: press.stand_metres,
        ))
        |> option.unwrap(place)
      ready_to_strike(
        bot: moving.stand(bot:, from: place, facing: unit),
        unit_id:,
        press:,
        from: place,
        unit:,
        tries: tries - 1,
      )
    }
  }
}

/// A press the server refused (0x7fc) ends the path with the refusal's results, holding the
/// frames the fight read.
pub fn refused(bot: Bot, refused: fight_bot.Refused) -> Halt {
  let bot = hearing.took(bot:, frames: refused.frames, have: refused.have)
  Stopped(
    bot:,
    stop: refusal(
      bot:,
      client_cast_id: refused.client_cast_id,
      results: refused.results,
    ),
  )
}

/// The stop of a refused press: `PressRefusedDead` when the server marked the bot's own unit
/// dead, else `PressRefused`.
pub fn refusal(
  bot bot: Bot,
  client_cast_id client_cast_id: Int,
  results results: List(Int),
) -> Stop {
  case bot_state.is_dead(bot:) {
    False -> PressRefused(client_cast_id:, results:)
    True ->
      PressRefusedDead(
        client_cast_id:,
        results:,
        killer: hearing.killer_of(bot:),
      )
  }
}
