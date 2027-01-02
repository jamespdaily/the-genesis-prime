//// The route bot's rule: what a new character does next on its way to level 50, and the
//// legs it goes by. A leg is one zone for one side; its entry level is the level the bot
//// needs to go there.
////
//// ```
//// Facts + Limits ── next ──▶ Quest | Hunt | Leave(exit) | Travel(leg, grant) | Stop(reason)
//// ```
////
//// The first row that matches wins:
////
//// - level 50: stop, reached;
//// - the quest or minute bound is spent: stop, that bound;
//// - one leg is played and the next one's entry level is reached: stop, leg done;
//// - the leg has an exit and the plan has a quest action: quest, which may be the exit's own
////   press (quest 3963);
//// - the leg's exit is open and not yet tried: leave by it, at any level;
//// - the next leg's entry level is reached and its fare is held: travel;
//// - the plan has a quest action: quest;
//// - there is prey, the hunt is not over and its kill bound is not spent: hunt;
//// - the next leg's entry level is reached, so the fare is short: stop, fare short, or grant
////   the rest and travel where the limits say so;
//// - otherwise: stop, level short, with why no hunt is left.
////
//// A start leg's exit opens on the achievement of its zone's last boss (Prerequisite 12979,
//// 11752, 10053 and 19674). The bot reads the achievement alone: Everstar Grove's exit also
//// opens while quest 6844 is open, which the bot does not leave by.
////
//// The entry level of a leg with a taxi node is the node's `recommendedMinLevel` (TaxiNode),
//// and its world and zone are those of the node's WorldLocation2. The fares are what a ride
//// from another world costs (`shared/spell/rapid_transport.decide`); a leg in the world of
//// the one before it is reached by one move and costs nothing.

