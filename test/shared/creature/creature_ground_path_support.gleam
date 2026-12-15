//// What the tests of a creature's walk on the ground share
//// (`genesis_prime/shared/creature/creature_ground_path`): a way to measure how far a path
//// leaves the ground, and grounds of a plain shape.

import data/world/terrain_support
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/terrain.{type Ground, type NoGround}
import genesis_prime/shared/creature/creature_ground_path.{type Height}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/spawn_ground
import gleam/float
import gleam/int
import gleam/list
import gleam/result

/// A height that answers the same at every x and z.
pub fn level(y y: Float) -> Height {
  fn(_, _) { Ok(y) }
}

/// The place a stored creature row at `place` starts at over `height` (`spawn_ground.started_place`), with
/// no other unit near it and no prop.
pub fn started(height height: Height, place place: Place) -> Place {
  spawn_ground.started_place(
    height:,
    units: spawn_ground.units(places: []),
    place:,
    world_object_id: 0,
  )
}

/// An 8 by 8 grid of 32-unit chunks (x and z from 0 to 256, the area holding the origin), the chunk at column c and row r
/// the one of index r * 8 + c, of one height each: the flat chunk's raw value plus that chunk's `rises` entry. The chunk of
/// the index `hole` is left out, so there is no ground there; an index outside 0 to 63 leaves none out.
pub fn hills(rises rises: List(Int), hole hole: Int) -> Ground {
  list.index_map(rises, fn(rise, index) { #(index, rise) })
  |> list.filter(fn(chunk) { chunk.0 != hole })
  |> list.map(fn(chunk) {
    let #(index, rise) = chunk
    #(
      int.to_float(index % 8 * 32 + 16),
      int.to_float(index / 8 * 32 + 16),
      terrain_support.flat_raw + rise,
    )
  })
  |> terrain_support.ground_with_chunks
}

/// A height that depends on x alone and is linear between the points (x, y) given, in
/// order of x; the first y before the first x and the last y after the last.
pub fn by_x(points points: List(#(Float, Float))) -> Height {
  fn(x, _z) { Ok(linear(points:, x:)) }
}

fn linear(points points: List(#(Float, Float)), x x: Float) -> Float {
  case points {
    [] -> 0.0
    [#(_, y)] -> y
    [#(x0, y0), #(x1, y1), ..rest] ->
      case x <. x0 {
        True -> y0
        False ->
          case x <=. x1 {
            True -> y0 +. { y1 -. y0 } *. { x -. x0 } /. { x1 -. x0 }
            False -> linear(points: [#(x1, y1), ..rest], x:)
          }
      }
  }
}

/// The farthest the path through `places` is above or below the ground, over the path read
/// every unit or less along each leg (the 3D length, so a steep leg is read as often as a flat
/// one); the places with no ground are left out.
pub fn worst_off(height height: Height, places places: List(Place)) -> Float {
  list.window_by_2(places)
  |> list.flat_map(fn(leg) {
    let length = creature_path.distance(from: leg.0, to: leg.1)
    let steps = int.max(1, float.truncate(float.ceiling(length)))
    list.map(terrain_support.span(from: 0, to: steps), fn(step) {
      creature_path.along(
        from: leg.0,
        to: leg.1,
        fraction: int.to_float(step) /. int.to_float(steps),
      )
    })
  })
  |> list.filter_map(fn(at) { off(height:, at:) })
  |> list.fold(0.0, float.max)
}

fn off(height height: Height, at at: Place) -> Result(Float, NoGround) {
  creature_ground_path.above_the_ground(height:, place: at)
  |> result.map(float.absolute_value)
}
