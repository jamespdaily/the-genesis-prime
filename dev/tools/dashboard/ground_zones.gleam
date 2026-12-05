//// The zones the dashboard can draw: each asset folder of the terrain folder,
//// with the worlds of the client's World table that stand on it.

import genesis_prime/data/language_file.{type LanguageFile}
import genesis_prime/data/table/world.{type World}
import gleam/option.{type Option}
import simplifile

/// One asset folder that holds ground, and the worlds whose asset it is, in
/// the order of the World table; a folder no world stands on has none.
pub type Zone {
  Zone(folder: String, worlds: List(ZoneWorld))
}

/// A world of a zone, with its name for a person.
pub type ZoneWorld {
  ZoneWorld(id: Int, name: String)
}

/// The zones of the folders listed, in the order given: a world with no asset
/// name, or whose folder is not listed, is under no zone.
pub fn of(
  worlds _worlds: List(World),
  folders _folders: List(String),
  language _language: Option(LanguageFile),
) -> List(Zone) {
  []
}

/// The names of the asset folders inside the terrain folder, in order.
pub fn folders(
  terrain_folder _terrain_folder: String,
) -> Result(List(String), simplifile.FileError) {
  Ok([])
}
