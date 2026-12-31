//// Where each creature of a place stands and how much its place is worth.
////
//// The first line that fits a stand decides:
////
//// 1. it names no Normal creature: left out;
//// 2. its phase waits for a goal that is not run: left out;
//// 3. it is a guess that claims no prop, its name was seen but nowhere within
////    `near` units of it, and no stand of that name that is written where the
////    file has it is near a sighting: it moves to the free sighting with the most
////    others near it;
//// 4. it claims no prop, its height is not to be kept, and the client has no floor
////    within `floor_within` of its height: left out;
//// 5. it is derived and a WorldLocation2 row or its claimed prop is there: `client`;
//// 6. it is a guess: `bezgelor_guess`;
//// 7. any other: `bezgelor`.
////
//// The stands that keep their place are graded first, then those that move in the
//// file's order. A sighting is free when no stand of its name is near it and the
//// client has a floor there.

import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import gleam_community/maths
import tools/import_place/facts.{type Creature, type Facts, type Sighting}
import tools/import_place/place_file.{type Point, type Stand, Point}
import tools/jabbithole_location
import tools/retail_zone_match

/// The `source` of a stored spawn.
pub type Source {
  Client
  Bezgelor
  BezgelorGuess
  RetailRecord(sighting: Sighting)
}

/// The word a source is stored and reported by.
pub fn source_name(source source: Source) -> String {
  case source {
    Client -> "client"
    Bezgelor -> "bezgelor"
    BezgelorGuess -> "bezgelor_guess"
    RetailRecord(_) -> "retail_record"
  }
}

/// A stand that is written. `rotation` is `rotation_x` in radians.
pub type Placed {
  Placed(
    stand: Stand,
    creature: Creature,
    source: Source,
    at: Point,
    rotation: Float,
    facing_guess: Bool,
    area_id: Int,
    /// How far the nearest sighting of its name is from where the file has it.
    seen_off: Option(Float),
  )
}

pub type Reason {
  NoNormalCreature
  WaitsFor(objective_id: Int)
  NoFloor(nearest: Option(Float))
}

pub type LeftOut {
  LeftOut(stand: Stand, reason: Reason)
}

pub type Graded {
  Graded(placed: List(Placed), left_out: List(LeftOut))
}

/// How near on the ground, in world units, a sighting is of a stand
/// (`priv/migrations/0126`).
const near = 20.0

/// How far a stand's height may be from the client's floor under it
/// (`priv/migrations/0126`).
const floor_within = 2.0

/// How near a WorldLocation2 row or a claimed prop must be to a stand to be its
/// place, on the ground and in height: this project's own guess.
const there_on_ground = 0.6

const there_in_height = 2.5

/// A stand that names a creature and waits for nothing.
type Standing {
  Standing(stand: Stand, creature: Creature, name: String)
}

/// Whether the stand may move: a guess with no prop whose name was seen, but not
/// near it.
fn movable(one: Standing, facts: Facts) -> Bool {
  let seen = facts.sightings(one.name)
  one.stand.mark == place_file.Guess
  && one.stand.prop == 0
  && seen != []
  && !list.any(seen, is_near(_, one.stand.at))
}

