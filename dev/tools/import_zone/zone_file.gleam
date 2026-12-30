//// bezgelor's two files that hold the stands of an open-world zone, read into the
//// stands `tools/import_place` grades: `creature_spawns_jabbithole.json` (the retail
//// sightings grouped into places) and `designed_spawns.json` (stands bezgelor worked
//// out). Every key of a file is one this reader knows, or the file is refused.

import tools/import_place/place_file.{type Refusal, type Stand, Refusal}

/// The file a stand comes from: the sightings (first) or the worked-out ones.
pub type Origin {
  Captured
  Designed
}

/// One stand of a file.
pub type Row {
  Row(origin: Origin, stand: Stand)
}

/// The stands of the world in the sightings file's text.
pub fn captured(
  file file: String,
  text _text: String,
  world_id _world_id: Int,
) -> Result(List(Row), Refusal) {
  Error(Refusal(file:, field: "", why: "not read"))
}

/// The stands of the world in the worked-out file's text.
pub fn designed(
  file file: String,
  text _text: String,
  world_id _world_id: Int,
) -> Result(List(Row), Refusal) {
  Error(Refusal(file:, field: "", why: "not read"))
}
