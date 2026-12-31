//// The pads that move a player for stepping on them, by the unit's own rule. A pad at a
//// hidden cave of an open-world event places the player at the cave's other end: the client
//// offers no use of Creature2 37865 (no activate spell, no portal), so the server moves
//// them. A teleporter pad of the client's map, keyed by its WorldLocation2 marker, takes the
//// player to another marker, of its own world or of another.
////
//// ```
//// content.load: rows ─▶ select(rows, tables) ─▶ Pads | refusals (the load stops)
//// a move from off a pad to on it ─▶ walked (genesis_prime/unit/take carries it out)
////   ├ WithinTheMap ─▶ the current cast stopped, then projector_step.placed_at
////   └ ToAnotherMap ─▶ departures.begin (genesis_prime/unit/movement/departures)
//// pad above ─▶ the cave's arrival marker      pad in the cave ─▶ 2 above the pad above
//// ```
////
//// - **On a pad** is within 4 m of it on the ground and 8 m above or below it: a marked
////   guess, bezgelor's `teleporters.ex` values. The height covers the arrival markers, 2 to
////   5 above their pads.
//// - **It fires on the step in.** A player who arrives on the other end's pad is already on
////   it, so it moves nobody until the player walks off and back. Off is past the same 4 m:
////   this server's own guess, where bezgelor waits for 2 m more.
//// - **A landing in another world is a change of map**, as a zone exit's is: the player
////   leaves its map and joins the landing's. It asks that the player be alive and not already
////   leaving, and nothing of combat: no client row names a gate. The Core (World 1982,
////   WorldZone 2306) is entered this way, from WorldLocation2 33436 to 33753.
//// - **The arrival above** is 2 m above the pad, as the client's arrival markers lie above
////   their exit markers, so the player does not land inside the pad.
//// - **A teleporter pad's circle is smaller**, 2 m: the units of quest goals stand in a ring
////   round the same marker, 2.56 m out at WorldLocation2 33429, and a player who goes to one
////   of them must not be carried off.
//// - **What pairs a teleporter pad with its landing** differs by pad, and each stored row's
////   source says which: a QuestDirection entry names the pad and
////   `WorldZone.worldLocation2IdExit` the landing, or the pair or its way back is bezgelor's,
////   or it is the server's choice. The Nursery's hall is the server's choice both ways: the
////   Crumbling Floor above it (Creature2 52496) leads in, and the hall's arrival place out.
////
//// Failure table:
////
//// | What goes wrong | What happens | Where |
//// |---|---|---|
//// | A row's event or arrival marker has no row in the client's tables | The load stops, naming the row | `select` |
//// | A row's pads, event and arrival marker are not of one world | The load stops, naming the row | `select` |
//// | A teleporter row's marker has no row | The load stops, naming the row | `select_teleporters` |
//// | The player is dead or already leaving the map | Nobody is moved | `walked` |
//// | The unit stepped on is no pad | Nobody is moved | `walked` |
//// | A second move onto a pad arrives before the client took the first | The client's moves are dropped until it has, so no step is seen | `in_world_move` |
//// | A player lands on the other end's pad | Nothing: only a step from off a pad fires | `walked` |
//// | The player dies between a step onto a pad to another world and the move | Nobody is moved, and the landing is dropped | `departures.due` |