/// The places on the ground `stands` asks the floors of: each stand's own, and
/// each sighting a stand may move to.
pub fn floor_places(
  stands stands: List(Stand),
  facts facts: Facts,
) -> List(#(Float, Float)) {
  list.flat_map(stands, fn(stand) {
    let creature =
      option.to_result(stand.creature_id, Nil)
      |> result.try(dict.get(facts.creatures, _))
    let seen = case creature {
      Ok(creature) -> {
        let one = Standing(stand:, creature:, name: key(creature.name))
        case movable(one, facts) {
          True -> facts.sightings(one.name)
          False -> []
        }
      }
      Error(Nil) -> []
    }
    [
      #(stand.at.x, stand.at.z),
      ..list.map(seen, fn(sighting) { #(sighting.x, sighting.z) })
    ]
  })
  |> list.unique
}

/// Each stand graded or left out. `waiting` are the phases that wait for a goal
/// that is not run. `Error` is a Creature2 the client has no row of.
pub fn stands(
  stands stands: List(Stand),
  waiting waiting: Dict(Int, Int),
  facts facts: Facts,
) -> Result(Graded, Int) {
  use read <- result.try(
    list.try_map(stands, fn(stand) {
      case stand.creature_id, dict.get(waiting, stand.phase) {
        None, _ -> Ok(Error(LeftOut(stand, NoNormalCreature)))
        Some(_), Ok(goal) -> Ok(Error(LeftOut(stand, WaitsFor(goal))))
        Some(id), Error(Nil) ->
          case dict.get(facts.creatures, id) {
            Ok(creature) ->
              Ok(Ok(Standing(stand:, creature:, name: key(creature.name))))
            Error(Nil) -> Error(id)
          }
      }
    }),
  )
  let standing = result.values(read)
  let graded = fn(one: Standing) { #(one.stand, keep(one, facts)) }
  let #(movable, fixed) = list.partition(standing, movable(_, facts))
  let stayers = list.map(fixed, graded)
  // A name that one of its stands which is written already holds where it was
  // seen moves none of the others.
  let held =
    list.filter_map(stayers, fn(stayer) {
      case stayer.1 {
        Ok(placed) -> {
          let name = key(placed.creature.name)
          case list.any(facts.sightings(name), is_near(_, placed.stand.at)) {
            True -> Ok(name)
            False -> Error(Nil)
          }
        }
        Error(_) -> Error(Nil)
      }
    })
    |> set.from_list
  let #(staying, movers) =
    list.partition(movable, fn(one) { set.contains(held, one.name) })
  let kept = list.append(stayers, list.map(staying, graded))
  let settled =
    list.fold(movers, dict.from_list(kept), fn(settled, one) {
      let taken =
        dict.values(settled)
        |> list.filter_map(result.replace_error(_, Nil))
        |> list.filter(fn(placed) { key(placed.creature.name) == one.name })
      dict.insert(settled, one.stand, move(one, taken:, stands:, facts:))
    })
  let outcomes =
    list.map(read, fn(one) {
      case one {
        Error(left) -> Error(left)
        Ok(standing) ->
          dict.get(settled, standing.stand)
          |> result.lazy_unwrap(fn() { keep(standing, facts) })
      }
    })
  let #(placed, left_out) = result.partition(outcomes)
  Ok(Graded(placed: list.reverse(placed), left_out: list.reverse(left_out)))
}

/// What becomes of a stand with no floor within `floor_within` of its height.
pub type OffFloor {
  LeaveOut
  /// A stand over a floor keeps its height: it flies or stands on what the scan
  /// does not see.
  KeepOverFloor
}

/// The height a stand at `at` takes over the `floors` the client has there: the
/// nearest one within `floor_within`, or its own as `off_floor` says. An error holds
/// the nearest floor, none where there is none.
pub fn floor_height(
  at at: Float,
  floors floors: List(Float),
  off_floor off_floor: OffFloor,
) -> Result(Float, Option(Float)) {
  case nearest_to(floors, [at]) {
    None -> Error(None)
    Some(floor) ->
      case float.absolute_value(floor -. at) <=. floor_within, off_floor {
        True, _ -> Ok(floor)
        False, KeepOverFloor ->
          case list.any(floors, fn(floor) { floor <. at }) {
            True -> Ok(at)
            False -> Error(Some(floor))
          }
        False, LeaveOut -> Error(Some(floor))
      }
  }
}

/// A stand graded where the file has it.
fn keep(one: Standing, facts: Facts) -> Result(Placed, LeftOut) {
  let Standing(stand:, creature:, ..) = one
  let own_height = stand.prop > 0 || stand.keep_height
  let height = case own_height {
    True -> Ok(stand.at.y)
    False ->
      floor_height(
        at: stand.at.y,
        floors: facts.floors(stand.at.x, stand.at.z),
        off_floor: LeaveOut,
      )
  }
  case height {
    Error(nearest) -> Error(LeftOut(stand, NoFloor(nearest)))
    Ok(y) -> {
      let at = Point(..stand.at, y:)
      let there =
        stand.prop > 0
        || list.any(dict.values(facts.locations), fn(location) {
          location.world_id == facts.world_id && is_there(location.at, stand.at)
        })
      let source = case stand.mark {
        place_file.Guess -> BezgelorGuess
        place_file.Derived ->
          case there {
            True -> Client
            False -> Bezgelor
          }
        place_file.Reference -> Bezgelor
      }
      Ok(Placed(
        stand:,
        creature:,
        source:,
        at:,
        rotation: maths.degrees_to_radians(stand.yaw),
        facing_guess: False,
        area_id: area(at:, facts:),
        seen_off: seen_off(one, facts),
      ))
    }
  }
}

/// A stand moved to a free sighting of its name, or graded where the file has it
/// when none is free.
fn move(
  one: Standing,
  taken taken: List(Placed),
  stands stands: List(Stand),
  facts facts: Facts,
) -> Result(Placed, LeftOut) {
  // Each free sighting with the floors the client has there.
  let free =
    facts.sightings(one.name)
    |> list.filter_map(fn(sighting) {
      let held = list.any(taken, fn(placed) { is_near(sighting, placed.at) })
      case held, facts.floors(sighting.x, sighting.z) {
        False, [floor, ..others] -> Ok(#(sighting, floor, others))
        _, _ -> Error(Nil)
      }
    })
  let company = fn(sighting: Sighting) {
    list.count(free, fn(other) {
      is_near(other.0, Point(sighting.x, 0.0, sighting.z))
    })
  }
  let away = fn(sighting: Sighting) {
    ground(one.stand.at, sighting.x, sighting.z)
  }
  let best =
    list.sort(free, fn(first, second) {
      int.compare(company(second.0), company(first.0))
      |> order.break_tie(float.compare(away(first.0), away(second.0)))
    })
    |> list.first
  case best {
    Error(Nil) -> keep(one, facts)
    Ok(#(sighting, floor, others)) -> {
      let beside =
        list.filter_map(stands, fn(stand) {
          case is_near(sighting, stand.at) {
            True -> Ok(stand.at.y)
            False -> Error(Nil)
          }
        })
      let heights = case beside {
        [] -> [one.stand.at.y]
        _ -> beside
      }
      let height =
        nearest_to([floor, ..others], heights) |> option.unwrap(floor)
      let at = Point(sighting.x, height, sighting.z)
      Ok(Placed(
        stand: one.stand,
        creature: one.creature,
        source: RetailRecord(sighting),
        at:,
        rotation: 0.0,
        facing_guess: True,
        area_id: area(at:, facts:),
        seen_off: seen_off(one, facts),
      ))
    }
  }
}

fn seen_off(one: Standing, facts: Facts) -> Option(Float) {
  facts.sightings(one.name)
  |> list.map(fn(sighting) { ground(one.stand.at, sighting.x, sighting.z) })
  |> list.sort(float.compare)
  |> list.first
  |> option.from_result
}

/// The floor nearest in height to any of `heights`.
fn nearest_to(floors: List(Float), heights: List(Float)) -> Option(Float) {
  let off = fn(floor) {
    list.fold(heights, 1.0e9, fn(least, height) {
      float.min(least, float.absolute_value(floor -. height))
    })
  }
  list.sort(floors, fn(first, second) { float.compare(off(first), off(second)) })
  |> list.first
  |> option.from_result
}

/// The distance on the ground from a point to (x, z).
pub fn ground(at: Point, x: Float, z: Float) -> Float {
  let east = at.x -. x
  let south = at.z -. z
  float.square_root(east *. east +. south *. south) |> result.unwrap(0.0)
}

/// Whether a WorldLocation2 row or a prop at `one` is the place of a stand at
/// `other`.
pub fn is_there(one: Point, other: Point) -> Bool {
  ground(one, other.x, other.z) <=. there_on_ground
  && float.absolute_value(one.y -. other.y) <=. there_in_height
}

fn is_near(sighting: Sighting, at: Point) -> Bool {
  ground(at, sighting.x, sighting.z) <=. near
}

/// The area of the nearest WorldLocation2 row of the place's world.
pub fn area(at at: Point, facts facts: Facts) -> Int {
  facts.nearest_location(facts, facts.world_id, at)
  |> result.map(fn(location) { location.area_id })
  |> result.unwrap(0)
}

/// The plain lower-case name a creature and a page are matched by.
pub fn key(name name: String) -> String {
  retail_zone_match.plain_name(name) |> string.lowercase
}

/// The form a map's name is matched in.
pub fn map_key(name name: String) -> String {
  string.lowercase(string.trim(name))
}

/// The places of the pages' locations on the maps of one world, by name.
pub fn sightings_by_name(
  pages pages: List(jabbithole_location.Page),
  maps maps: Set(String),
) -> Dict(String, List(Sighting)) {
  let maps = set.map(maps, map_key)
  list.fold(pages, dict.new(), fn(found, page) {
    // A page names few maps at many places, so each map's name is made plain once.
    let ours =
      list.map(page.locations, fn(location) { location.map })
      |> list.unique
      |> list.filter(fn(map) { set.contains(maps, map_key(map)) })
    let here =
      list.filter_map(page.locations, fn(location) {
        case list.contains(ours, location.map) {
          True ->
            Ok(facts.Sighting(
              x: location.x,
              z: location.z,
              page_url: page.url,
              captured: page.captured,
            ))
          False -> Error(Nil)
        }
      })
    // A page's name is made plain once and its places joined at once: the record has
    // pages enough that doing either for each place takes minutes.
    case here {
      [] -> found
      _ ->
        dict.upsert(found, key(page.name), fn(before) {
          list.append(option.unwrap(before, []), here)
        })
    }
  })
}
