//// The height a stored creature starts at: its row's, put on the ground under it when the row is within 2
//// of it, so the client draws it on the ground and not in the air.
////
//// The client draws a unit that is within 2 below the ground on it, and one above the ground lowered onto it
//// only while its state holds 0x100, which the server's 0x262 does not carry (`unit.ground_lift`,
//// `UpdateUnitWorldMatrix` at `0x1405b5070`); a stored creature created above the ground therefore floats.
//// The planner puts each such creature's place on the ground once, where every later use of the place
//// reads it: the create frame, the walk home, the leash, the respawn and a route's start.
////
//// - **Kept at the row's height:** a creature placed with a map object (`world_object_id` is not 0), which
////   never moves; a creature that stands over another stored unit; a creature more than 2 off the ground
////   (the client lifts none of them); and a creature with no ground under it. The static objects are not
////   creatures and keep their rows' heights.
//// - **Over another stored unit** is this project's own guess [guess: the client holds no rule]: a stored
////   creature or a stored static object within 0.5 along x and z that stands 0.1 to 2 below this one's row is
////   a platform or a perch the row was placed on, and the row's recorded height is kept. The ground is no more
////   than a guess of where a creature stands there, and the row's height was taken by retail from where the
////   creature stood. A unit the server placed for a quest has no such row (its id is at or above
////   `spawn_id.first_placed_id`), so a creature with only a placed unit under it starts on the ground.

import genesis_prime/data/gap
import genesis_prime/data/world/spawn_id
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/terrain
import genesis_prime/shared/creature/creature_ground_path.{type Height}
import genesis_prime/shared/creature/creature_spawn.{type Spawn, Spawn}
import genesis_prime/shared/creature/static_object.{type StaticObject}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/list
import gleam/option
import gleam/result

/// How far along x and z another unit may stand to be the one this creature stands over [guess].
const over_radius = 0.5

/// The least a unit must stand below this creature's row for the creature to stand over it [guess]: a
/// unit at the creature's own height is beside it.
const least_below = 0.1

/// The most a unit may stand below this creature's row for the creature to stand over it [guess].
const most_below = 2.0

/// Why a row stands at the height it does.
pub type Standing {
  /// Within 2 of the ground and nothing exempts it: the row is put on the ground, at this height.
  OnTheGround(ground: Float)
  /// Placed on a prop (`world_object_id` is not 0): its own height.
  OnAProp
  /// Over another stored unit: its own height.
  OverAUnit
  /// More than 2 above the ground: its own height.
  FarAbove
  /// More than 2 below the ground: its own height.
  FarBelow
  /// No ground under it: its own height.
  NoGroundHere
}

