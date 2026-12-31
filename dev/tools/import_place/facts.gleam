//// What the client, its floors, the retail sightings and the server's own checks say
//// about the rows of one place: everything the pure parts of `tools/import_place` ask.

import genesis_prime/shared/creature/boss_ability
import gleam/dict.{type Dict}
import gleam/float
import gleam/list
import gleam/option.{type Option}
import tools/import_place/place_file.{type Point}

/// A Creature2 row. `activates` is whether it has an activate spell.
pub type Creature {
  Creature(
    id: Int,
    name: String,
    display_info_id: Int,
    outfit_info_id: Int,
    faction_id: Int,
    entity_type: Int,
    activates: Bool,
  )
}

/// A WorldLocation2 row.
pub type Location {
  Location(id: Int, world_id: Int, at: Point, radius: Float, area_id: Int)
}

/// A PublicEventObjective row. `group` are the creatures of the TargetGroup its
/// objectId names.
pub type Objective {
  Objective(
    id: Int,
    type_number: Int,
    count: Int,
    failure_time_ms: Int,
    medal_points: Int,
    group: List(Int),
    /// Its `worldLocation2Id`, 0 for none.
    location_id: Int,
  )
}

/// A MatchingGameMap row with its match type.
pub type FinderMap {
  FinderMap(id: Int, world_id: Int, match_type: Int)
}

/// Where retail saw a creature of a name, with the page that says so.
pub type Sighting {
  Sighting(x: Float, z: Float, page_url: String, captured: String)
}

pub type Facts {
  Facts(
    creatures: Dict(Int, Creature),
    locations: Dict(Int, Location),
    /// The place's World.
    world_id: Int,
    /// The rows of the place's event.
    objectives: List(Objective),
    finder_maps: Dict(Int, FinderMap),
    /// The client's floor heights at x and z.
    floors: fn(Float, Float) -> List(Float),
    /// The model of the prop with this ActivePropId that stands at the point.
    prop_at: fn(Int, Point) -> Option(String),
    /// The world and place of each stored spawn of a creature.
    stands_at: fn(Int) -> List(#(Int, Point)),
    /// The sightings of a plain name on the maps of the place's world.
    sightings: fn(String) -> List(Sighting),
    /// The player factions that cannot attack a unit of the faction.
    cannot_attack: fn(Int) -> List(Int),
    /// The rows the server's load refuses, each with its sentence.
    spell_refusals: fn(List(boss_ability.Row)) ->
      List(#(boss_ability.Row, String)),
  )
}

/// The WorldLocation2 row of the world nearest to the point, of the facts' rows.
pub fn nearest_location(
  facts facts: Facts,
  world_id world_id: Int,
  at at: Point,
) -> Result(Location, Nil) {
  nearest(locations: facts.locations, world_id:, at:)
}

/// The WorldLocation2 row of the world nearest to the point, of these rows.
pub fn nearest(
  locations locations: Dict(Int, Location),
  world_id world_id: Int,
  at at: Point,
) -> Result(Location, Nil) {
  let away = fn(location: Location) {
    let east = location.at.x -. at.x
    let up = location.at.y -. at.y
    let south = location.at.z -. at.z
    east *. east +. up *. up +. south *. south
  }
  dict.values(locations)
  |> list.filter(fn(location) { location.world_id == world_id })
  |> list.sort(fn(first, second) { float.compare(away(first), away(second)) })
  |> list.first
}
