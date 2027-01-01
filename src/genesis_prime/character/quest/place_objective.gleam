//// Where a quest objective is done by the player's position: the arrival test of the
//// client's place check, the marker of a type 22 objective, and the unit a place of a
//// place-counted checklist counts.
////
//// - A type 22 objective's marker is the WorldLocation2 rows its
////   worldLocationsIdIndicator00 to 03 name, any one of them (`QuestObjective.type.22`).
////   The client sends nothing for it and the server tells the objective's progress
////   (`opcode.0x361`), so the position decides here. The place_goal_marker table adds
////   places to a goal (genesis_prime/character/quest/place_goal_marker), and
////   `places_of` is the one answer to where a goal counts by position.
//// - A stored place with a reach counts within that distance of its point, to the side
////   and above and below, in place of the row's own circle; the reach is the server's
////   choice (QuestObjective 15041 at WorldLocation2 33909).
//// - A place-counted objective (`place_count`) counts the unit that stands in a place the
////   player reached (`QuestObjective.21294.places`). A type 10 one (the Flank Points of
////   quests 7664 and 8054, whose circles are mostly 1 m) is reached from farther: within
////   `past_hit_radius` of the unit's hit radius, or within the circle if that is larger.
////
//// Rules over the client's tables and the units the player is shown; the tests are
//// `objective_place_test` and `place_objective_test`.

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  type TargetGroupId, Faction2Id, QuestObjectiveId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/table/world_location2.{type WorldLocation2}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/quest/place_count
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/unit_standing
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// Whether the place the player stands at is at the WorldLocation2 row.
///
/// The client's test `IsPlayerAtWorldLocation` (`0x140485fa0`): a place is reached when
/// the height is within the row's maxVerticalDistance of the row's position1 (a limit of
/// 0 or less tests no height) and the horizontal distance, x and z, is at most the row's
/// radius. The client's test does not look at the row's world; the row names one
/// (WorldLocation2.worldId), and a place of another world is not the row's place, so
/// that is the first test here. The client computes in f32 and the server in f64, so
/// the two differ only for a position at the exact edge of the radius or the limit.
fn reached(location location: WorldLocation2, place place: Place) -> Bool {
  location.world_id == start_place.world_id(place)
  && arrival(
    location:,
    x: start_place.x(place),
    y: start_place.y(place),
    z: start_place.z(place),
  )
}

/// The client's arrival test on a point (`0x140485fa0`; `reached` says what it reads).
fn arrival(
  location location: WorldLocation2,
  x x: Float,
  y y: Float,
  z z: Float,
) -> Bool {
  let limit = location.max_vertical_distance
  case limit >. 0.0 && float.absolute_value(y -. location.position1) >. limit {
    True -> False
    False ->
      horizontal_distance_squared(location:, x:, z:)
      <=. squared(location.radius)
  }
}

fn horizontal_distance_squared(
  location location: WorldLocation2,
  x x: Float,
  z z: Float,
) -> Float {
  squared(x -. location.position0) +. squared(z -. location.position2)
}

fn squared(value: Float) -> Float {
  value *. value
}

/// The WorldLocation2 rows of the objective's marker, the rows `marker_ids` names
/// that the table holds.
pub fn markers(
  tables tables: table_store.Tables,
  objective objective: QuestObjective,
) -> List(WorldLocation2) {
  quest_row.marker_ids(objective:) |> place_count.locations(tables:)
}

/// A place stored for a goal: its WorldLocation2 row, and the reach that replaces the
/// row's circle and height limit, if the goal has one.
pub type StoredPlace {
  StoredPlace(world_location2_id: Int, reach: Option(Float))
}

/// How far above or below its point a stored place counts a goal when it has no reach and
/// its row gives no limit: a choice of this server, the height a teleporter pad has. Most
/// stored places are landings in a lab under ground, and the client, which names none of them
/// for the goal, gives no height. The cave over a lab and the surface over that are 150 or more higher.
const stored_half_height = 8.0

/// The places where the objective counts by the player's position: its markers, then the
/// places `stored` holds for it (the place_goal_marker rows, by goal), each with a limit
/// to its height (`bounded`).
pub fn places_of(
  tables tables: table_store.Tables,
  stored stored: Dict(Int, List(StoredPlace)),
  objective objective: QuestObjective,
) -> List(WorldLocation2) {
  let added = dict.get(stored, objective.id) |> result.unwrap([])
  let stored_places =
    list.flat_map(added, fn(place) {
      place_count.locations(ids: [place.world_location2_id], tables:)
      |> list.map(bounded(location: _, reach: place.reach))
    })
  list.append(markers(tables:, objective:), stored_places)
}

