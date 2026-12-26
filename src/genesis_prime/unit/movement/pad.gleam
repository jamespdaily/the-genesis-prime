//// The pads at the hidden caves of the open-world events: a stub that takes no row and
//// moves nobody.

import genesis_prime/data/content/refusal
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/unit/state as unit_state
import gleam/option.{type Option, None}

/// The table's name in the log and in a refusal.
pub const table = "cave_entrance"

/// One row of the cave_entrance table with its two pads' spawns, as the load reads it.
pub type Row {
  Row(
    public_event_id: Int,
    arrival_world_location2_id: Int,
    surface_spawn_id: Int,
    surface_world_id: Int,
    surface_zone_id: Int,
    surface_x: Float,
    surface_y: Float,
    surface_z: Float,
    cave_spawn_id: Int,
    cave_world_id: Int,
  )
}

/// Where each pad's spawn puts a player who steps on it.
pub opaque type Pads {
  Pads
}

/// The pads the rows make, or every row the load refuses.
pub fn select(
  rows _rows: List(Row),
  tables _tables: table_store.Tables,
) -> Result(Pads, List(refusal.Refusal)) {
  Ok(Pads)
}

/// Where the player's move from `from` to `to` puts them.
pub fn walked(
  entered _entered: unit_state.State,
  pads _pads: Pads,
  from _from: Place,
  to _to: Place,
) -> Option(Place) {
  None
}