import bots/bot_measure
import bots/fight_plan
import bots/route_bot/bot_state.{type HuntEnd}
import bots/route_bot/doors
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2
import genesis_prime/data/world/combatant
import genesis_prime/shared/creature/spawn.{type WorldSpawns}
import genesis_prime/shared/unit/faction_level
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The level a route ends at (GameFormula 145's first value).
pub const top_level = 50

/// The most kills a start zone's hunt makes: a guess.
const start_zone_kills = 200

/// The most kills a hunt makes at one level elsewhere: a guess above the about 311 that level
/// 49 takes, so it ends only a hunt that brings no level.
const level_kills = 500

/// How far below and above the bot's level its prey may be.
const prey_below = 2

const prey_above = 1

pub type Side {
  Exile
  Dominion
}

/// One zone for one side: its entry level is the level the bot needs to go there.
pub type Leg {
  Leg(
    side: Side,
    zone: Int,
    name: String,
    world: Int,
    level: Int,
    node: Option(Int),
    fare: Int,
    exit: Option(Exit),
  )
}

/// The way out of a start zone: the exit object, the achievement that opens it and the leg
/// its yes lands in.
pub type Exit {
  Exit(creature: Int, achievement: Int, lands_in: Leg)
}

/// What bounds a run: `one_leg` plays a made-ready character through one leg alone, and
/// `grant_fare` grants a short fare instead of stopping.
pub type Limits {
  Limits(quests: Option(Int), minutes: Int, one_leg: Bool, grant_fare: Bool)
}

/// What the rule reads between two actions. `onward` is the next leg of the route, none at
/// the last, and `open_exit` the leg's exit while it is open and not yet tried.
pub type Facts {
  Facts(
    level: Int,
    credits: Int,
    has_quest: Bool,
    has_prey: Bool,
    kills_in_leg: Int,
    kills_at_level: Int,
    hunt_over: Option(HuntEnd),
    quests_ended: Int,
    elapsed_ms: Int,
    leg: Leg,
    onward: Option(Leg),
    open_exit: Option(Exit),
  )
}

pub type Order {
  Quest
  Hunt
  Travel(to: Leg, grant: Int)
  Leave(by: Exit)
  Stop(reason: Reason)
}

pub type Reason {
  Reached
  QuestBound(quests: Int)
  MinuteBound(minutes: Int)
  LegDone(next_level: Int)
  FareShort(fare: Int, credits: Int, kills: Int)
  LevelShort(why: NoHunt)
}

/// Why no hunt is left.
pub type NoHunt {
  NoPrey
  KillBound(bound: Int, kills: Int)
  HuntOver(end: HuntEnd)
}

/// The side of a character of this faction.
pub fn side_of(faction_id faction_id: Int) -> Side {
  case faction_id == bot_measure.dominion_faction {
    True -> Dominion
    False -> Exile
  }
}

/// The legs a side's route goes through, in order, after its start zone.
pub fn legs(side side: Side) -> List(Leg) {
  let leg = fn(zone, name, world, level, node, fare) {
    Leg(
      side:,
      zone:,
      name:,
      world:,
      level:,
      node: Some(node),
      fare:,
      exit: None,
    )
  }
  case side {
    Exile -> [
      leg(13, "Algoroc", 51, 6, 38, 7810),
      leg(29, "Galeras", 51, 14, 7, 0),
      leg(137, "Whitevale", 51, 22, 109, 0),
      leg(936, "Farside", 1421, 28, 243, 46_860),
      leg(1402, "Wilderrun", 22, 34, 162, 46_860),
      leg(377, "Malgrave", 1061, 40, 106, 54_670),
      leg(2033, "Grimvault", 1061, 46, 175, 0),
    ]
    Dominion -> [
      leg(483, "Deradune", 22, 6, 55, 7810),
      leg(36, "Auroria", 22, 14, 60, 0),
      leg(137, "Whitevale", 51, 22, 110, 31_240),
      leg(936, "Farside", 1421, 28, 242, 46_860),
      leg(1402, "Wilderrun", 22, 34, 164, 46_860),
      leg(377, "Malgrave", 1061, 40, 106, 54_670),
      leg(2033, "Grimvault", 1061, 46, 174, 0),
    ]
  }
}

/// The legs that are played only alone. Murkmire has no taxi node.
pub fn lone_legs(side side: Side) -> List(Leg) {
  let leg = fn(zone, name, world, level, node, fare) {
    Leg(side:, zone:, name:, world:, level:, node:, fare:, exit: None)
  }
  let murkmire = leg(207, "Murkmire", 51, 34, None, 0)
  case side {
    Exile -> [
      leg(248, "Celestion", 51, 6, Some(87), 15_620),
      leg(122, "Thayd", 51, 14, Some(215), 0),
      murkmire,
    ]
    Dominion -> [
      leg(37, "Ellevar", 22, 6, Some(70), 15_620),
      leg(2191, "Illium", 22, 14, Some(234), 0),
      murkmire,
    ]
  }
}

/// The start zones' legs, each the tutorial's landing of some races.
pub fn start_legs(side side: Side) -> List(Leg) {
  let lands = list.append(legs(side:), lone_legs(side:))
  let leg = fn(zone, name, world, creature, achievement, lands_zone) {
    let exit =
      list.find(lands, fn(leg: Leg) { leg.zone == lands_zone })
      |> option.from_result
      |> option.map(Exit(creature:, achievement:, lands_in: _))
    Leg(side:, zone:, name:, world:, level: 1, node: None, fare: 0, exit:)
  }
  case side {
    Exile -> [
      leg(35, "Northern Wilds", 426, 27_196, 1296, 13),
      leg(1414, "Everstar Grove", 990, 32_269, 1724, 248),
    ]
    Dominion -> [
      leg(1304, "Levian Bay", 1387, 46_980, 1523, 37),
      leg(622, "Crimson Isle", 870, 39_962, 1730, 483),
    ]
  }
}

/// The worlds the legs of both sides play in and the exits of their start zones, by which a
/// stored row is a door or not (`doors`).
pub fn door_legs() -> doors.Legs {
  let sides = [Exile, Dominion]
  let starts = list.flat_map(sides, fn(side) { start_legs(side:) })
  let played =
    list.flat_map(sides, fn(side) { list.append(legs(side:), lone_legs(side:)) })
  doors.Legs(
    worlds: set.from_list(
      list.map(list.append(starts, played), fn(leg) { leg.world }),
    ),
    start_exits: set.from_list(
      list.filter_map(starts, fn(leg) {
        option.to_result(leg.exit, Nil)
        |> result.map(fn(exit) { exit.creature })
      }),
    ),
  )
}

/// The quests of Drusera a side is offered on any leg, whatever zone its row names: the two
/// that open the story and the ten that are played in a story world and handed in under the
/// side's capital.
pub fn story_quests(side side: Side) -> List(Int) {
  case side {
    Exile -> [10_096, 8869, 8872, 9084, 9086, 9088]
    Dominion -> [10_097, 8870, 8873, 9085, 9089, 9090]
  }
}

/// The leg of the route after this one: the first entered at a higher level.
pub fn onward(leg leg: Leg) -> Option(Leg) {
  list.find(legs(side: leg.side), fn(next) { next.level > leg.level })
  |> option.from_result
}

/// What the bot does next: the first matching row of the rule.
pub fn next(facts facts: Facts, limits limits: Limits) -> Order {
  use <- bool.guard(when: facts.level >= top_level, return: Stop(Reached))
  case limits.quests {
    Some(quests) if facts.quests_ended >= quests -> Stop(QuestBound(quests:))
    _ -> within_the_minutes(facts:, limits:)
  }
}

fn within_the_minutes(facts facts: Facts, limits limits: Limits) -> Order {
  use <- bool.guard(
    when: facts.elapsed_ms >= limits.minutes * 60_000,
    return: Stop(MinuteBound(minutes: limits.minutes)),
  )
  let ready =
    option.then(facts.onward, fn(next) {
      case facts.level >= next.level {
        True -> Some(next)
        False -> None
      }
    })
  let quests_first = option.is_some(facts.leg.exit) && facts.has_quest
  case ready, facts.open_exit {
    Some(next), _ if limits.one_leg -> Stop(LegDone(next_level: next.level))
    _, _ if quests_first -> Quest
    _, Some(exit) -> Leave(by: exit)
    Some(next), None if facts.credits >= next.fare -> Travel(to: next, grant: 0)
    _, None if facts.has_quest -> Quest
    _, None ->
      case no_hunt(facts:), ready {
        None, _ -> Hunt
        Some(_), Some(next) ->
          case limits.grant_fare {
            True -> Travel(to: next, grant: next.fare - facts.credits)
            False ->
              Stop(FareShort(
                fare: next.fare,
                credits: facts.credits,
                kills: facts.kills_in_leg,
              ))
          }
        Some(why), None -> Stop(LevelShort(why:))
      }
  }
}

/// Why no hunt is left, none while one is.
fn no_hunt(facts facts: Facts) -> Option(NoHunt) {
  let #(made, bound) = case facts.leg.level {
    1 -> #(facts.kills_in_leg, start_zone_kills)
    _ -> #(facts.kills_at_level, level_kills)
  }
  case facts.hunt_over {
    Some(end) -> Some(HuntOver(end:))
    None if !facts.has_prey -> Some(NoPrey)
    None if made >= bound -> Some(KillBound(bound:, kills: made))
    None -> None
  }
}

