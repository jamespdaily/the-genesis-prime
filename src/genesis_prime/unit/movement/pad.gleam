//// The pads at the hidden caves of the open-world events, by the unit's own rule: a player
//// who steps onto a pad is placed at the cave's other end. The client offers no use of
//// Creature2 37865 (no activate spell, no portal), so the server moves the player.
////
//// ```
//// content.load: rows ─▶ select(rows, tables) ─▶ Pads | refusals (the load stops)
//// a move from off a shown pad to on it ─▶ walked ─▶ Some(the other end)
////   ─▶ the current cast stopped, then projector_step.placed_at (genesis_prime/unit/take)
//// pad above ─▶ the cave's arrival marker      pad in the cave ─▶ 2 above the pad above
//// ```
////
//// - **On a pad** is within 4 m of it on the ground and 8 m above or below it: a marked
////   guess, bezgelor's `teleporters.ex` values. The height covers the arrival markers, 2 to
////   5 above their pads.
//// - **It fires on the step in.** A player who arrives on the other end's pad is already on
////   it, so it moves nobody until the player walks off and back. Off is past the same 4 m:
////   this server's own guess, where bezgelor waits for 2 m more.
//// - **The arrival above** is 2 m above the pad, as the client's arrival markers lie above
////   their exit markers, so the player does not land inside the pad.
////
//// Failure table:
////
//// | What goes wrong | What happens | Where |
//// |---|---|---|
//// | A row's event or arrival marker has no row in the client's tables | The load stops, naming the row | `select` |
//// | A row's pads, event and arrival marker are not of one world | The load stops, naming the row | `select` |
//// | The player is dead or already leaving the map | Nobody is moved | `walked` |
//// | The unit stepped on is no pad | Nobody is moved | `walked` |
//// | A second move onto a pad arrives before the client took the first | The client's moves are dropped until it has, so no step is seen | `in_world_move` |
//// | A player lands on the other end's pad | Nothing: only a step from off a pad fires | `walked` |

import genesis_prime/data/content/refusal
import genesis_prime/data/table/id.{PublicEventId, WorldLocation2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/cave_pads.{type Pads, type PlacePad, Pads}
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/portal
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import gleam/result

/// The table's name in the log and in a refusal.
pub const table = "cave_entrance"

/// How near a pad a player stands on it, on the ground, in metres.
const reach = 4.0

/// How far above or below a pad a player still stands on it, in metres.
const half_height = 8.0

/// How far above the pad on the ground a player who leaves a cave arrives, in metres.
const arrival_rise = 2.0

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

/// One row of the teleporter_pad table: the pad's marker and the marker it leads to
/// (WorldLocation2 ids).
pub type TeleporterRow {
  TeleporterRow(from_world_location2_id: Int, to_world_location2_id: Int)
}

/// Where a step onto a pad takes the player.
pub type Carried {
  /// To the other end of a hidden cave, placed inside the map.
  Placed(place: Place)
  /// To a teleporter pad's landing, by a change of map.
  Departs(place: Place)
}

/// The teleporter pads the rows make, or every row the load refuses.
pub fn select_teleporters(
  rows _rows: List(TeleporterRow),
  tables _tables: table_store.Tables,
) -> Result(List(PlacePad), List(refusal.Refusal)) {
  Ok([])
}

/// The pads the rows make, or every row the load refuses.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Result(Pads, List(refusal.Refusal)) {
  let #(ends, refusals) =
    list.map(rows, fn(row) { ends_of(row:, tables:) }) |> result.partition
  case refusals {
    [_, ..] -> Error(list.reverse(refusals))
    [] -> Ok(Pads(by_spawn: dict.from_list(list.flatten(ends)), by_place: []))
  }
}

/// Each pad of the row with the place it leads to, or the refusal of the rule the row
/// breaks.
fn ends_of(
  row row: Row,
  tables tables: table_store.Tables,
) -> Result(List(#(SpawnId, Place)), refusal.Refusal) {
  let refused = fn(rule) {
    refusal.Refusal(table:, row: refusal.RowId(row.public_event_id), rule:)
  }
  use event <- result.try(
    public_event.get(tables:, id: PublicEventId(row.public_event_id))
    |> result.replace_error(refused(
      "the client's PublicEvent table has no such row",
    )),
  )
  let location = int.to_string(row.arrival_world_location2_id)
  use arrival <- result.try(
    world_location2.get(
      tables:,
      id: WorldLocation2Id(row.arrival_world_location2_id),
    )
    |> result.try(fn(marker) { start_place.of_row(row: marker) })
    |> result.replace_error(refused(
      "WorldLocation2 " <> location <> " has no place the server can use",
    )),
  )
  use <- bool.guard(
    start_place.world_id(arrival) != event.world_id
      || row.surface_world_id != event.world_id
      || row.cave_world_id != event.world_id,
    Error(refused(
      "the pads and WorldLocation2 "
      <> location
      <> " are not all in the event's World "
      <> int.to_string(event.world_id),
    )),
  )
  use above <- result.try(
    start_place.place(
      world_id: row.surface_world_id,
      world_zone_id: row.surface_zone_id,
      x: row.surface_x,
      y: row.surface_y +. arrival_rise,
      z: row.surface_z,
      facing: start_place.unturned,
    )
    |> result.replace_error(refused("the pad above the cave is in no world")),
  )
  // The cave lies in the event's zone, and that zone starts the event. The client files two of
  // the arrival markers (events 265 and 268) under a zone of the ground above.
  let in_the_cave =
    start_place.in_zone(place: arrival, world_zone_id: event.world_zone_id)
  Ok([
    #(SpawnId(row.surface_spawn_id), in_the_cave),
    #(SpawnId(row.cave_spawn_id), above),
  ])
}

/// Where the player's move from `from` to `to` puts them: the other end of a shown pad the
/// move stepped onto.
pub fn walked(
  entered entered: unit_state.State,
  pads pads: Pads,
  from from: Place,
  to to: Place,
) -> Option(Carried) {
  use <- bool.guard(
    player_life.state(life: entered.life) == player_life.Dead
      || entered.departing != None
      || from == to,
    None,
  )
  dict.values(entered.shown)
  |> list.find_map(fn(picture) {
    case picture {
      shown.ShownObject(spawn_id:, place:, ..) ->
        case dict.get(pads.by_spawn, spawn_id) {
          Ok(other_end) ->
            case on(pad: place, place: from), on(pad: place, place: to) {
              False, True -> Ok(other_end)
              True, True | True, False | False, False -> Error(Nil)
            }
          Error(Nil) -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
  |> option.from_result
  |> option.map(Placed)
}

fn on(pad pad: Place, place place: Place) -> Bool {
  portal.within(centre: pad, place:, radius: reach, half_height:)
}
