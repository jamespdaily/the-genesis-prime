//// The quest bot's fights: the slay, the presses of a fight and the wait between them.

import bots/fight_bot
import bots/fight_plan
import bots/game_client
import bots/quest_plan
import bots/route_bot/bot_state.{
  type Bot, type Halt, type Point, Barred, Blocked, Bot, Going, Stopped,
}
import bots/route_bot/finding.{PlacedByObjective}
import bots/route_bot/hearing
import bots/route_bot/moving
import bots/route_bot/stops.{
  type Stop, BarRefused, NoCreatureToFight, NoUnitStands, PressRefused,
  PressRefusedDead, TooDear,
}
import bots/route_bot/waiting
import bots/silence
import bots/soldier_hold
import bots/telegraph_step
import genesis_prime/character/ability/ability_points
import genesis_prime/character/ability/limited_action_set
import genesis_prime/data/message/cast_result
import genesis_prime/data/table/class
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/spell_tier
import genesis_prime/shared/unit/unit_fields
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/pair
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
  use creatures <- result.try(fought_of(bot, creatures:))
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
  let bot = judged_again(bot)
  slay_since(
    bot:,
    creatures:,
    groups:,
    kills:,
    before: bot.units.deaths,
    draws: 0,
    slaying:,
  )
}

/// How far the bot goes from where it judged a unit before it is on new ground and judges it
/// again: a guess.
const new_ground_metres = 100.0

/// The bot that keeps of the units it passed over only those judged at its level on the
/// ground it stands on. It is asked at the start of a slay, so a slay judges each unit once.
fn judged_again(bot: Bot) -> Bot {
  let level = quest_plan.level(log: bot.log)
  let passed_over =
    dict.filter(bot.passed_over, fn(_, passed) {
      passed.level == level
      && creature_route.distance(bot.at, passed.from) <=. new_ground_metres
    })
  Bot(..bot, passed_over:)
}

/// The bot that has passed over these units, each told to the run.
fn passed_over(bot: Bot, units: List(Int)) -> Bot {
  let level = quest_plan.level(log: bot.log)
  use bot, unit_id <- list.fold(units, bot)
  case dict.get(bot.units.creatures, unit_id) {
    Ok(creature_id) -> bot.env.told(bot_state.PassedOver(creature_id:, level:))
    Error(Nil) -> Nil
  }
  let passed = bot_state.Passed(level:, from: bot.at)
  Bot(..bot, passed_over: dict.insert(bot.passed_over, unit_id, passed))
}

/// `find_first` past the units passed over. With none other standing, the slay's creatures
/// among those are the reason.
fn find_unpassed(
  bot: Bot,
  groups groups: List(List(Int)),
  creatures creatures: List(Int),
) -> Result(#(Bot, Int, Point, List(List(Int))), Halt) {
  let units = set.from_list(dict.keys(bot.passed_over))
  let places =
    list.filter_map(set.to_list(units), dict.get(bot.units.others, _))
  let #(hidden, restored) = finding.hiding(bot, units:, places:)
  case find_first(hidden, groups:, creatures:) {
    Ok(#(found, unit_id, at, groups)) ->
      Ok(#(restored(found), unit_id, at, groups))
    Error(halt) -> {
      let dear =
        list.any(set.to_list(units), fn(unit_id) {
          dict.get(bot.units.creatures, unit_id)
          |> result.map(list.contains(creatures, _))
          |> result.unwrap(False)
        })
      Error(case bot_state.in_halt(halt:, change: restored) {
        Stopped(bot:, stop: NoUnitStands(..)) if dear ->
          Stopped(bot:, stop: TooDear(creature_ids: creatures))
        halt -> halt
      })
    }
  }
}

/// The unit a slay takes on and where it was seen, none when every unit looked at is too
/// dear. A route takes the prey `finding.safest` chooses, or the one found with no unit it may
/// judge; a play that is no route takes the loneliest, or the one found.
fn picked(
  bot: Bot,
  creatures creatures: List(Int),
  killer killer: fight_plan.Press,
  found found: #(Int, Point),
  slaying slaying: fight_plan.Slaying,
) -> #(Bot, Option(#(Int, Point))) {
  case bot.going {
    None -> #(
      bot,
      Some(
        finding.loneliest(bot:, creatures:, stand_metres: killer.stand_metres)
        |> result.unwrap(found),
      ),
    )
    Some(_) -> {
      let choice = finding.safest(bot:, creatures:, press: killer, slaying:)
      let bot = passed_over(bot, choice.dear)
      case choice.fight, choice.dear {
        Some(fight), _ -> #(bot, Some(#(fight.unit_id, fight.unit)))
        None, [] -> #(bot, Some(found))
        None, _ -> #(bot, None)
      }
    }
  }
}