/// The quests a made-ready leg marks done: the prerequisites, at any depth, of the quests of
/// `zones` offered to the side, that are not quests of `zones` themselves.
pub fn marked_done(
  tables tables: table_store.Tables,
  zones zones: List(Int),
  side side: Side,
) -> List(Int) {
  let enum = case side {
    Exile -> 0
    Dominion -> 1
  }
  let zones = set.from_list(zones)
  let rows =
    quest2.all(tables)
    |> list.map(fn(row) { #(row.id, row) })
    |> dict.from_list
  let inside = fn(row: quest2.Quest2) { set.contains(zones, row.world_zone_id) }
  let offered =
    quest2.all(tables)
    |> list.filter(fn(row) {
      inside(row)
      && {
        row.quest_player_faction_enum == enum
        || row.quest_player_faction_enum == 2
      }
    })
  prerequisites(
    rows: offered,
    of: fn(id) {
      case dict.get(rows, id) {
        Ok(row) -> Some(row)
        Error(Nil) -> None
      }
    },
    seen: set.new(),
  )
  |> set.to_list
  |> list.filter(fn(id) {
    case dict.get(rows, id) {
      Ok(row) -> !inside(row)
      Error(Nil) -> True
    }
  })
  |> list.sort(int.compare)
}

/// Every prerequisite quest of the rows, and of their prerequisites in turn.
fn prerequisites(
  rows rows: List(quest2.Quest2),
  of of: fn(Int) -> Option(quest2.Quest2),
  seen seen: Set(Int),
) -> Set(Int) {
  case rows {
    [] -> seen
    [row, ..rest] -> {
      let found =
        [row.preq_quest0, row.preq_quest01, row.preq_quest02]
        |> list.filter(fn(id) { id != 0 && !set.contains(seen, id) })
      prerequisites(
        rows: list.append(option.values(list.map(found, of)), rest),
        of:,
        seen: list.fold(found, seen, set.insert),
      )
    }
  }
}

/// The creatures a hunt may kill: those a stored spawn of the world places at a level near
/// the bot's, that its faction may attack, that the bot may fight at `damage_a_second`
/// (`fight_plan.may_be_fought`, which leaves out a target dummy by its health) and that one
/// player fights.
pub fn prey(
  spawns spawns: WorldSpawns,
  tables tables: table_store.Tables,
  faction_id faction_id: Int,
  level level: Int,
  damage_a_second damage_a_second: Int,
) -> List(Int) {
  let levels = faction_level.build(tables:)
  dict.values(spawns.by_id)
  |> list.filter(fn(spawn) {
    spawn.level >= level - prey_below
    && spawn.level <= level + prey_above
    && faction_level.attackable_by(
      levels:,
      player: faction_id,
      unit: spawn.faction_id,
    )
    && fought_alone(
      tables:,
      creature: spawn.creature_id,
      health: spawn.max_health,
      damage_a_second:,
    )
  })
  |> list.map(fn(spawn) { spawn.creature_id.value })
  |> list.unique
  |> list.sort(int.compare)
}

/// Whether the bot may fight the creature at this health, whether a hunt may pick it (one
/// whose flags let a player target it, `combatant.untargetable`), and whether one player fights
/// it, by its difficulty row.
fn fought_alone(
  tables tables: table_store.Tables,
  creature creature: Creature2Id,
  health health: Int,
  damage_a_second damage_a_second: Int,
) -> Bool {
  case creature2.get(tables:, id: creature) {
    Ok(row) ->
      !combatant.untargetable(creature: row)
      && result.is_ok(fight_plan.may_be_fought(
        creature: row,
        health: Some(health),
        damage_a_second:,
      ))
      && case
        creature2_difficulty.get(
          tables:,
          id: creature2.creature2_difficulty_id(row),
        )
      {
        Ok(difficulty) -> fight_plan.strength_of(difficulty:) == fight_plan.Solo
        Error(Nil) -> False
      }
    Error(Nil) -> False
  }
}
