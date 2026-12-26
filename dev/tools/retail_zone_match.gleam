//// Which spawned creatures a page of the retail record is about: the rule of the drop and
//// vendor imports (`tools/retail_creature_drops`, `tools/retail_creature_vendor`), pure. It
//// also holds the client's places and the reading of a name text, which the retail-record
//// import (`tools/retail_creature_spell`) reads by its own match.
////
//// - **Name and zone match a page to a creature,** the server's choice: no client table
////   links a creature to a page. A Jabbithole zone is a MapZone id; the client's
////   MapZoneWorldJoin gives it its worlds and its MapZone a WorldZone (0: none) that is a
////   spawn's area or one of its parents (WorldZone.parentZoneId). A MapZone with no WorldZone
////   (Kel Voreth's, 21) holds every spawn of a world that no other MapZone joins; in a world
////   that several join it holds none. There is no other fallback to a world alone.

import genesis_prime/data/table/loader/store
import genesis_prime/data/table/map_zone
import genesis_prime/data/table/map_zone_world_join
import genesis_prime/data/table/world_zone
import gleam/bool
import gleam/dict.{type Dict}
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/map_zone_worlds

/// The client's places: the worlds of a MapZone, the WorldZone of a MapZone and the parent
/// of a WorldZone.
pub type Geography {
  Geography(
    zone_worlds: Dict(Int, Set(Int)),
    zone_world_zone: Dict(Int, Int),
    parents: Dict(Int, Int),
  )
}

/// A geography from its three relations.
pub fn geography(
  zone_worlds zone_worlds: List(#(Int, Int)),
  zone_world_zone zone_world_zone: List(#(Int, Int)),
  parents parents: List(#(Int, Int)),
) -> Geography {
  Geography(
    zone_worlds: map_zone_worlds.by_map_zone(joins: zone_worlds),
    zone_world_zone: dict.from_list(zone_world_zone),
    parents: dict.from_list(parents),
  )
}

/// The geography of the client's MapZoneWorldJoin, MapZone and WorldZone tables.
pub fn from_tables(tables tables: store.Tables) -> Geography {
  geography(
    zone_worlds: list.map(map_zone_world_join.all(tables), fn(row) {
      #(row.map_zone_id, row.world_id)
    }),
    zone_world_zone: list.map(map_zone.all(tables), fn(row) {
      #(row.id, row.world_zone_id)
    }),
    parents: list.map(world_zone.all(tables), fn(row) {
      #(row.id, row.parent_zone_id)
    }),
  )
}

/// The text of a creature's name as the client shows it: the plural mark `{p:..}` is the
/// text for a stack of the thing, which a creature's name does not use.
pub fn without_plural_marks(text text: String) -> String {
  case string.split_once(text, "{p:") {
    Error(Nil) -> text
    Ok(#(before, rest)) ->
      case string.split_once(rest, "}") {
        Error(Nil) -> text
        Ok(#(_, after)) -> without_plural_marks(text: before <> after)
      }
  }
}

/// The name a creature's text gives: the plural marks `{p:..}`, a ` <title>` suffix and the
/// spaces around the text are not part of it (eight creature names end in a space).
pub fn plain_name(text text: String) -> String {
  let name = without_plural_marks(text:) |> string.trim
  case string.ends_with(name, ">") {
    False -> name
    True ->
      case string.split_once(name, " <") {
        Ok(#(before, _)) -> before
        Error(Nil) -> name
      }
  }
}

/// Whether the MapZone joins the world and its WorldZone is the area or one of its parents; a
/// MapZone with no WorldZone (0) must be the one MapZone of that world.
pub fn holds(
  geography geography: Geography,
  map_zone map_zone: Int,
  world_id world_id: Int,
  area_id area_id: Int,
) -> Bool {
  let zones_of_world =
    dict.filter(geography.zone_worlds, fn(_, worlds) {
      set.contains(worlds, world_id)
    })
  let in_world = dict.has_key(zones_of_world, map_zone)
  case in_world, dict.get(geography.zone_world_zone, map_zone) {
    True, Ok(0) -> dict.size(zones_of_world) == 1
    True, Ok(world_zone) ->
      set.contains(
        inside(
          parents: geography.parents,
          area: area_id,
          areas: set.new(),
          steps: 32,
        ),
        world_zone,
      )
    _, _ -> False
  }
}

/// Every WorldZone an area is or sits inside, added to `areas`: the area, then its parents
/// by `parents` (a WorldZone's parentZoneId), at most `steps` of them.
pub fn inside(
  parents parents: Dict(Int, Int),
  area area: Int,
  areas areas: Set(Int),
  steps steps: Int,
) -> Set(Int) {
  use <- bool.guard(
    when: area == 0 || steps == 0 || set.contains(areas, area),
    return: areas,
  )
  inside(
    parents:,
    area: result.unwrap(dict.get(parents, area), 0),
    areas: set.insert(areas, area),
    steps: steps - 1,
  )
}
