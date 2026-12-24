//// A point of the crafting grid: the marker of a grid craft, or the centre of a variant's circle.
//// Both of its numbers are 32-bit floats, as the client holds them and as the store keeps them,
//// so a point is the same one before a save, after a login and in the client's own hit test.

import genesis_prime/data/message/float32
import gleam/float
import gleam/result

/// A point whose numbers are each the value of a 32-bit float.
pub opaque type GridPoint {
  GridPoint(x: Float, y: Float)
}

/// The middle of the grid, where the marker of a new craft lies.
pub const origin = GridPoint(x: 0.0, y: 0.0)

/// The point nearest to `x`, `y` that 32-bit floats hold.
pub fn new(x x: Float, y y: Float) -> GridPoint {
  GridPoint(x: float32.rounded(value: x), y: float32.rounded(value: y))
}

/// Where the point lies on the grid's X axis.
pub fn x(point: GridPoint) -> Float {
  point.x
}

/// Where the point lies on the grid's Y axis.
pub fn y(point: GridPoint) -> Float {
  point.y
}

/// The distance between two points, each step rounded to 32 bits as the client's test of a
/// variant's circle does it (`0x1405a0050`).
pub fn distance(from from: GridPoint, to to: GridPoint) -> Float {
  let dx = float32.difference(left: from.x, right: to.x)
  let dy = float32.difference(left: from.y, right: to.y)
  let squares =
    float32.sum(
      left: float32.product(left: dx, right: dx),
      right: float32.product(left: dy, right: dy),
    )
  // A sum of squares is never negative, so the root has no error case.
  float32.rounded(value: result.unwrap(float.square_root(squares), 0.0))
}