/// The circle and height limit a stored place counts in.
fn bounded(
  location location: WorldLocation2,
  reach reach: Option(Float),
) -> WorldLocation2 {
  case reach {
    Some(reach) ->
      world_location2.WorldLocation2(
        ..location,
        radius: reach,
        max_vertical_distance: reach,
      )
    None if location.max_vertical_distance >. 0.0 -> location
    None ->
      world_location2.WorldLocation2(
        ..location,
        max_vertical_distance: stored_half_height,
      )
  }
}

/// The objectives of type 22 with no place (`places_of`): nothing tells where they are done.
pub fn unmarked(
  tables tables: table_store.Tables,
  stored stored: Dict(Int, List(StoredPlace)),
) -> List(QuestObjective) {
  quest_objective.all(tables)
  |> list.filter(has_no_place(tables:, stored:, row: _))
}

/// Whether the objective of this QuestObjective id is one of a place (type 22) with no place
/// (`places_of`), as those of `unmarked` are.
pub fn is_unmarked(
  tables tables: table_store.Tables,
  stored stored: Dict(Int, List(StoredPlace)),
  objective_id objective_id: Int,
) -> Bool {
  case quest_objective.get(tables:, id: QuestObjectiveId(objective_id)) {
    Ok(row) -> has_no_place(tables:, stored:, row:)
    Error(Nil) -> False
  }
}

fn has_no_place(
  tables tables: table_store.Tables,
  stored stored: Dict(Int, List(StoredPlace)),
  row row: QuestObjective,
) -> Bool {
  is_place(row:) && places_of(tables:, stored:, objective: row) == []
}

/// The objectives of type 22 with a marker and a count above 1 (the unmarked ones are in
/// `unmarked`): how many visits they take is not known, so the server does not count them.
pub fn repeated(tables tables: table_store.Tables) -> List(QuestObjective) {
  quest_objective.all(tables)
  |> list.filter(fn(row) {
    is_place(row:) && row.count > 1 && markers(tables:, objective: row) != []
  })
}

/// Whether the position is at a place of the objective of this QuestObjective id
/// (`places_of`), whatever its type: any one reached counts. The caller names the
/// objectives a position decides (the type 22 ones and the place scripts of
/// `objective.script_of`).
pub fn at_marker(
  tables tables: table_store.Tables,
  stored stored: Dict(Int, List(StoredPlace)),
  objective_id objective_id: Int,
  place place: Place,
) -> Bool {
  case quest_objective.get(tables:, id: QuestObjectiveId(objective_id)) {
    Ok(row) ->
      list.any(places_of(tables:, stored:, objective: row), fn(location) {
        reached(location:, place:)
      })
    Error(Nil) -> False
  }
}

/// Whether the objective is one of a place (type 22).
fn is_place(row row: QuestObjective) -> Bool {
  objective_kind.of_row(row) == objective_kind.ReachPlace
}

/// How far past a unit's hit radius a place of a type 10 place-counted objective counts:
/// bezgelor's value, taken as a guess. Retail is only known to count such a point in the
/// quest's tank.
const past_hit_radius = 4.0

/// The checklist indexes a position counts for the place-counted objective of this
/// QuestObjective id: for each of its places the position reaches, the index of the shown
/// unit of the objective's group that stands within the place's radius horizontally (in the
/// place's world), the one nearest the place's centre when several stand there. A place with
/// no such unit counts nothing, and neither does an objective that is not place-counted.
pub fn indexes_counted(
  tables tables: table_store.Tables,
  objective_id objective_id: Int,
  place place: Place,
  standing standing: fn() -> List(unit_standing.Standing),
) -> List(Int) {
  let counted = {
    use row <- result.try(quest_objective.get(
      tables:,
      id: QuestObjectiveId(objective_id),
    ))
    use group <- result.map(place_count.counted_group(tables:, objective: row))
    counted_under_places(tables:, row:, group:, place:, standing:)
  }
  result.unwrap(counted, [])
}

