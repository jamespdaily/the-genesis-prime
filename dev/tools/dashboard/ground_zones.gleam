//// The zones the dashboard can draw: each asset folder of the terrain folder,
//// with the worlds of the client's World table that stand on it.

import genesis_prime/data/language_file.{type LanguageFile}
import genesis_prime/data/table/world.{type World}
import genesis_prime/root/content/terrain as content_terrain
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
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
/// name, or whose folder is not listed, is under no zone. A world's asset is the
/// part of its asset path after the last backslash (`content_terrain.asset`). The
/// language file's refusal of a damaged entry is returned, not hidden.
pub fn of(
  worlds worlds: List(World),
  folders folders: List(String),
  language language: Option(LanguageFile),
) -> Result(List(Zone), language_file.Refusal) {
  list.try_map(folders, fn(folder) {
    worlds
    |> list.filter(fn(each) { content_terrain.asset(world: each) == folder })
    |> list.try_map(fn(each) { zone_world(each, language) })
    |> result.map(fn(worlds) { Zone(folder:, worlds:) })
  })
}

/// A world with its name: the language file's text of `localizedTextIdName`, or
/// `World <id>` where the row names no text (id 0), the file holds none, or there
/// is no file. A damaged entry is a refusal.
fn zone_world(
  world: World,
  language: Option(LanguageFile),
) -> Result(ZoneWorld, language_file.Refusal) {
  use text <- result.map(case language, world.localized_text_id_name {
    Some(file), text_id if text_id != 0 -> language_file.text(file:, text_id:)
    _, _ -> Ok(None)
  })
  ZoneWorld(id: world.id, name: case text {
    Some(name) -> name
    None -> "World " <> int.to_string(world.id)
  })
}

/// The names of the asset folders inside the terrain folder, in order: the
/// folders only, so the extractor's `state.json` beside them is not one.
pub fn folders(
  terrain_folder terrain_folder: String,
) -> Result(List(String), simplifile.FileError) {
  use names <- result.try(simplifile.read_directory(terrain_folder))
  list.try_fold(names, [], fn(kept, name) {
    use is_folder <- result.map(simplifile.is_directory(
      terrain_folder <> "/" <> name,
    ))
    case is_folder {
      True -> [name, ..kept]
      False -> kept
    }
  })
  |> result.map(list.sort(_, string.compare))
}