/// The places the started units of a world are at, found by the metre cell of their x and z.
pub opaque type Units {
  Units(cells: Dict(#(Int, Int), List(Place)))
}

/// The places of a world's stored units (creatures and static objects), the heights their rows store.
pub fn units(places places: List(Place)) -> Units {
  Units(
    cells: list.fold(places, dict.new(), fn(cells, place) {
      dict.upsert(cells, cell_of(place:), fn(held) {
        [place, ..option.unwrap(held, [])]
      })
    }),
  )
}

/// Why the place stands at the height it does, with the ground's height where the place is put on it. The
/// ground is read once.
pub fn standing(
  height height: Height,
  units units: Units,
  place place: Place,
  world_object_id world_object_id: Int,
) -> Standing {
  case height(start_place.x(place), start_place.z(place)) {
    Error(terrain.OutsideTheWorld)
    | Error(terrain.NoFile)
    | Error(terrain.NoChunk)
    | Error(terrain.NoLayer)
    | Error(terrain.Hole) -> NoGroundHere
    Ok(ground) -> {
      let above = start_place.y(place) -. ground
      use <- bool.guard(
        when: above >. creature_ground_path.lift_reach,
        return: FarAbove,
      )
      use <- bool.guard(
        when: above <. 0.0 -. creature_ground_path.lift_reach,
        return: FarBelow,
      )
      use <- bool.guard(when: world_object_id != 0, return: OnAProp)
      use <- bool.guard(when: is_over_a_unit(units:, place:), return: OverAUnit)
      OnTheGround(ground:)
    }
  }
}

/// The place a stored creature starts at: the row's place put on the ground when `standing` says it is
/// within 2 of it and nothing exempts it, and the row's place in every other case.
pub fn started_place(
  height height: Height,
  units units: Units,
  place place: Place,
  world_object_id world_object_id: Int,
) -> Place {
  case standing(height:, units:, place:, world_object_id:) {
    OnTheGround(ground:) ->
      start_place.moved(
        place:,
        x: start_place.x(place),
        y: ground,
        z: start_place.z(place),
      )
    OnAProp | OverAUnit | FarAbove | FarBelow | NoGroundHere -> place
  }
}

/// The spawns of one world with each one's place as `started_place` makes it. The units a creature may
/// stand over are the stored spawns and the stored objects of the world, at their rows' heights; a spawn
/// or an object the server placed for a quest is not one (`spawn_id.is_placed`), and the objects are not
/// changed.
pub fn grounded(
  height height: Height,
  spawns spawns: List(Spawn),
  objects objects: List(StaticObject),
) -> List(Spawn) {
  let units =
    units(places: list.append(
      list.filter_map(spawns, fn(spawn) {
        use <- bool.guard(
          when: spawn_id.is_placed(spawn.id),
          return: Error(Nil),
        )
        Ok(spawn.place)
      }),
      list.filter_map(objects, fn(object) {
        use <- bool.guard(
          when: spawn_id.is_placed(object.id),
          return: Error(Nil),
        )
        Ok(object.place)
      }),
    ))
  list.map(spawns, fn(spawn) {
    Spawn(
      ..spawn,
      place: started_place(
        height:,
        units:,
        place: spawn.place,
        world_object_id: spawn.world_object_id,
      ),
    )
  })
}

fn cell_of(place place: Place) -> #(Int, Int) {
  #(
    float.truncate(float.floor(start_place.x(place))),
    float.truncate(float.floor(start_place.z(place))),
  )
}

/// Whether another stored unit stands within `over_radius` of the place along x and z, `least_below` to
/// `most_below` below it. The unit that is the place itself is at its own height, so it is never one.
fn is_over_a_unit(units units: Units, place place: Place) -> Bool {
  let #(cell_x, cell_z) = cell_of(place:)
  let cells =
    list.flat_map([-1, 0, 1], fn(across) {
      list.map([-1, 0, 1], fn(down) { #(cell_x + across, cell_z + down) })
    })
  list.flat_map(cells, fn(cell) {
    result.unwrap(dict.get(units.cells, cell), [])
  })
  |> list.any(fn(other) { stands_below(other:, place:) })
}

fn stands_below(other other: Place, place place: Place) -> Bool {
  let across = start_place.x(other) -. start_place.x(place)
  let down = start_place.z(other) -. start_place.z(place)
  let below = start_place.y(place) -. start_place.y(other)
  below >=. least_below
  && below <=. most_below
  && across *. across +. down *. down <=. over_radius *. over_radius
}

/// What the grounding of stored creatures leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Creature height",
      missing: "a stored creature more than 2 above the ground, more than 2 below it, or with no ground under it starts at its row's height: the client lifts none of them, and no run of its code has shown where such a creature stands",
    ),
    gap.Entry(
      area: "Creature height",
      missing: "a creature placed with a map object starts at its row's height and is not put on the ground, so one that floats above the ground in the row stays so",
    ),
    gap.Entry(
      area: "Creature height",
      missing: "a creature that stands within half a metre along x and z of another stored creature or stored object that is 0.1 to 2 metres below its row starts at its row's height; the client holds no rule for it, so this is the project's own guess that the row was placed on a platform or a perch",
    ),
    gap.Entry(
      area: "Creature height",
      missing: "a static object keeps the height of its row: only stored creatures, and the creatures the objectives place, are put on the ground",
    ),
  ]
}