/// The creatures of a slay a route fights, or the stop when it may fight none
/// (`fight_plan.fightable`); a play that is no route fights every one.
fn fought_of(
  bot: Bot,
  creatures creatures: List(Int),
) -> Result(List(Int), Halt) {
  case bot.going {
    None -> Ok(creatures)
    Some(_) -> {
      let tables = bot.env.sources.tables
      list.each(fight_plan.left_out(tables:, creatures:), fn(left) {
        bot.env.told(bot_state.LeftAlone(creature_id: left.0, why: left.1))
      })
      fight_plan.fightable(tables:, creatures:)
      |> result.map_error(fn(left) {
        Stopped(bot:, stop: NoCreatureToFight(left:))
      })
    }
  }
}

/// The most units a slay draws out before its counted ones: a bound of this bot's own, a
/// guess.
const draws_most = 10

/// How far the bot walks from a fight it cannot end: past any creature's ring, a guess.
const walk_off_metres = 100.0

/// The bot does not go back to a unit farther from it than this: the server's `leash_range`
/// taken as the bound, a guess, since the server measures the leash from the creature's own
/// place and not from its target. The bot is not given the game numbers.
const leash_metres = 55.0

/// The units that fight the bot: those that struck it or hold a threat toward it
/// (`fight_plan.attackers`), and, while its unit is in a fight with none of those, each
/// hostile unit in a fight whose ring it stands in.
fn attackers(bot: Bot) -> List(fight_plan.Attacker) {
  let living = fn(unit_id) {
    !set.contains(bot.units.dead, unit_id)
    && case dict.get(bot.units.others, unit_id) {
      Ok(seen_at) ->
        creature_route.distance(
          bot.at,
          moving.place_now(bot:, unit_id:, seen_at:),
        )
        <=. leash_metres
      Error(Nil) -> False
    }
  }
  let known =
    fight_plan.attackers(
      foes: bot.foes,
      fighting: bot.units.fighting,
      living:,
      now_ms: bot.env.now(),
    )
  use <- bool.guard(
    when: known != [] || !set.contains(bot.units.fighting, bot.own),
    return: known,
  )
  let near =
    finding.hostile_units(bot)
    |> result.unwrap([])
    |> list.filter(fn(held) {
      creature_route.distance(bot.at, held.1)
      <=. bot.env.rows.aggro_range_metres
    })
    |> list.map(pair.first)
    |> set.from_list
  fight_plan.attackers(
    foes: fight_plan.Foes(..bot.foes, struck: dict.new(), threats: near),
    fighting: bot.units.fighting,
    living:,
    now_ms: bot.env.now(),
  )
}

/// The bot before it picks its next creature. On a route it strikes every unit that fights
/// it, walks off from a fight with none of them in it, and then rests to full health.
pub fn alone_and_rested(bot bot: Bot) -> Result(Bot, Halt) {
  case bot.going {
    None -> rested(bot:, before: None)
    Some(_) -> cleared(bot:, waits: 0, walked: False)
  }
}

fn cleared(
  bot bot: Bot,
  waits waits: Int,
  walked walked: Bool,
) -> Result(Bot, Halt) {
  use <- bool.guard(when: bot_state.is_dead(bot:), return: Ok(bot))
  case fight_plan.next_struck(attackers(bot)) {
    Some(unit_id) -> {
      use plan <- result.try(plan_of(bot))
      use bot <- result.try(fought_out(
        bot,
        unit_id:,
        from: bot.at,
        killer: plan.killer,
      ))
      cleared(bot:, waits: 0, walked: False)
    }
    None ->
      case set.contains(bot.units.fighting, bot.own) {
        True if waits < save_combat_tries -> {
          bot.env.advance(rest_step_ms)
          cleared(bot: hearing.settle(bot), waits: waits + 1, walked:)
        }
        True if !walked -> {
          use bot <- result.try(walked_off(bot))
          cleared(bot:, waits: 0, walked: True)
        }
        True ->
          Error(Blocked(
            bot:,
            reason: "the fight did not end after the bot walked off",
          ))
        False -> {
          use bot <- result.try(rested(bot:, before: None))
          // A unit that struck during the rest is fought before the next is picked.
          case set.contains(bot.units.fighting, bot.own) {
            True -> cleared(bot:, waits: 0, walked:)
            False -> {
              let foes = fight_plan.Foes(..bot.foes, strikers: set.new())
              Ok(Bot(..bot, foes:))
            }
          }
        }
      }
  }
}

