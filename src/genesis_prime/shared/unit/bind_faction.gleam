//// Which player faction may set a bind point. The client offers a Transmat Terminal's bind by
//// BindPoint.bindPointFactionEnum (`0x14045b830`, `interaction.kind_4.offer`): 0 to any player,
//// 1 only to a player of Faction2 167 (Exile), 2 only to one of Faction2 166 (Dominion), any
//// other value to no one.

import genesis_prime/data/table/bind_point.{type BindPoint}

/// Faction2 167, the Exile player faction.
const exile = 167

/// Faction2 166, the Dominion player faction.
const dominion = 166

/// Whether a player of the faction (a Faction2 id) may bind at the point.
pub fn fits(row row: BindPoint, faction_id faction_id: Int) -> Bool {
  case row.bind_point_faction_enum {
    0 -> True
    1 -> faction_id == exile
    2 -> faction_id == dominion
    _ -> False
  }
}
