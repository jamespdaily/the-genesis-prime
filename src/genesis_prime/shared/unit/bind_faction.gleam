//// Which player faction may set a bind point: a stub that fits no faction to any row.

import genesis_prime/data/table/bind_point.{type BindPoint}

/// Whether a player of the faction (a Faction2 id) may bind at the point: not read yet.
pub fn fits(row _row: BindPoint, faction_id _faction_id: Int) -> Bool {
  False
}