/// The bot at the quiet place (`finding.quiet_place`) `walk_off_metres` from where it
/// stands.
pub fn walked_off(bot: Bot) -> Result(Bot, Halt) {
  let to = finding.quiet_place(bot:, unit: bot.at, metres: walk_off_metres)
  moving.move(bot, to:)
}

/// The fight of the unit from `from`; one the bot cannot end while it lives is given up, and
/// left to the walk off.
fn fought_out(
  bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
  killer killer: fight_plan.Press,
) -> Result(Bot, Halt) {
  let unit = case dict.get(bot.units.others, unit_id) {
    Ok(seen_at) -> moving.place_now(bot:, unit_id:, seen_at:)
    Error(Nil) -> from
  }
  case
    fight_by_turns(bot, unit_id:, from:, unit:, killer:, turns: turns_at_most)
  {
    Error(Blocked(bot: blocked, reason:)) ->
      case bot_state.is_dead(bot: blocked) {
        True -> Error(Blocked(bot: blocked, reason:))
        False -> Ok(given_up(blocked, unit_id))
      }
    ended -> ended
  }
}

fn given_up(bot: Bot, unit_id: Int) -> Bot {
  let bot = gave_up_on(bot, unit_id)
  let given_up = set.insert(bot.foes.given_up, unit_id)
  Bot(..bot, foes: fight_plan.Foes(..bot.foes, given_up:))
}

/// The bot that has noted, for its hunt, a fight it gave up on the unit.
fn gave_up_on(bot: Bot, unit_id: Int) -> Bot {
  let gave_up_on = set.insert(bot.foes.gave_up_on, unit_id)
  Bot(..bot, foes: fight_plan.Foes(..bot.foes, gave_up_on:))
}

