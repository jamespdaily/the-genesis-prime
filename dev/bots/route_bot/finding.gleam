//// How the quest bot finds a unit of a creature, and walks to where one stands.

import bots/fight_bot
import bots/fight_plan
import bots/route_bot/bot_state.{
  type Bot, type Halt, type Point, type Units, Bot, Stopped, Units,
}
import bots/route_bot/hearing
import bots/route_bot/moving
import bots/route_bot/stops.{type Stop, NoUnitStands, UnitsStayedFighting}
import bots/route_bot/waiting
import bots/silence
import bots/socket_failure
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/sight
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// Why the bot does not fight the unit alone: its creature is made for a group, by the
/// client's Creature2 row of what it was created as and that row's difficulty, or, on a route,
/// its health is more than the bot takes (`fight_plan.may_be_fought`). None for a unit with no
/// such rows.
pub fn unit_stop(bot bot: Bot, unit_id unit_id: Int) -> Option(Stop) {
  let found = {
    use creature_id <- result.try(dict.get(bot.units.creatures, unit_id))
    fight_plan.creature_rows(
      tables: bot.env.sources.tables,
      creature: creature_id,
    )
    |> result.map(fn(rows) { #(creature_id, rows) })
  }
  case found {
    Ok(#(creature_id, #(creature, difficulty))) ->
      stops.group_stop(
        creature_id:,
        strength: fight_plan.strength_of(difficulty:),
      )
      |> option.lazy_or(fn() {
        use <- bool.guard(when: option.is_none(bot.going), return: None)
        case
          fight_plan.may_be_fought(
            creature:,
            health: option.from_result(dict.get(bot.foes.health, unit_id)),
            damage_a_second: fight_plan.damage_a_second(bot.foes),
          )
        {
          Ok(Nil) -> None
          Error(why) ->
            Some(stops.NoCreatureToFight(left: [#(creature_id, why)]))
        }
      })
    Error(Nil) -> None
  }
}

/// Where a creature's units come from: the stored spawn rows of the world data, or the
/// placement the server makes for a quest objective that no stored row serves.
pub type Source {
  StoredSpawn
  PlacedByObjective
}

/// The wait for a removed unit to respawn, in milliseconds of the server's time.
pub const corpse_respawn_ms = 60_000

/// `first`, or, when it found no unit standing, `waits` holds and the bot's unit is alive,
/// what `again` gives a respawn's wait later.
pub fn after_a_respawn(
  first: Result(found, Halt),
  waits waits: fn(Bot) -> Bool,
  again again: fn(Bot) -> Result(found, Halt),
) -> Result(found, Halt) {
  case first {
    Error(Stopped(bot: empty, stop: NoUnitStands(creature_ids:))) -> {
      use <- bool.guard(
        when: bot_state.is_dead(bot: empty) || !waits(empty),
        return: first,
      )
      empty.env.advance(corpse_respawn_ms)
      empty.env.respawn_waited(creature_ids, corpse_respawn_ms)
      again(empty)
    }
    _ -> first
  }
}

/// The nearest unit of one of the creatures that the bot has not used and that stands
/// within sight, waiting for its creation when none is known yet. Where the creatures'
/// units come from stored spawn rows and the caller knows the loaded rows, a creature none
/// of whose rows is loaded ends the path with the stop that names it (`missing_spawn`).
pub fn find(
  bot: Bot,
  creatures: List(Int),
  source: Source,
) -> Result(#(Bot, Int, Point), Halt) {
  case nearest(units: bot.units, from: bot.at, creatures:) {
    Ok(#(unit_id, at)) -> Ok(#(bot, unit_id, at))
    Error(Nil) ->
      case source, stops.missing_spawn(spawns: bot.env.spawns, creatures:) {
        StoredSpawn, Some(stop) -> Error(Stopped(bot:, stop:))
        _, _ if bot.landed -> find_by_walking(bot, creatures, or_stop: False)
        StoredSpawn, None | PlacedByObjective, _ ->
          find(
            hearing.read_until(
              bot,
              what: "0x262 of a unit of Creature2 "
                <> string.join(list.map(creatures, int.to_string), " or "),
              found: fn(frames) {
                list.any(frames, fn(frame) { frame.message_id == 0x0262 })
              },
            ),
            creatures,
            source,
          )
      }
  }
}

/// `find` of a unit that is in no fight: each fighting unit found is passed over for this
/// look. With none left but those, the bot waits for a fight to end and looks again,
/// `calm_waits` times in all.
pub fn find_calm(
  bot: Bot,
  creatures: List(Int),
  passed passed: Set(Int),
  waited waited: Int,
) -> Result(#(Bot, Int, Point), Halt) {
  let spent = bot.units.spent
  let with_spent = fn(bot: Bot, spent) {
    Bot(..bot, units: Units(..bot.units, spent:))
  }
  let restored = with_spent(_, spent)
  let hidden = with_spent(bot, set.union(spent, passed))
  // Before the landing `find` reads until a unit is made, which none need be while the units
  // that stand fight.
  let looked = case
    set.is_empty(passed)
    || bot.landed
    || result.is_ok(nearest(units: hidden.units, from: bot.at, creatures:))
  {
    True -> find(hidden, creatures, StoredSpawn)
    False ->
      Error(Stopped(bot: hidden, stop: NoUnitStands(creature_ids: creatures)))
  }
  case looked |> result.map_error(bot_state.in_halt(_, restored)) {
    Ok(#(found, unit_id, at)) -> {
      let found = restored(found)
      case set.contains(found.units.fighting, unit_id) {
        True ->
          find_calm(
            found,
            creatures,
            passed: set.insert(passed, unit_id),
            waited:,
          )
        False -> Ok(#(found, unit_id, at))
      }
    }
    Error(Stopped(bot: empty, stop: NoUnitStands(..)) as halt) -> {
      use <- bool.guard(
        when: set.is_empty(passed) || bot_state.is_dead(bot: empty),
        return: Error(halt),
      )
      use <- bool.guard(
        when: waited >= stops.calm_waits,
        return: Error(Stopped(
          bot: empty,
          stop: UnitsStayedFighting(creature_ids: creatures),
        )),
      )
      empty.env.advance(stops.calm_wait_ms)
      find_calm(
        hearing.settle(empty),
        creatures,
        passed: set.new(),
        waited: waited + 1,
      )
    }
    Error(halt) -> Error(halt)
  }
}

/// The eight directions around a unit a stand is tried in, on the ground's two axes, the
/// first the one every other stand is made in (`fight_plan.stand_place`).
const directions = [
  #(1.0, 0.0),
  #(0.707, 0.707),
  #(0.0, 1.0),
  #(-0.707, 0.707),
  #(-1.0, 0.0),
  #(-0.707, -0.707),
  #(0.0, -1.0),
  #(0.707, -0.707),
]

/// The place `metres` from the unit with the fewest living hostile units inside the aggro
/// ring of it, the first of `directions` among equals.
pub fn quiet_place(
  bot bot: Bot,
  unit unit: Point,
  metres metres: Float,
) -> Point {
  let hostiles = hostile_units(bot) |> result.unwrap([])
  let crowd = fn(place) {
    list.count(hostiles, fn(other) {
      creature_route.distance(place, other.1)
      <=. bot.env.rows.aggro_range_metres
    })
  }
  list.map(directions, fn(direction) {
    #(unit.0 +. direction.0 *. metres, unit.1, unit.2 +. direction.1 *. metres)
  })
  |> list.sort(fn(left, right) { int.compare(crowd(left), crowd(right)) })
  |> list.first
  |> result.unwrap(fight_plan.stand_place(unit:, stand_metres: metres))
}

/// The living units hostile to the bot's own, with where each stands; none while the bot
/// holds no faction of its own.
pub fn hostile_units(bot: Bot) -> Result(List(#(Int, Point)), Nil) {
  use own <- result.map(dict.get(bot.units.factions, bot.own))
  let levels = faction_level.build(tables: bot.env.sources.tables)
  list.filter(dict.to_list(bot.units.others), fn(held) {
    !set.contains(bot.units.dead, held.0)
    && hearing.hostile(units: bot.units, levels:, own:, unit_id: held.0)
  })
}

/// How near a point must be to a stand that counted to be that stand, in metres along the
/// ground: a bound of this bot's own, a guess, since a body respawns where the last one stood.
const same_stand_metres = 1.0

/// Whether the point is at a stand the goal in hand has counted at (`Units.done`).
fn counted_at(units units: Units, point point: Point) -> Bool {
  list.any(units.done, fn(stand) {
    moving.squared_distance(#(point.0, stand.1, point.2), stand)
    <=. same_stand_metres *. same_stand_metres
  })
}

/// How many of the nearest spawn places of a creature the bot goes to before it stops: a
/// bound of this bot's own, a guess, so that a creature with many spawn rows ends the walk
/// (as a recorded stop) instead of crossing the world.
const places_tried = 6

/// Past the landing the units of the world stand where their spawn rows put them, far from the
/// bot: it goes to the nearest places of the creatures' rows, one at a time and reads what the
/// connection wrote there, until a unit of one of them stands within sight; with none it ends
/// the path with the stop that names the creatures.
pub fn find_by_walking(
  bot: Bot,
  creatures: List(Int),
  or_stop or_stop: Bool,
) -> Result(#(Bot, Int, Point), Halt) {
  let look = walk_for(_, creatures, or_stop:)
  let fresh = set.difference(used_units_of(bot, creatures), bot.waited)
  after_a_respawn(
    look(bot),
    waits: fn(_) { !set.is_empty(fresh) },
    again: fn(empty) {
      look(Bot(..empty, waited: set.union(empty.waited, fresh)))
    },
  )
}

/// `find_by_walking` with no wait for a respawn: the nearest unit in sight, else the walk over
/// the nearest places.
pub fn walk_for(
  bot: Bot,
  creatures: List(Int),
  or_stop or_stop: Bool,
) -> Result(#(Bot, Int, Point), Halt) {
  let places =
    list.flat_map(creatures, fn(creature) {
      dict.get(bot.env.places, creature) |> result.unwrap(or: [])
    })
    |> list.filter(fn(place) { !counted_at(units: bot.units, point: place) })
    |> list.sort(fn(left, right) {
      float.compare(
        moving.squared_distance(left, bot.at),
        moving.squared_distance(right, bot.at),
      )
    })
    |> list.take(places_tried)
  case nearest(units: bot.units, from: bot.at, creatures:) {
    Ok(#(unit_id, at)) -> Ok(#(bot, unit_id, at))
    Error(Nil) -> walk_to_places(bot, creatures:, places:, or_stop:)
  }
}

/// The units of these creatures the bot used up, which the server may have removed for a
/// respawn: a route keeps them by quest and slot (`working_on`).
fn used_units_of(bot: Bot, creatures: List(Int)) -> Set(Int) {
  dict.values(bot.slots)
  |> list.fold(set.new(), fn(all, slot) { set.union(all, slot.used) })
  |> set.filter(fn(unit_id) {
    dict.get(bot.units.creatures, unit_id)
    |> result.map(list.contains(creatures, _))
    |> result.unwrap(False)
  })
}

fn walk_to_places(
  bot: Bot,
  creatures creatures: List(Int),
  places places: List(Point),
  or_stop or_stop: Bool,
) -> Result(#(Bot, Int, Point), Halt) {
  case places {
    [] -> Error(Stopped(bot:, stop: NoUnitStands(creature_ids: creatures)))
    [place, ..rest] -> {
      use bot <- result.try(moving.move(bot, to: place))
      let stands = fn(bot: Bot) {
        nearest(units: bot.units, from: bot.at, creatures:)
      }
      // Under an open silence a place that shows no unit yet is pending until the wait ends:
      // the unit may be created in a later read. A wait that ran out goes on to the next
      // place, and the one at the last place is the tool's timeout. Under `Final` the next
      // place is tried at once.
      let bot = case stands(bot) {
        Ok(_) -> bot
        Error(Nil) ->
          case
            waiting.waited_out_since(
              bot:,
              since: silence.clock(silence: bot.env.silence),
              found: fn(read) { result.is_ok(stands(read)) },
            )
          {
            Ok(bot) -> bot
            Error(fight_bot.RanOut(wait_ms:, ..)) if rest == [] && !or_stop ->
              socket_failure.fail(socket_failure.Silent(
                waiting_for: "a unit of Creature2 "
                  <> stops.creatures_named(creatures)
                  <> " shown at its spawn rows",
                wait_ms:,
              ))
            Error(unfound) -> unfound.state
          }
      }
      case stands(bot) {
        Ok(#(unit_id, at)) -> Ok(#(bot, unit_id, at))
        Error(Nil) -> walk_to_places(bot, creatures:, places: rest, or_stop:)
      }
    }
  }
}

/// The nearest unit of one of the creatures that is neither spent nor dead and stands within sight of
/// the point, with where it stands.
pub fn nearest(
  units units: Units,
  from from: Point,
  creatures creatures: List(Int),
) -> Result(#(Int, Point), Nil) {
  wanted_in_sight(units:, from:, creatures:)
  |> list.sort(fn(left, right) {
    float.compare(
      moving.squared_distance(left.1, from),
      moving.squared_distance(right.1, from),
    )
    |> order.break_tie(int.compare(left.0, right.0))
  })
  |> list.first
}

/// Every unit of one of the creatures that is neither spent nor dead and stands within sight
/// of the point, with where it stands.
pub fn wanted_in_sight(
  units units: Units,
  from from: Point,
  creatures creatures: List(Int),
) -> List(#(Int, Point)) {
  list.filter(dict.to_list(units.others), fn(held) {
    let #(unit_id, at) = held
    case dict.get(units.creatures, unit_id) {
      Ok(creature) ->
        list.contains(creatures, creature)
        && !set.contains(units.spent, unit_id)
        && !set.contains(units.dead, unit_id)
        && !counted_at(units:, point: at)
        && moving.squared_distance(at, from) <=. sight.range *. sight.range
      Error(Nil) -> False
    }
  })
}

/// The unit of the creatures to fight: of those in sight that one player can fight, the one
/// with the fewest other living units hostile to the bot's near the place it would stand at,
/// the nearest of those.
pub fn loneliest(
  bot bot: Bot,
  creatures creatures: List(Int),
  stand_metres stand_metres: Float,
) -> Result(#(Int, Point), Nil) {
  use hostiles <- result.try(hostile_units(bot))
  fight_plan.loneliest(
    wanted: wanted_in_sight(units: bot.units, from: bot.at, creatures:)
      |> list.filter(fn(held) {
        option.is_none(unit_stop(bot:, unit_id: held.0))
      }),
    hostiles:,
    stand_metres:,
    ring_metres: bot.env.rows.aggro_range_metres,
    from: bot.at,
  )
}

/// Finds the nearest unit of one of the creatures (`find`, from the stored spawns) and walks
/// to it: the bot and the unit's id. With `present` the bot walks to where the unit stands
/// now, along the path it runs, since a use or a press of a unit that walks misses at the
/// place it was told; else to that place.
pub fn approach_one_of(
  bot bot: Bot,
  creatures creatures: List(Int),
  present present: Bool,
) -> Result(#(Bot, Int), Halt) {
  use #(bot, unit_id, seen_at) <- result.try(find(bot, creatures, StoredSpawn))
  let at = case present {
    True -> moving.place_now(bot:, unit_id:, seen_at:)
    False -> seen_at
  }
  use bot <- result.map(moving.approach(bot:, at:))
  #(bot, unit_id)
}
