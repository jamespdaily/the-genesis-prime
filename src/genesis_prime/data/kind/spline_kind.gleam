//// How a spline's legs are drawn, decoded once from a Spline2 row's `splineType`: the one place the
//// server reads that number, so a rule that draws a route matches on `Kind`.
////
//// ```text
//// Spline2 row (splineType) -> kind_of -> Kind -> creature_route
//// ```
////
//// - Type 0 is a straight line between nodes; any other number is drawn as the curve through them
////   (`PrepareSplineNodes`, `0x1407a4700` tests the type word against 0). The client's table holds
////   0 and 1 only.
//// - This module imports nothing, so any module can name a kind.

/// How the legs of a spline are drawn.
pub type Kind {
  /// Straight lines between the nodes.
  Straight
  /// A cubic Hermite curve through the nodes.
  Curved
}

/// The kind of the spline type `number` (`Spline2.splineType`).
pub fn kind_of(number: Int) -> Kind {
  case number {
    0 -> Straight
    _ -> Curved
  }
}