/// Goes on with the fight unless the bot does not fight the unit alone, before any press on
/// it.
fn unless_left_alone(
  bot bot: Bot,
  unit_id unit_id: Int,
  fight fight: fn() -> Result(Bot, Halt),
) -> Result(Bot, Halt) {
  case finding.unit_stop(bot:, unit_id:) {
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
  draws draws: Int,
  slaying slaying: fight_plan.Slaying,
) -> Result(Bot, Halt) {
  let enough = fn(bot: Bot) {
    hearing.kills_since(units: bot.units, creatures:, before:) >= kills
  }
  // A route's slay ends only once its unit is out of its fight.
  use <- bool.guard(
    when: enough(bot)
      && {
      option.is_none(bot.going) || !set.contains(bot.units.fighting, bot.own)
    },
    return: Ok(bot),
  )
  use bot <- result.try(alone_and_rested(bot:))
  use <- bool.guard(when: enough(bot), return: Ok(bot))
  use bot <- result.try(with_bar(bot))
  use #(bot, found, found_at, groups) <- result.try(find_unpassed(
    bot,
    groups:,
    creatures:,
  ))
  let wanted = result.unwrap(list.first(groups), creatures)
  use plan <- result.try(plan_of(bot))
  let killer = plan.killer
  let #(bot, pick) =
    picked(bot, creatures: wanted, killer:, found: #(found, found_at), slaying:)
  let anew = fn(bot: Bot, draws) {
    slay_since(bot:, creatures:, groups:, kills:, before:, draws:, slaying:)
  }
  case pick {
    None -> anew(bot, draws)
    Some(#(unit_id, at)) ->
      slay_one(
        bot:,
        unit_id:,
        at:,
        again: fn(bot, draws) { anew(hearing.settle(bot), draws) },
        gone: anew(_, draws),
        draws:,
      )
  }
}

/// `slay_since` from the unit it took on: `again` goes on with it after a fight and `gone`
/// when the unit left.
fn slay_one(
  bot bot: Bot,
  unit_id unit_id: Int,
  at at: Point,
  again again: fn(Bot, Int) -> Result(Bot, Halt),
  gone gone: fn(Bot) -> Result(Bot, Halt),
  draws draws: Int,
) -> Result(Bot, Halt) {
  use plan <- result.try(plan_of(bot))
  let killer = plan.killer
  use <- unless_left_alone(bot:, unit_id:)
  let unit = moving.place_now(bot:, unit_id:, seen_at: at)
  let stands = finding.side_of(bot:, unit_id:, at: unit, press: killer)
  use ready <- result.try(ready_at(bot, unit_id:, unit:, from: stands, killer:))
  use bot, stands <- when_there(ready:, gone:)
  let drawn = case bot.going {
    Some(_) if draws < draws_most -> drawn_out(bot, unit_id:, unit:, stands:)
    _ -> None
  }
  use <- unless_one_is_drawn(drawn, fn(drawn_id, at) {
    let from = finding.side_of(bot:, unit_id: drawn_id, at:, press: killer)
    use stood <- result.try(moving.stand(bot:, from:, facing: at))
    use bot <- result.try(fought_out(stood, unit_id: drawn_id, from:, killer:))
    again(bot, draws + 1)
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
      again(bot, draws)
    }
    None -> {
      use bot <- result.try(killed_by_the_killer(
        bot,
        unit_id:,
        from: stands,
        killer:,
      ))
      again(bot, draws)
    }
  }
}

/// The unit to draw out before the counted one is fought from `stands`: a living hostile unit
/// in no fight that the bot fights alone.
fn drawn_out(
  bot: Bot,
  unit_id unit_id: Int,
  unit unit: Point,
  stands stands: Point,
) -> Option(#(Int, Point)) {
  fight_plan.drawn_first(
    counted: #(unit_id, unit),
    others: finding.hostile_units(bot)
      |> result.unwrap([])
      |> list.filter(fn(held) {
        !set.contains(bot.units.fighting, held.0)
        && !set.contains(bot.foes.given_up, held.0)
        && dict.has_key(bot.units.creatures, held.0)
        && option.is_none(finding.unit_stop(bot:, unit_id: held.0))
      }),
    stand: stands,
    ring_metres: bot.env.rows.aggro_range_metres,
  )
}

/// `draw` of the unit to draw out, else `fight`.
fn unless_one_is_drawn(
  drawn: Option(#(Int, Point)),
  draw: fn(Int, Point) -> Result(Bot, Halt),
  fight: fn() -> Result(Bot, Halt),
) -> Result(Bot, Halt) {
  case drawn {
    Some(#(unit_id, at)) -> draw(unit_id, at)
    None -> fight()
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
  use stood <- result.try(moving.stand(bot:, from:, facing: unit))
  let bot = aimed(stood, at: unit, killer:)
  let wait_ms = int.max(killer.wait_ms, bot.held_ms)
  ready_to_strike(
    bot: waited(Bot(..bot, held_ms: 0), ms: wait_ms),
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
        Error(Stopped(bot: looked, stop: NoUnitStands(..)) as halt)
        | Error(Stopped(bot: looked, stop: TooDear(..)) as halt) ->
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

/// A route's fight on a unit: each turn it strikes the unit that fights it most
/// (`fight_plan.next_struck`), the unit named while none does, from where the plan's killer
/// reaches, with what `fight_plan.turn` picks from the bar it saved (the killer alone with
/// none), until the named unit is dead or gone. It ends while the health of the unit struck
/// falls too little (`fight_plan.progressed`), or, of a unit whose health it was not told and
/// in a play that is no route, after `turns`. An unanswered press or a refused free strike ends
/// it too.
pub fn fight_by_turns(
  bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
  unit unit: Point,
  killer killer: fight_plan.Press,
  turns turns: Int,
) -> Result(Bot, Halt) {
  fight_turns(
    bot,
    unit_id:,
    from:,
    unit:,
    killer:,
    turns:,
    progress: dict.new(),
    until: None,
  )
}

/// Where a fight that leaves its unit standing ends: its health at `percent` of its maximum
/// or under, and at `health` or under once a refusal showed the told health too high.
pub type Wound {
  Wound(percent: Int, health: Option(Int))
}

/// Whether the told health of the unit is down to the wound; never while its maximum is not
/// known.
fn wounded(bot: Bot, unit_id unit_id: Int, until until: Wound) -> Bool {
  case
    dict.get(bot.foes.health, unit_id),
    dict.get(bot.foes.max_health, unit_id)
  {
    Ok(health), Ok(most) ->
      health * 100 <= most * until.percent
      && health <= option.unwrap(until.health, health)
    _, _ -> False
  }
}

/// Fights the unit until it is wounded and leaves it standing; a hit that takes it past the
/// wound leaves it dead. A unit that already fights the bot is fought on with no rest first,
/// which would kill it.
pub fn wound(
  bot: Bot,
  unit_id unit_id: Int,
  at at: Point,
  until until: Wound,
) -> Result(Bot, Halt) {
  use bot <- result.try(case set.contains(bot.units.fighting, unit_id) {
    True -> Ok(bot)
    False -> alone_and_rested(bot:)
  })
  use bot <- result.try(with_bar(bot))
  use plan <- result.try(plan_of(bot))
  let killer = plan.killer
  use <- unless_left_alone(bot:, unit_id:)
  let unit = moving.place_now(bot:, unit_id:, seen_at: at)
  let stands = finding.side_of(bot:, unit_id:, at: unit, press: killer)
  use ready <- result.try(ready_at(bot, unit_id:, unit:, from: stands, killer:))
  use bot, from <- when_there(ready:, gone: Ok)
  fight_turns(
    bot,
    unit_id:,
    from:,
    unit:,
    killer:,
    turns: turns_at_most,
    progress: dict.new(),
    until: Some(until),
  )
}

/// The kill of a unit the bot left standing, once its tool is pressed: the server changes no
/// side for it, so it goes on fighting.
pub fn finish(bot: Bot, unit_id unit_id: Int) -> Result(Bot, Halt) {
  use plan <- result.try(plan_of(bot))
  fought_out(bot, unit_id:, from: bot.at, killer: plan.killer)
}

fn fight_turns(
  bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
  unit unit: Point,
  killer killer: fight_plan.Press,
  turns turns: Int,
  progress progress: Dict(Int, fight_plan.Progress),
  until until: Option(Wound),
) -> Result(Bot, Halt) {
  use <- bool.guard(
    when: set.contains(bot.units.dead, unit_id)
      || option.map(until, wounded(bot, unit_id:, until: _)) == Some(True),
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
  let began_ms = bot.env.now()
  // A holdout's fight also turns on a creature of the world that strikes the bot, then back
  // to the unit named.
  let struck = case bot.going {
    Some(_) -> fight_plan.next_struck(attackers(bot)) |> option.unwrap(unit_id)
    None -> unit_id
  }
  let at = case dict.get(bot.units.others, struck) {
    Ok(seen_at) if struck != unit_id ->
      moving.place_now(bot:, unit_id: struck, seen_at:)
    _ -> unit
  }
  // A step out of a shape moved the bot: it fights on from where it stands.
  let from = case bot.going {
    Some(_) -> bot.at
    None -> from
  }
  let bot = aimed(bot, at:, killer:)
  let ready =
    ready_to_strike(
      bot:,
      unit_id: struck,
      press: killer,
      from:,
      unit: at,
      tries: approach_tries,
    )
  // An attacker the bot cannot reach is given up, and the fight goes on.
  use ready <- result.try(case ready {
    Error(Blocked(bot:, ..)) if struck != unit_id ->
      Ok(Gone(given_up(bot, struck)))
    ready -> ready
  })
  use bot, from <- when_there(ready:, gone: fn(bot) {
    case struck == unit_id {
      True -> Ok(bot)
      False ->
        fight_turns(
          bot,
          unit_id:,
          from:,
          unit:,
          killer:,
          turns: turns - 1,
          progress:,
          until:,
        )
    }
  })
  let at = moving.place_now(bot:, unit_id: struck, seen_at: at)
  let unit = case struck == unit_id {
    True -> at
    False -> unit
  }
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
  let #(held, barred) = case bot.going {
    Some(_) -> #(dict.values(bot.foes.held), bot.foes.barred)
    None -> #([], set.new())
  }
  let seen =
    fight_plan.Seen(
      health: health_of(bot:),
      most: bot.max_health,
      pools: seen_pools(bot),
      now_ms: bot.env.now(),
      ready_ms: bot.ready_ms,
      metres: creature_route.distance(from, at),
      held:,
      barred:,
    )
  let health_then = health_told(bot, unit_id: struck)
  use #(bot, spent) <- result.try(case fight_plan.turn(bar:, seen:) {
    None -> Ok(#(waited(bot, ms: turn_wait_ms), True))
    Some(ability) ->
      case may_press(bot, lands_ms: ability.lands_ms) {
        True -> pressed_in_turn(bot, unit_id: struck, from:, ability:)
        False -> Ok(#(waited(bot, ms: turn_wait_ms), True))
      }
  })
  let again = fn(bot, turns, progress) {
    fight_turns(bot, unit_id:, from:, unit:, killer:, turns:, progress:, until:)
  }
  case health_then, health_told(bot, unit_id: struck) {
    Ok(health_then), Ok(health) -> {
      let ms = int.max(turn_wait_ms, bot.env.now() - began_ms)
      let #(bot, turned) = case spent {
        True -> {
          let fought_ms = bot.foes.fought_ms + ms
          bot.env.told(bot_state.Fought(ms:, dealt: 0, taken: 0))
          #(
            Bot(..bot, foes: fight_plan.Foes(..bot.foes, fought_ms:)),
            fight_plan.Struck(health:, ms:),
          )
        }
        False -> #(bot, fight_plan.Refused)
      }
      let held =
        dict.get(progress, struck)
        |> result.lazy_unwrap(fn() {
          fight_plan.progress_from(health: health_then)
        })
      case fight_plan.progressed(held:, turned:) {
        Ok(held) -> again(bot, turns, dict.insert(progress, struck, held))
        Error(unended) ->
          case set.contains(bot.units.dead, struck), struck == unit_id {
            True, _ -> again(bot, turns, progress)
            False, False -> again(given_up(bot, struck), turns, progress)
            False, True ->
              Error(Blocked(
                bot: gave_up_on(bot, struck),
                reason: unended_reason(struck, unended),
              ))
          }
      }
    }
    _, _ -> again(bot, turns - 1, progress)
  }
}

/// The last health told of the unit, which a route judges its fight on; none in a play that is
/// no route.
fn health_told(bot: Bot, unit_id unit_id: Int) -> Result(Int, Nil) {
  case bot.going {
    Some(_) -> dict.get(bot.foes.health, unit_id)
    None -> Error(Nil)
  }
}

fn unended_reason(unit_id: Int, unended: fight_plan.Unended) -> String {
  "the unit "
  <> int.to_string(unit_id)
  <> case unended {
    fight_plan.HealthStood -> " lost no health for a while"
    fight_plan.TooSlow -> " loses health too slowly to die"
  }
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

/// One press of an ability of the bar at the unit, and whether the server accepted it. An
/// accepted press holds the ability for its recharge, a refused one for
/// `fight_plan.refused_wait_ms`; the free strike refused `fight_plan.strikes_refused_most`
/// times in a row ends the fight. On a route an ability refused for the caster's own cast
/// condition (151) is barred until the fight ends: the bot is not told of the effect the
/// condition asks for.
fn pressed_in_turn(
  bot: Bot,
  unit_id unit_id: Int,
  from from: Point,
  ability ability: fight_plan.Slotted,
) -> Result(#(Bot, Bool), Halt) {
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
  // A route waits for the landing in slices, and takes each read as it comes.
  let route = option.is_some(bot.going)
  let #(bot, frames, have) =
    fight_bot.press_through_a_hold(
      bag_index: ability.bag_index,
      cast_ms: ability.lands_ms,
      reading: bot.env.reading,
      state: bot,
      landing: case route {
        True -> sliced_landing
        False ->
          fight_bot.one_read(
            game: bot.game,
            reading: bot.env.reading,
            advance: bot.env.advance,
          )
      },
      heard: fn(bot, frames, have) {
        case route {
          True -> hearing.took(bot:, frames:, have:)
          False -> bot
        }
      },
      game: bot.game,
      have: bot.have,
      cast_id:,
      silence: bot.env.silence,
      answered:,
      waiting_for: "the answer to the press with client cast id "
        <> int.to_string(cast_id),
    )
  let bot = case route {
    True -> bot
    False -> hearing.took(bot:, frames:, have:)
  }
  let bot = Bot(..bot, cast_id: cast_id + 1)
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
      let bot = Bot(..bot, strikes_refused: 0)
      // Only a recharge holds the ability back: the wait below spends the rest.
      let bot = case ability.recharge_ms {
        0 -> bot
        recharge_ms ->
          held_until(bot, pressed_ms + ability.lands_ms + recharge_ms)
      }
      let bot = waited(bot, ms: int.max(0, ability.free_ms - ability.lands_ms))
      Ok(#(bot, True))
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
        Ok(strikes_refused) -> {
          let barred = case
            option.is_some(bot.going)
            && list.contains(
              results,
              cast_result.to_value(cast_result.PrereqCasterCast),
            )
          {
            True -> set.insert(bot.foes.barred, ability.spell4_base_id)
            False -> bot.foes.barred
          }
          let bot =
            Bot(
              ..bot,
              strikes_refused:,
              foes: fight_plan.Foes(..bot.foes, barred:),
            )
          Ok(#(
            held_until(bot, bot.env.now() + fight_plan.refused_wait_ms),
            option.is_none(bot.going),
          ))
        }
      }
    }
  }
}

/// The bot once `ms` of the clock have passed and it has read. A route cuts the wait into
/// slices of the bot's reaction time, and looks at its warnings after each read, so that it
/// is never blind for long.
pub fn waited(bot: Bot, ms ms: Int) -> Bot {
  case bot.going {
    None -> {
      bot.env.advance(ms)
      hearing.settle(bot)
    }
    Some(_) -> {
      let slice = int.min(ms, telegraph_step.reaction_ms)
      bot.env.advance(slice)
      let bot = looked(hearing.settle(bot))
      case ms > slice {
        True -> waited(bot, ms: ms - slice)
        False -> bot
      }
    }
  }
}

/// The longest wait up to a landing that stays in one piece; a longer one is cut.
const whole_landing_ms = 500

/// A route's wait for a press to land, its frames among the press's. A long one is cut into
/// slices (`waited`).
fn sliced_landing(
  bot: Bot,
  ms: Int,
  have: BitArray,
) -> #(Bot, List(Frame), BitArray) {
  let began = list.length(bot.chunks)
  let bot = case ms > whole_landing_ms {
    True -> waited(Bot(..bot, have:), ms:)
    False -> {
      bot.env.advance(ms)
      looked(hearing.settle(Bot(..bot, have:)))
    }
  }
  #(bot, hearing.read_since(bot:, began:), bot.have)
}

/// The bot's warnings placed where the units stand now, each strike it stands in judged, and
/// one step taken out of a shape it can leave (`telegraph_step.step`).
fn looked(bot: Bot) -> Bot {
  case bot.going, bot_state.is_dead(bot:) {
    Some(going), False -> {
      let place_of = fn(unit_id) {
        dict.get(bot.units.others, unit_id)
        |> result.map(fn(seen_at) { moving.place_now(bot:, unit_id:, seen_at:) })
      }
      let telegraphs =
        telegraph_step.placed(
          telegraphs: going.telegraphs,
          own: bot.own,
          at: bot.at,
          place_of:,
        )
        |> telegraph_step.judged(
          at: bot.at,
          now_ms: bot.env.now(),
          held: option.is_some(moving.immobile(bot)),
        )
      let now_ms = bot.env.now()
      let bot = Bot(..bot, going: Some(Going(..going, telegraphs:)))
      let next =
        telegraph_step.step(
          telegraphs:,
          at: bot.at,
          now_ms:,
          held: option.is_some(moving.immobile(bot)),
        )
        |> option.then(telegraph_step.paced(
          from: bot.at,
          to: _,
          since_ms: now_ms - going.stepped_ms,
        ))
      case next {
        // `telegraph_step.step` gives no place to a held bot.
        Some(place) -> stepped(moving.stride(bot, to: place), now_ms:)
        None -> bot
      }
    }
    _, _ -> bot
  }
}

/// The bot that has stepped at `now_ms`.
fn stepped(bot: Bot, now_ms now_ms: Int) -> Bot {
  let going =
    option.map(bot.going, fn(going) { Going(..going, stepped_ms: now_ms) })
  Bot(..bot, going:)
}

/// The bot that knows what its step keeps to: the unit at `at`, where its killer strikes it
/// from, the hostile units not fighting and their ring, and a holdout's starter.
fn aimed(bot: Bot, at at: Point, killer killer: fight_plan.Press) -> Bot {
  case bot.going {
    None -> bot
    Some(going) -> {
      let idle =
        finding.hostile_units(bot)
        |> result.unwrap([])
        |> list.filter(fn(held) { !set.contains(bot.units.fighting, held.0) })
        |> list.map(pair.second)
      let fight =
        telegraph_step.Fight(
          target: at,
          reach_metres: killer.reach_metres,
          idle:,
          ring_metres: bot.env.rows.aggro_range_metres,
          held_near: option.map(bot.holding, fn(starter) {
            #(starter, soldier_hold.hold_metres)
          }),
        )
      let telegraphs =
        telegraph_step.Telegraphs(..going.telegraphs, fight: Some(fight))
      Bot(..bot, going: Some(Going(..going, telegraphs:)))
    }
  }
}

/// Whether the press may start, which a play that is no route always may.
fn may_press(bot: Bot, lands_ms lands_ms: Int) -> Bool {
  case bot.going {
    None -> True
    Some(going) ->
      telegraph_step.may_press(
        telegraphs: going.telegraphs,
        at: bot.at,
        now_ms: bot.env.now(),
        lands_ms:,
        held: option.is_some(moving.immobile(bot)),
      )
  }
}

/// Whether a strike still to come holds the place, which a play that is no route never sees.
fn in_a_shape(bot: Bot, place place: Point) -> Bool {
  case bot.going {
    None -> False
    Some(going) ->
      telegraph_step.holds(
        telegraphs: going.telegraphs,
        at: place,
        now_ms: bot.env.now(),
      )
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
/// slots filled from its bag (`fight_plan.bar`), the level's ability points spent on them
/// (`fight_plan.tiers_of_bar`) and its AMP power on its class's AMPs
/// (`fight_plan.amps_of_level`), saved out of combat (0x00B1). One refused for a fight (30) or a
/// dead player (27), or a fight that goes on, leaves the old bar and tries again before the
/// next. Under blows it does not wait for the fight's end.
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
      let tiers = spell_tier.tiers(tables: bot.env.sources.tables)
      let kit =
        fight_plan.Kit(
          tiers: fight_plan.tiers_of_bar(
            bar: abilities,
            tiers:,
            points: ability_points.total(tables: bot.env.sources.tables, level:),
            level:,
          ),
          amps: fight_plan.amps_of_level(
            tables: bot.env.sources.tables,
            class_id: family.class_id,
            level:,
            held: bot.held_kit.amps,
          ),
        )
      game_client.save_tiers(
        game: bot.game,
        bar: fight_plan.action_set(bar: abilities, open_slots: open),
        changes: fight_plan.tier_changes(
          wanted: kit.tiers,
          held: bot.held_kit.tiers,
          tiers:,
        ),
        amp_ids: kit.amps,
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
        [1, ..] -> {
          bot.env.told(bot_state.KitSaved(level:, kit:))
          Ok(Bot(..bot, bar: Some(Barred(level:, abilities:))))
        }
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
      ready_to_strike(
        bot: waited(bot, ms: approach_wait_ms),
        unit_id:,
        press:,
        from:,
        unit:,
        tries: tries - 1,
      )
    }
    fight_plan.StandAt(place:) -> {
      // A route stays on the side it chose.
      let toward = option.or(bot.holding, option.map(bot.going, fn(_) { from }))
      let place =
        option.map(toward, soldier_hold.stand_toward(
          unit:,
          starter: _,
          stand_metres: press.stand_metres,
        ))
        |> option.unwrap(place)
      // The bot does not move back into a shape it is about to be struck in.
      use #(bot, from) <- result.try(case in_a_shape(bot, place:) {
        True -> Ok(#(waited(bot, ms: approach_wait_ms), bot.at))
        False ->
          moving.stand(bot:, from: place, facing: unit)
          |> result.map(pair.new(_, place))
      })
      ready_to_strike(bot:, unit_id:, press:, from:, unit:, tries: tries - 1)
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