import genesis_prime/data/content/refusal
import genesis_prime/data/gap
import genesis_prime/data/table/id.{
  type Creature2Id, PublicEventId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/public_event
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/cave_pads.{
  type Pads, type PlacePad, type StepOn, Pads, PlacePad,
}
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/portal
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import gleam/result

/// The table's name in the log and in a refusal.
pub const table = "cave_entrance"

/// The thrown creatures' table's name in the log and in a refusal.
pub const step_on_table = "step_on_spell"

/// The teleporter pads' table's name in the log and in a refusal.
pub const teleporter_table = "teleporter_pad"

/// How near a cave's pad a player stands on it, on the ground, in metres.
const cave_reach = 4.0

/// How near a teleporter pad's marker a player stands on it, on the ground, in metres.
const teleporter_reach = 2.0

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

/// One row of the step_on_spell table: the creature a player steps on, its spell and the
/// sphere, its radius and the height of its centre above the unit.
pub type StepOnRow {
  StepOnRow(creature_id: Int, spell4_id: Int, height: Float, radius: Float)
}

/// Where a step onto a pad takes the player, by what the move there asks of the server.
pub type Carry {
  /// Another spot of the player's own map.
  WithinTheMap(place: Place)
  /// A place of another world, which the player leaves its map for.
  ToAnotherMap(place: Place)
  /// Into the air, by the cast of the unit stepped on, which stands at `place`.
  Thrown(unit_id: Int, place: Place, throw: StepOn)
}

/// The throws the rows make, by creature, or every row the load refuses.
pub fn select_step_ons(
  rows _rows: List(StepOnRow),
  tables _tables: table_store.Tables,
) -> Result(Dict(Creature2Id, StepOn), List(refusal.Refusal)) {
  Ok(dict.new())
}

/// The teleporter pads the rows make, or every row the load refuses.
pub fn select_teleporters(
  rows rows: List(TeleporterRow),
  tables tables: table_store.Tables,
) -> Result(List(PlacePad), List(refusal.Refusal)) {
  all_or_refused(rows:, of: fn(row) { teleporter_of(row:, tables:) })
}

/// What every row makes, or the refusals of the rows that make nothing, each in row order.
fn all_or_refused(
  rows rows: List(row),
  of of: fn(row) -> Result(made, refusal.Refusal),
) -> Result(List(made), List(refusal.Refusal)) {
  let #(made, refusals) = list.map(rows, of) |> result.partition
  case refusals {
    [_, ..] -> Error(list.reverse(refusals))
    [] -> Ok(list.reverse(made))
  }
}

/// The caves' pads with the teleporter pads beside them, or every row either selection
/// refused.
pub fn with_teleporters(
  caves caves: Result(Pads, List(refusal.Refusal)),
  teleporters teleporters: Result(List(PlacePad), List(refusal.Refusal)),
) -> Result(Pads, List(refusal.Refusal)) {
  case caves, teleporters {
    Ok(pads), Ok(by_place) -> Ok(Pads(..pads, by_place:))
    Error(first), Error(second) -> Error(list.append(first, second))
    Error(refusals), Ok(_) | Ok(_), Error(refusals) -> Error(refusals)
  }
}

/// The row's pad and landing, or the refusal of the rule the row breaks.
fn teleporter_of(
  row row: TeleporterRow,
  tables tables: table_store.Tables,
) -> Result(PlacePad, refusal.Refusal) {
  let refused = fn(rule) {
    refusal.Refusal(
      table: teleporter_table,
      row: refusal.RowId(row.from_world_location2_id),
      rule:,
    )
  }
  let marker = fn(location_id) {
    start_place.place_of_row(tables:, location_id:)
    |> result.replace_error(refused(
      "WorldLocation2 "
      <> int.to_string(location_id)
      <> " has no place the server can use",
    ))
  }
  use pad <- result.try(marker(row.from_world_location2_id))
  use landing <- result.try(marker(row.to_world_location2_id))
  Ok(PlacePad(pad:, landing:))
}

/// The pads the rows make, or every row the load refuses.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Result(Pads, List(refusal.Refusal)) {
  all_or_refused(rows:, of: fn(row) { ends_of(row:, tables:) })
  |> result.map(fn(ends) {
    Pads(
      by_spawn: dict.from_list(list.flatten(ends)),
      by_place: [],
      by_creature: dict.new(),
    )
  })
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

/// Where the player's move from `from` to `to` takes them: by the shown cave pad or the
/// teleporter pad the move stepped onto.
pub fn walked(
  entered entered: unit_state.State,
  pads pads: Pads,
  from from: Place,
  to to: Place,
) -> Option(Carry) {
  use <- bool.guard(
    player_life.state(life: entered.life) == player_life.Dead
      || entered.departing != None
      || from == to,
    None,
  )
  cave_end(entered:, pads:, from:, to:)
  |> result.lazy_or(fn() { teleporter_landing(pads:, from:, to:) })
  |> result.map(fn(place) {
    case start_place.world_id(place) == start_place.world_id(to) {
      True -> WithinTheMap(place:)
      False -> ToAnotherMap(place:)
    }
  })
  |> option.from_result
}

/// The other end of the shown cave pad the move stepped onto.
fn cave_end(
  entered entered: unit_state.State,
  pads pads: Pads,
  from from: Place,
  to to: Place,
) -> Result(Place, Nil) {
  dict.values(entered.shown)
  |> list.find_map(fn(picture) {
    case picture {
      shown.ShownObject(spawn_id:, place:, ..) ->
        case dict.get(pads.by_spawn, spawn_id) {
          Ok(other_end) ->
            case stepped_onto(pad: place, reach: cave_reach, from:, to:) {
              True -> Ok(other_end)
              False -> Error(Nil)
            }
          Error(Nil) -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// The landing of the teleporter pad the move stepped onto, a pad of the player's world.
fn teleporter_landing(
  pads pads: Pads,
  from from: Place,
  to to: Place,
) -> Result(Place, Nil) {
  list.find_map(pads.by_place, fn(teleporter) {
    let same_world =
      start_place.world_id(teleporter.pad) == start_place.world_id(to)
    let stepped_on =
      stepped_onto(pad: teleporter.pad, reach: teleporter_reach, from:, to:)
    case same_world && stepped_on {
      True -> Ok(teleporter.landing)
      False -> Error(Nil)
    }
  })
}

/// Whether the move went from off the pad to on it.
fn stepped_onto(
  pad pad: Place,
  reach reach: Float,
  from from: Place,
  to to: Place,
) -> Bool {
  !on(pad:, reach:, place: from) && on(pad:, reach:, place: to)
}

fn on(pad pad: Place, reach reach: Float, place place: Place) -> Bool {
  portal.within(centre: pad, place:, radius: reach, half_height:)
}

/// What the server does not know of the teleporter pads, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Teleporter pads",
      missing: "Where these teleporter pads of World 1061 lead is not known, so they move nobody: WorldLocation2 33443 on Phagelab Level 3, 33361 and 33367 on Core Floor 3, and the teleporters of the map with no marker (three on Level 1, one on Level 2, one on Core Floor 2 and one in the Bio-Mech Facility).",
    ),
    gap.Entry(
      area: "Teleporter pads",
      missing: "No record names the ways back of the pads between the pod, the Divergence, the Phagelabs' levels, the Core's floors and The Core: that each goes both ways is the server's choice.",
    ),
    gap.Entry(
      area: "Teleporter pads",
      missing: "The Crumbling Floor above the Nursery (WorldLocation2 40798) does not break and the Surface Portal does nothing when pressed: walking onto the floor leads into the hall, and walking onto the hall's arrival place leads out.",
    ),
    gap.Entry(
      area: "Teleporter pads",
      missing: "The portal that opens after Elyona dies (Creature2 59947) does not stand, so the way out of the Genesis Chamber is back through the pads.",
    ),
  ]
}
