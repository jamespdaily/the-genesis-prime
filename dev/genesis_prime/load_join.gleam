//// The unit's start a load tool's join carries. A load tool joins the map as a bare connection
//// that takes the map's news itself; the map now starts a unit for each join, which the tool does
//// not build a start for, so a tool that joins is not runnable until it is given one.

import genesis_prime/unit/start.{type UnitStart}

/// The start of the unit of a load tool's player.
pub fn start() -> UnitStart {
  panic as "a load tool's join has no unit start: the tool is not yet rewired to the unit's own process"
}
