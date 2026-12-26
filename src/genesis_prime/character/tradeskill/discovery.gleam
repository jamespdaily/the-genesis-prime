//// The hidden variants of grid recipes (TradeskillSchematic2 flags bit 1): where each one's
//// circle lies for a character, and what a finish near one tells.
////
//// - **The zone** the client draws for a hidden variant it does not know is a quarter circle
////   about discoverableAngle degrees from +X toward +Y (discoverableQuadrant x 90 + 45 where that
////   is 0), from vectorX to vectorY out, widened each way by the radius (`0x14059e9a0`).
//// - **The centre** within it is this server's choice, a marked guess: the client names none. It
////   is drawn from the character and the variant alone, so it never moves, and the circle lies
////   whole inside the zone where it is small enough to. The store keeps it from the character's
////   first finish of the base, so a later change of this rule or of a row moves no circle a
////   player has searched.

import genesis_prime/data/table/tradeskill_schematic2.{type TradeskillSchematic2}
import genesis_prime/data/world/grid_point.{type GridPoint}
import genesis_prime/platform/random
import genesis_prime/platform/store/store
import genesis_prime/shared/spell/craft_spell
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam_community/maths

/// What a character's hidden circles are read from: its id and the centres stored for it, by
/// TradeskillSchematic2 id.
pub type Places {
  Places(character_id: Int, stored: Dict(Int, GridPoint))
}

/// How near the edge of a hidden circle a marker is hot, and how near it is warm.
pub type HintDistances {
  HintDistances(hot: Float, warm: Float)
}

/// The TradeskillSchematic2 flags bit of a variant a player discovers.
const hidden_flag = 2

/// The centres the store holds, by TradeskillSchematic2 id, as `Places` reads them.
pub fn stored_centres(
  held held: List(store.HiddenCentre),
) -> Dict(Int, GridPoint) {
  list.fold(held, dict.new(), fn(centres, kept) {
    dict.insert(centres, kept.tradeskill_schematic2_id, kept.centre)
  })
}

/// Whether a variant is one a player discovers.
pub fn is_hidden(variant variant: TradeskillSchematic2) -> Bool {
  int.bitwise_and(variant.flags, hidden_flag) != 0
}

/// The centre of a hidden variant's circle for a character: the stored one, else the drawn one.
pub fn centre(
  places places: Places,
  variant variant: TradeskillSchematic2,
) -> GridPoint {
  dict.get(places.stored, variant.id)
  |> result.lazy_unwrap(fn() {
    drawn(character_id: places.character_id, variant:)
  })
}

/// The centre drawn in the variant's zone, from the character and the variant alone.
fn drawn(
  character_id character_id: Int,
  variant variant: TradeskillSchematic2,
) -> GridPoint {
  let seed = <<
    "hidden-circle":utf8,
    character_id:size(64),
    variant.id:size(32),
  >>
  let #(along, across) =
    random.fraction_pair(
      bytes: random.bytes(random: random.new(seed:), count: 8).1,
    )
  // Nine rows' vectors are reversed or negative, so the far end can lie short of the near one:
  // the middle of the two is then taken.
  let near = float.max(0.0, variant.vector_x)
  let far = variant.vector_y
  let distance = case near <=. far {
    True -> near +. along *. { far -. near }
    False -> { near +. far } /. 2.0
  }
  let middle = case variant.discoverable_angle >. 0.0 {
    True -> variant.discoverable_angle
    False -> int.to_float(variant.discoverable_quadrant) *. 90.0 +. 45.0
  }
  let turn = { 2.0 *. across -. 1.0 } *. spread(variant, distance)
  let angle = maths.degrees_to_radians(middle +. turn)
  grid_point.new(
    x: distance *. maths.cos(angle),
    y: distance *. maths.sin(angle),
  )
}

/// How many degrees each side of the zone's middle a centre `distance` out may lie with its
/// whole circle inside the quarter, and 0 where the circle is too wide for that.
fn spread(variant: TradeskillSchematic2, distance: Float) -> Float {
  case distance >. 0.0 {
    False -> 0.0
    True ->
      maths.asin(variant.radius /. distance)
      |> result.map(fn(half) {
        float.max(0.0, 45.0 -. maths.radians_to_degrees(half))
      })
      |> result.unwrap(0.0)
  }
}

/// The two floats that 0x85f and 0x856 carry for a recipe, which are also the centre of its
/// circle: the hidden variant's for the character, else the row's vectors (`opcode.0x85f.floats`).
pub fn floats(
  places places: Places,
  schematic schematic: TradeskillSchematic2,
) -> #(Float, Float) {
  case is_hidden(variant: schematic) {
    True -> {
      let point = centre(places:, variant: schematic)
      #(grid_point.x(point), grid_point.y(point))
    }
    False -> #(schematic.vector_x, schematic.vector_y)
  }
}

/// What a finish with its marker at `marker` tells of the circles `circles`, each a centre and a
/// radius: of the one whose edge is nearest, how near and which way
/// (`CraftingLib.CodeEnumCraftingDiscoveryHotCold`, `CraftingLib.CodeEnumCraftingDirection`).
pub fn hint(
  marker marker: GridPoint,
  circles circles: List(#(GridPoint, Float)),
  distances distances: HintDistances,
) -> craft_spell.Hint {
  circles
  |> list.map(fn(circle) {
    #(grid_point.distance(from: marker, to: circle.0) -. circle.1, circle.0)
  })
  |> list.sort(fn(a, b) { float.compare(a.0, b.0) })
  |> list.first
  |> result.map(fn(nearest) {
    let heat = case nearest.0 {
      short if short <=. distances.hot -> craft_spell.Hot
      short if short <=. distances.warm -> craft_spell.Warm
      _ -> craft_spell.Cold
    }
    craft_spell.Hint(heat:, direction: toward(from: marker, to: nearest.1))
  })
  |> result.unwrap(craft_spell.NoHint)
}

/// The nearest of the eight directions from one point to another, north toward +Y, and north for
/// a point on itself. Which way the client's arrows point has not been seen in play.
fn toward(from from: GridPoint, to to: GridPoint) -> craft_spell.Direction {
  let east = grid_point.x(to) -. grid_point.x(from)
  let north = grid_point.y(to) -. grid_point.y(from)
  // Degrees clockwise from north, -90 to 270; a turn is added so the eighth is never negative.
  let bearing = case east == 0.0 && north == 0.0 {
    True -> 0.0
    False -> maths.radians_to_degrees(maths.atan2(east, north))
  }
  case float.round({ bearing +. 360.0 } /. 45.0) % 8 {
    0 -> craft_spell.North
    1 -> craft_spell.NorthEast
    2 -> craft_spell.East
    3 -> craft_spell.SouthEast
    4 -> craft_spell.South
    5 -> craft_spell.SouthWest
    6 -> craft_spell.West
    _ -> craft_spell.NorthWest
  }
}
