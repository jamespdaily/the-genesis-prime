//// bezgelor's two files that hold the stands of an open-world zone, read into the
//// stands `tools/import_place` grades: `creature_spawns_jabbithole.json` (the retail
//// sightings grouped into places, one `provenance` for the file) and
//// `designed_spawns.json` (stands bezgelor worked out, each with its own). Every key
//// of a file is one this reader knows, or the file is refused; the keys that are not
//// read say nothing a stored stand holds.

import gleam/dynamic/decode.{type Decoder}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam_community/maths
import tools/import_place/place_file.{type Refusal, type Stand, Point, Stand}

/// The file a stand comes from: the sightings (first) or the worked-out ones.
pub type Origin {
  Captured
  Designed
}

/// One stand of a file, with the area (WorldZone) its row carries.
pub type Row {
  Row(origin: Origin, stand: Stand, area_id: Option(Int))
}

/// The stands of the world in the sightings file's text.
pub fn captured(
  file file: String,
  text text: String,
  world_id world_id: Int,
) -> Result(List(Row), Refusal) {
  place_file.parse(file:, text:, decoder: captured_decoder(world_id))
}

/// The stands of the world in the worked-out file's text.
pub fn designed(
  file file: String,
  text text: String,
  world_id world_id: Int,
) -> Result(List(Row), Refusal) {
  place_file.parse(file:, text:, decoder: designed_decoder(world_id))
  |> result.map(fn(rows) {
    list.index_map(rows, fn(row: Row, index) {
      Row(
        ..row,
        stand: Stand(..row.stand, id: "designed:" <> int.to_string(index + 1)),
      )
    })
  })
}

fn captured_decoder(world_id: Int) -> Decoder(List(Row)) {
  use <- place_file.only(["comment", "zone_spawns", "skipped"])
  use mark <- decode.field("provenance", place_file.mark())
  use zones <- decode.field("zone_spawns", decode.list(zone_decoder(mark)))
  decode.success(
    list.flat_map(zones, fn(zone) {
      case zone.0 == world_id {
        True -> zone.1
        False -> []
      }
    }),
  )
}

fn zone_decoder(mark: place_file.Mark) -> Decoder(#(Int, List(Row))) {
  use <- place_file.only([
    "world_id", "zone_name", "creature_spawns", "resource_spawns",
    "object_spawns",
  ])
  use world_id <- decode.field("world_id", decode.int)
  use rows <- decode.field(
    "creature_spawns",
    decode.list(captured_stand_decoder(mark)),
  )
  decode.success(#(world_id, rows))
}

fn captured_stand_decoder(mark: place_file.Mark) -> Decoder(Row) {
  use <- place_file.only([
    "id", "entity_type", "creature_id", "quest_checklist_idx", "position",
    "rotation", "area_id", "display_info", "outfit_info", "faction1", "faction2",
    "respawn_time_ms", "patrol_path_id",
  ])
  use id <- decode.field("id", decode.int)
  use creature_id <- decode.field("creature_id", decode.int)
  use at <- decode.field("position", place_file.point())
  use turn <- decode.field("rotation", place_file.point())
  use area_id <- decode.field("area_id", area())
  decode.success(Row(
    area_id:,
    origin: Captured,
    stand: stand(
      "captured:" <> int.to_string(id),
      creature_id,
      at,
      turn,
      mark,
      False,
      0,
    ),
  ))
}

/// The rows of the world, each still without its id: the file gives a row none, so
/// its place among the world's rows names it.
fn designed_decoder(world_id: Int) -> Decoder(List(Row)) {
  use <- place_file.only([
    "_comment", "worlds", "max_level", "spawns", "unplaced",
  ])
  use rows <- decode.field("spawns", decode.list(designed_stand_decoder()))
  decode.success(
    list.filter_map(rows, fn(row) {
      case row.0 == world_id {
        True -> Ok(row.1)
        False -> Error(Nil)
      }
    }),
  )
}

fn designed_stand_decoder() -> Decoder(#(Int, Row)) {
  use <- place_file.only([
    "world_id", "creature_id", "entity_type", "position", "rotation", "area_id",
    "display_info", "faction1", "faction2", "level", "respawn_time_ms",
    "quest_id", "role", "keep_height", "active_prop_id", "switch",
    "quest_checklist_idx", "hit_radius", "wander", "stand_state", "stand_in",
    "patrol_path_id", "patrol_mode", "patrol_speed", "outfit_info",
  ])
  use world_id <- decode.field("world_id", decode.int)
  use creature_id <- decode.field("creature_id", decode.int)
  use at <- decode.field("position", place_file.point())
  use turn <- decode.field("rotation", place_file.point())
  use area_id <- decode.field("area_id", area())
  use mark <- decode.field("provenance", place_file.mark())
  use keep_height <- decode.optional_field("keep_height", False, decode.bool)
  use prop <- decode.optional_field("active_prop_id", 0, decode.int)
  decode.success(#(
    world_id,
    Row(
      area_id:,
      origin: Designed,
      stand: stand("", creature_id, at, turn, mark, keep_height, prop),
    ),
  ))
}

/// A row's area: 0 is none.
fn area() -> Decoder(Option(Int)) {
  use area <- decode.map(decode.int)
  case area {
    0 -> None
    _ -> Some(area)
  }
}

/// A stand as `tools/import_place` holds one. A file's `rotation` is `[yaw, pitch,
/// roll]` in radians and a stand's yaw is in degrees.
fn stand(
  id: String,
  creature_id: Int,
  at: place_file.Point,
  turn: place_file.Point,
  mark: place_file.Mark,
  keep_height: Bool,
  prop: Int,
) -> Stand {
  let Point(x: yaw, ..) = turn
  Stand(
    id:,
    creature_id: Some(creature_id),
    name: "",
    at:,
    yaw: maths.radians_to_degrees(yaw),
    mark:,
    phase: 0,
    keep_height:,
    prop:,
    open: False,
    faction_ids: [],
  )
}
