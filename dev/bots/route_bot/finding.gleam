//// How the quest bot finds a unit of a creature, and walks to where one stands.

import bots/fight_bot
import bots/fight_plan
import bots/route_bot/bot_state.{
  type Bot, type Halt, type Point, type Units, Bot, Stopped, Units,
}
import bots/route_bot/hearing
import bots/route_bot/moving
import bots/route_bot/stops.{
  type Stop, NoUnitStands, TooDear, UnitsStayedFighting,
}
import bots/route_bot/waiting
import bots/silence
import bots/socket_failure
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, QuestObjectiveId, WorldLocation2Id,
}
import genesis_prime/data/table/quest_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/combatant
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/creature/creature_route
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/sight
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/pair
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

/// `first`, or, when it found no unit standing or every one too dear, `waits` holds and the
/// bot's unit is alive, what `again` gives a respawn's wait later.
pub fn after_a_respawn(
  first: Result(found, Halt),
  waits waits: fn(Bot) -> Bool,
  again again: fn(Bot) -> Result(found, Halt),
) -> Result(found, Halt) {
  case first {
    Error(Stopped(bot: empty, stop: NoUnitStands(creature_ids:)))
    | Error(Stopped(bot: empty, stop: TooDear(creature_ids:))) -> {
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
  case nearest_payable(bot, creatures) {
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
  let #(hidden, restored) = hiding(bot, units: passed, places: [])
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

/// The bot that looks past these units and these places, and what gives it them back.
pub fn hiding(
  bot: Bot,
  units units: Set(Int),
  places places: List(Point),
) -> #(Bot, fn(Bot) -> Bot) {
  let Units(spent:, done:, ..) = bot.units
  let with = fn(bot: Bot, spent, done) {
    Bot(..bot, units: Units(..bot.units, spent:, done:))
  }
  #(with(bot, set.union(spent, units), list.append(places, done)), with(
    _,
    spent,
    done,
  ))
}

/// The place `metres` from the unit with the fewest living hostile units inside the aggro
/// ring of it, the first of `directions` among equals.
pub fn quiet_place(
  bot bot: Bot,
  unit unit: Point,
  metres metres: Float,
) -> Point {
  let hostiles = hostile_units(bot) |> result.unwrap([])
  fight_plan.emptiest(
    places: fight_plan.around(unit:, metres:),
    units: list.map(hostiles, pair.second),
    ring_metres: bot.env.rows.aggro_range_metres,
  )
  |> result.unwrap(fight_plan.stand_place(unit:, stand_metres: metres))
}

/// The living units hostile to the bot's own, with where each stands; none while the bot
/// holds no faction of its own.
pub fn hostile_units(bot: Bot) -> Result(List(#(Int, Point)), Nil) {
  use own <- result.map(dict.get(bot.units.factions, bot.own))
  let levels = faction_level.of(tables: bot.env.sources.tables)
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

/// The same on a route, which passes over the stands it cannot pay for: a guess.
const route_places_tried = 24

/// A stand with more than this many other spawns within `crowd_metres` is tried after those
/// with fewer: guesses.
const crowd_most = 2

const crowd_metres = 10.0

/// How far short of a stand the bot stops to look at what stands there: a guess.
const short_of_a_stand_metres = 25.0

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
  case nearest_payable(bot, creatures) {
    Ok(#(unit_id, at)) -> Ok(#(bot, unit_id, at))
    Error(Nil) -> {
      let places =
        places_of(bot, creatures)
        |> list.filter(fn(place) { !counted_at(units: bot.units, point: place) })
        |> ordered(bot, _)
      walk_to_places(bot, creatures:, places:, or_stop:)
    }
  }
}

/// The places of the creatures' stored spawns.
fn places_of(bot: Bot, creatures: List(Int)) -> List(Point) {
  list.flat_map(creatures, fn(creature) {
    dict.get(bot.env.places, creature) |> result.unwrap(or: [])
  })
}

/// The places to go to, nearest first, as many as are tried. A route takes those in the
/// circles of the goal in hand before the others, and of each the ones with few spawns about
/// before the crowded ones.
fn ordered(bot: Bot, places: List(Point)) -> List(Point) {
  let nearer = fn(left, right) {
    float.compare(
      moving.squared_distance(left, bot.at),
      moving.squared_distance(right, bot.at),
    )
  }
  case bot.going {
    None -> list.sort(places, nearer) |> list.take(places_tried)
    Some(_) -> {
      let circles = goal_circles(bot)
      let spawns = list.flatten(dict.values(bot.env.places))
      // The place is among the spawns itself.
      let roomy = fn(place) {
        list.count(spawns, fn(other) {
          creature_route.distance(place, other) <=. crowd_metres
        })
        <= crowd_most + 1
      }
      let #(inside, outside) = list.partition(places, in_circle(circles, _))
      list.flat_map([inside, outside], fn(group) {
        let #(open, crowded) = list.partition(group, roomy)
        list.append(list.sort(open, nearer), list.sort(crowded, nearer))
      })
      |> list.take(route_places_tried)
    }
  }
}

/// The circles the client marks the goal in hand with (`quest_row.marker_ids`), each its
/// centre on the ground and its radius, none for a step that names no slot.
fn goal_circles(bot: Bot) -> List(#(Float, Float, Float)) {
  let tables = bot.env.sources.tables
  let found = {
    use #(quest_id, slot) <- result.try(option.to_result(bot.working, Nil))
    use slot <- result.try(option.to_result(slot, Nil))
    use quest <- result.try(
      quest_row.quest_of(tables:, id: quest_id) |> result.replace_error(Nil),
    )
    use objective <- result.try(list.first(list.drop(quest.objectives, slot)))
    use row <- result.map(
      quest_objective.get(tables:, id: QuestObjectiveId(objective.objective_id))
      |> result.replace_error(Nil),
    )
    list.filter_map(quest_row.marker_ids(objective: row), fn(marker_id) {
      world_location2.get(tables:, id: WorldLocation2Id(marker_id))
      |> result.map(fn(at) { #(at.position0, at.position2, at.radius) })
    })
  }
  result.unwrap(found, [])
}

fn in_circle(circles: List(#(Float, Float, Float)), place: Point) -> Bool {
  list.any(circles, fn(circle) {
    let x = place.0 -. circle.0
    let z = place.2 -. circle.1
    x *. x +. z *. z <=. circle.2 *. circle.2
  })
}

/// Where the bot goes first for a place: on a route short of it, on the side with the fewest
/// spawns and hostile units, the nearest to the bot of those.
fn looked_from(bot: Bot, place: Point) -> Point {
  case bot.going {
    None -> place
    Some(_) -> {
      let hostiles = hostile_units(bot) |> result.unwrap([])
      fight_plan.around(unit: place, metres: short_of_a_stand_metres)
      |> list.sort(fn(left, right) {
        float.compare(
          moving.squared_distance(left, bot.at),
          moving.squared_distance(right, bot.at),
        )
      })
      |> fight_plan.emptiest(
        units: list.append(
          list.flatten(dict.values(bot.env.places)),
          list.map(hostiles, pair.second),
        ),
        ring_metres: bot.env.rows.aggro_range_metres,
      )
      |> result.unwrap(place)
    }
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
    [] -> {
      // A unit that stands and was not taken is one the bot cannot pay to walk up to.
      let stop = case nearest(units: bot.units, from: bot.at, creatures:) {
        Ok(_) -> TooDear(creature_ids: creatures)
        Error(Nil) -> NoUnitStands(creature_ids: creatures)
      }
      Error(Stopped(bot:, stop:))
    }
    [place, ..rest] -> {
      use bot <- result.try(moving.move(bot, to: looked_from(bot, place)))
      let stands = fn(bot: Bot) { nearest_payable(bot, creatures) }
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
  wanted_in_sight(units:, from:, creatures:) |> closest(from)
}

/// The nearest to the bot of the creatures' units in sight that it can walk up to: on a
/// route, none beside what it cannot pay for.
fn nearest_payable(
  bot: Bot,
  creatures: List(Int),
) -> Result(#(Int, Point), Nil) {
  let wanted = wanted_in_sight(units: bot.units, from: bot.at, creatures:)
  use <- bool.guard(when: list.is_empty(wanted), return: Error(Nil))
  case bot.going {
    None -> wanted
    Some(_) -> {
      let hostiles = hostiles_of(bot)
      let ring = bot.env.rows.aggro_range_metres
      list.filter(wanted, fn(held) {
        // A foe is judged by the price of its fight (`safest`).
        use <- bool.guard(
          when: list.any(hostiles, fn(one) { one.unit_id == held.0 }),
          return: True,
        )
        let about =
          list.filter(hostiles, fn(one) {
            creature_route.distance(held.1, one.at) <=. ring
          })
        about == []
        || fight_plan.pays(
          price: fight_plan.price_of(units: about, exchange: exchange(bot)),
          most_health: bot.max_health,
        )
      })
    }
  }
  |> closest(bot.at)
}

fn closest(
  held: List(#(Int, Point)),
  from: Point,
) -> Result(#(Int, Point), Nil) {
  list.sort(held, fn(left, right) {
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
    wanted: fought_alone(bot, creatures),
    hostiles:,
    stand_metres:,
    ring_metres: bot.env.rows.aggro_range_metres,
    from: bot.at,
  )
}

/// The creatures' units in sight that one player can fight.
fn fought_alone(bot: Bot, creatures: List(Int)) -> List(#(Int, Point)) {
  wanted_in_sight(units: bot.units, from: bot.at, creatures:)
  |> list.filter(fn(held) { option.is_none(unit_stop(bot:, unit_id: held.0)) })
}

/// The unit as a fight brings it: its body by its display's hit radius, and the health last
/// told of it.
fn hostile_of(bot: Bot, held: #(Int, Point)) -> fight_plan.Hostile {
  let radius =
    dict.get(bot.units.displays, held.0)
    |> result.map(fn(display_info_id) {
      hit_radius.of_display(tables: bot.env.sources.tables, display_info_id:)
    })
    |> result.unwrap(0.0)
  fight_plan.Hostile(
    unit_id: held.0,
    at: held.1,
    hit_radius: radius,
    health: option.from_result(dict.get(bot.foes.health, held.0)),
    weight: experience_weight(bot, held.0),
  )
}

/// The Creature2Difficulty weight the unit's kill experience multiplies by, 0 for one whose
/// rows hold none.
fn experience_weight(bot: Bot, unit_id: Int) -> Float {
  dict.get(bot.units.creatures, unit_id)
  |> result.try(fight_plan.creature_rows(
    tables: bot.env.sources.tables,
    creature: _,
  ))
  |> result.map(fn(rows) { { rows.1 }.cluster_contribution_value_difficulty })
  |> result.unwrap(0.0)
}

/// The hostile units a fight may bring.
fn hostiles_of(bot: Bot) -> List(fight_plan.Hostile) {
  hostile_units(bot)
  |> result.unwrap([])
  |> list.filter(fn(held) { may_notice(bot, held.0) })
  |> list.map(hostile_of(bot, _))
}

/// Whether the unit may notice the bot. A creature the client refuses as a target or draws as
/// a lying body is left out, though the server fights with a lying body that a kill objective
/// names. A quest giver or receiver with no attack row fights no one and is still counted: the
/// bot is not told the attack rows.
fn may_notice(bot: Bot, unit_id: Int) -> Bool {
  case dict.get(bot.units.creatures, unit_id) {
    Ok(creature_id) ->
      case
        creature2.get(
          tables: bot.env.sources.tables,
          id: Creature2Id(creature_id),
        )
      {
        Ok(creature) ->
          !combatant.refused_as_target(creature:)
          && !combatant.drawn_dead(creature:)
        Error(_) -> True
      }
    Error(Nil) -> True
  }
}

fn exchange(bot: Bot) -> fight_plan.Exchange {
  fight_plan.Exchange(dealt: bot.foes.dealt, taken: bot.foes.taken)
}

/// The fight of a route among the creatures' units in sight (`fight_plan.safest`), of those
/// the bot has not passed over.
pub fn safest(
  bot bot: Bot,
  creatures creatures: List(Int),
  press press: fight_plan.Press,
  slaying slaying: fight_plan.Slaying,
) -> fight_plan.Choice {
  fight_plan.safest(
    prey: fought_alone(bot, creatures)
      |> list.filter(fn(held) { !dict.has_key(bot.passed_over, held.0) })
      |> list.map(hostile_of(bot, _)),
    hostiles: hostiles_of(bot),
    press:,
    ring_metres: bot.env.rows.aggro_range_metres,
    exchange: exchange(bot),
    most_health: bot.max_health,
    from: bot.at,
    slaying:,
  )
}

/// Where the bot stands to fight the unit at `at`: on a route the side whose fight costs
/// least, paid or not.
pub fn side_of(
  bot bot: Bot,
  unit_id unit_id: Int,
  at at: Point,
  press press: fight_plan.Press,
) -> Point {
  case bot.going {
    None -> fight_plan.stand_place(unit: at, stand_metres: press.stand_metres)
    Some(_) ->
      fight_plan.cheapest(
        prey: hostile_of(bot, #(unit_id, at)),
        hostiles: hostiles_of(bot),
        press:,
        ring_metres: bot.env.rows.aggro_range_metres,
        exchange: exchange(bot),
        from: bot.at,
      ).0
  }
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

/// The walk to a person who gives or takes a quest, and the person's unit. A route that found
/// no stand it can pay for walks to the nearest as its last try, since a talk is no fight.
pub fn approach_a_person(
  bot bot: Bot,
  creatures creatures: List(Int),
) -> Result(#(Bot, Int), Halt) {
  case approach_one_of(bot:, creatures:, present: False), bot.going {
    Error(Stopped(bot: refused, stop: TooDear(..))), Some(_)
    | Error(Stopped(bot: refused, stop: NoUnitStands(..))), Some(_)
    -> last_try(refused, creatures:, from: bot.at)
    found, _ -> found
  }
}

/// The walk to the unit of one of the creatures in sight, or else at the stored place nearest
/// to `from`, whatever stands beside it.
fn last_try(
  bot: Bot,
  creatures creatures: List(Int),
  from from: Point,
) -> Result(#(Bot, Int), Halt) {
  let stands = fn(bot: Bot) {
    nearest(units: bot.units, from: bot.at, creatures:)
  }
  let nearest_place =
    places_of(bot, creatures)
    |> list.map(pair.new(0, _))
    |> closest(from)
  use bot <- result.try(case stands(bot), nearest_place {
    Error(Nil), Ok(#(_, place)) -> {
      use bot <- result.map(moving.move(bot, to: place))
      case
        waiting.waited_out_since(
          bot:,
          since: silence.clock(silence: bot.env.silence),
          found: fn(read) { result.is_ok(stands(read)) },
        )
      {
        Ok(bot) -> bot
        Error(unfound) -> unfound.state
      }
    }
    _, _ -> Ok(bot)
  })
  case stands(bot) {
    Ok(#(unit_id, at)) ->
      moving.approach(bot:, at:) |> result.map(pair.new(_, unit_id))
    Error(Nil) ->
      Error(Stopped(bot:, stop: NoUnitStands(creature_ids: creatures)))
  }
}