/// The checklist index of the group's unit under each place of the objective that the
/// player has reached. The units are looked at only for a place the player could reach: one
/// whose circle it is in, and for a type 10 objective, whose reach grows with the unit, any
/// place of the player's world.
fn counted_under_places(
  tables tables: table_store.Tables,
  row row: QuestObjective,
  group group: TargetGroupId,
  place place: Place,
  standing standing: fn() -> List(unit_standing.Standing),
) -> List(Int) {
  let widened = objective_kind.is_type_10(row)
  let places =
    place_count.places(tables:, objective: row)
    |> list.filter(fn(location) {
      case widened {
        True -> location.world_id == start_place.world_id(place)
        False -> reached(location:, place:)
      }
    })
  use <- bool.guard(when: places == [], return: [])
  let standing =
    standing()
    |> list.filter(fn(stand) {
      target_group.contains(tables:, group: group.value, unit: stand.unit)
    })
  list.filter_map(places, fn(location) {
    use stand <- result.try(nearest(location:, standing:))
    let reach = case widened {
      True ->
        world_location2.WorldLocation2(
          ..location,
          radius: float.max(
            location.radius,
            stand.hit_radius +. past_hit_radius,
          ),
        )
      False -> location
    }
    case reached(location: reach, place:) {
      True -> Ok(stand.checklist_index)
      False -> Error(Nil)
    }
  })
}

/// The unit nearest the centre of the place among those that stand within its radius
/// horizontally in its world, the first of them in the picture's order when two are as near.
fn nearest(
  location location: WorldLocation2,
  standing standing: List(unit_standing.Standing),
) -> Result(unit_standing.Standing, Nil) {
  standing
  |> list.filter(fn(stand) { stand.world_id == location.world_id })
  |> list.map(fn(stand) {
    #(stand, horizontal_distance_squared(location:, x: stand.x, z: stand.z))
  })
  |> list.filter(fn(found) { found.1 <=. squared(location.radius) })
  |> list.sort(fn(first, second) { float.compare(first.1, second.1) })
  |> list.first
  |> result.map(fn(found) { found.0 })
}

/// For each place-counted objective with a place that no spawn of its group stands in,
/// its id and the ids of those places, in id order: the places where reaching counts
/// nothing, from the spawns the world's maps hold (the creatures and the static objects
/// of every world), given as the `standings` of each world (`standings`).
pub fn places_without_unit(
  tables tables: table_store.Tables,
  standings spawned: List(unit_standing.Standing),
) -> List(#(Int, List(Int))) {
  list.filter_map(place_count.place_counted(tables:), fn(objective) {
    use group <- result.try(place_count.counted_group(tables:, objective:))
    let empty =
      place_count.places(tables:, objective:)
      |> list.filter(fn(location) {
        !list.any(spawned, fn(stand) {
          stand.world_id == location.world_id
          && horizontal_distance_squared(location:, x: stand.x, z: stand.z)
          <=. squared(location.radius)
          && target_group.contains(
            tables:,
            group: group.value,
            unit: stand.unit,
          )
        })
      })
      |> list.map(fn(location) { location.id })
    case empty {
      [] -> Error(Nil)
      _ -> Ok(#(objective.id, empty))
    }
  })
}

/// Every creature and static object one world's map holds, as it would stand in a
/// picture.
pub fn standings(
  tables tables: table_store.Tables,
  spawns world: spawn.WorldSpawns,
) -> List(unit_standing.Standing) {
  list.append(
    list.map(dict.values(world.by_id), fn(found) {
      #(
        found.creature_id,
        found.faction_id,
        found.checklist_index,
        found.place,
        found.combat.hit_radius,
      )
    }),
    list.map(dict.values(world.objects), fn(found) {
      #(
        found.creature_id,
        found.faction_id,
        found.checklist_index,
        found.place,
        hit_radius.of_display(tables:, display_info_id: found.display_info_id),
      )
    }),
  )
  |> list.filter_map(fn(found) {
    let #(creature_id, faction_id, checklist_index, place, hit_radius) = found
    use row <- result.map(creature2.get(tables:, id: creature_id))
    unit_standing.Standing(
      unit: target_group.Unit(
        creature_id:,
        faction_id: Faction2Id(faction_id),
        unit_race_id: creature2.unit_race_id(row),
        // A standing is read from the spawn list's creature and faction, not its set, so
        // it carries 0 and no TargetGroup of type 9 holds it
        // (genesis_prime/shared/creature/creature_set).
        set_id: 0,
      ),
      checklist_index:,
      world_id: start_place.world_id(place),
      x: start_place.x(place),
      z: start_place.z(place),
      hit_radius:,
    )
  })
}
