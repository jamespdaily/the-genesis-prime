//// The server's equip string for one profile: one character of `tools/equip_digit` for each item
//// id from 1 to the last Item2 id, for the character a session pins.
////
//// ```
//// gleam run -m tools/equip_string -- <faction> <class> <level>
//// ```
////
//// ```
//// profile ─▶ the pinned character (race 1, path 0, gender 0, nothing held)
////         ─▶ wearer.of, the builder the connection's equip and turn-in checks use
////         ─▶ the digit of each id 1..last Item2 id
////         ─▶ one line: <race> <gender> <faction> <class> <level> <digits>
//// ```
////
//// - **The pinned character** is what `session.sh --equip` forces in the run's database copy, so
////   the add-on's answers and this string describe one character: Human, the profile's faction,
////   class and level, path 0, male, no items, no tradeskills, no achievements, no quests. The
////   line names its race and gender, which the verdict compares with the ones the client reports.
//// - **The place** is the origin of the training world's zone 0 (`start_place.training_world`):
////   the checks read the player's world and zone only for a prerequisite of that kind, and
////   `session_character.py plan-equip` stands the played character there.
//// - **The range** is the add-on's: 1 to the last Item2 id (it reads the table header's count).
//// - **A profile the tables cannot describe** (a class with no Class row, or no loadout for the
////   class and faction) has no string: the tool prints why on standard error and exits 1. A bad
////   argument exits 2; the tables not loading exits 3.

import argv
import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/character/item/wearer
import genesis_prime/data/table/class
import genesis_prime/data/table/id.{ClassId, RaceId}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/platform/store/store
import genesis_prime/root/table_loader/server_table
import genesis_prime/shared/item/loadout
import gleam/int
import gleam/io
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import tools/dev_exit
import tools/equip_digit
import tools/table_folder

/// The profile of a pinned character: its faction, class and level.
pub type Profile {
  Profile(faction_id: Int, class_id: Int, level: Int)
}

/// Why a profile has no string.
pub type ProfileError {
  /// The Class table has no row for the class.
  UnknownClass(class_id: Int)
  /// No CharacterCreation row gives the class and faction a loadout.
  NoLoadout(class_id: Int, faction_id: Int)
  /// The place of the training world is refused: `start_place.place` takes no world 0.
  NoPlace
}

/// The race of the pinned character: Human, which every class and both factions have.
const pinned_race = 1

/// The gender of the pinned character: male (0).
const pinned_gender = 0

/// The character the profile pins: Human, male, path 0, with the profile's faction, class and
/// level, and no place of its own (the place is given to the builder).
fn character_of(profile: Profile) -> store.Character {
  store.Character(
    character_id: store.character_id(1),
    name: "Equip Profile",
    gender: pinned_gender,
    race_id: RaceId(pinned_race),
    class_id: ClassId(profile.class_id),
    faction_id: profile.faction_id,
    level: profile.level,
    path: 0,
    place: option.None,
    look: [],
    bones: [],
    naming: store.NameStands,
  )
}

/// The place the pinned character stands at: the origin of the training world.
fn place() -> Result(start_place.Place, ProfileError) {
  start_place.place(
    world_id: start_place.training_world,
    world_zone_id: 0,
    x: 0.0,
    y: 0.0,
    z: 0.0,
    facing: start_place.unturned,
  )
  |> result.replace_error(NoPlace)
}

/// The wearer of the profile's character, built by the shared builder from what the character
/// holds (nothing) and its class's loadout.
pub fn wearer_of(
  tables tables: table_store.Tables,
  profile profile: Profile,
) -> Result(Wearer, ProfileError) {
  use _ <- result.try(
    class.get(tables:, id: ClassId(profile.class_id))
    |> result.replace_error(UnknownClass(class_id: profile.class_id)),
  )
  use held_loadout <- result.try(
    loadout.of(
      tables:,
      class_id: ClassId(profile.class_id),
      faction_id: profile.faction_id,
    )
    |> result.replace_error(NoLoadout(
      class_id: profile.class_id,
      faction_id: profile.faction_id,
    )),
  )
  use place <- result.map(place())
  let loaded = character_of(profile)
  wearer.of(
    tables:,
    faction_id: loaded.faction_id,
    level: loaded.level,
    race_id: loaded.race_id,
    class_id: loaded.class_id,
    path: loaded.path,
    gender: loaded.gender,
    world_id: start_place.world_id(place),
    zone: start_place.world_zone_id(place),
    checker: wearer.checker_of(
      tables:,
      level: loaded.level,
      items: [],
      house_item: False,
      tradeskills: [],
      achievements: [],
      loadout: held_loadout,
    ),
  )
}

/// The last id of the Item2 table, which is where the add-on's sweep ends.
pub fn last_id(tables: table_store.Tables) -> Int {
  list.fold(item2.all(tables), 0, fn(last, row) { int.max(last, row.id) })
}

/// The ids the add-on sweeps: 1 to the last Item2 id.
pub fn ids(tables: table_store.Tables) -> List(Int) {
  int.range(from: last_id(tables), to: 0, with: [], run: list.prepend)
}

/// The string of the profile: the digit of each id from 1 to the last Item2 id.
pub fn string_of(
  tables tables: table_store.Tables,
  profile profile: Profile,
) -> Result(String, ProfileError) {
  use wearer <- result.map(wearer_of(tables:, profile:))
  ids(tables)
  |> list.map(fn(item2_id) { equip_digit.digit_of(tables:, item2_id:, wearer:) })
  |> string.concat
}

/// Why a profile has no string, in a sentence.
pub fn describe(error error: ProfileError) -> String {
  case error {
    UnknownClass(class_id:) ->
      "the Class table has no row for class " <> int.to_string(class_id)
    NoLoadout(class_id:, faction_id:) ->
      "no CharacterCreation row gives class "
      <> int.to_string(class_id)
      <> " and faction "
      <> int.to_string(faction_id)
      <> " a loadout"
    NoPlace -> "world 0 is no place"
  }
}

/// The profile the arguments name: faction, class and level, each a whole number.
fn profile_of(arguments: List(String)) -> Result(Profile, Nil) {
  case list.try_map(arguments, int.parse) {
    Ok([faction_id, class_id, level]) ->
      Ok(Profile(faction_id:, class_id:, level:))
    _ -> Error(Nil)
  }
}

/// Why the tool stops: the text for standard error and the exit status.
type Failure {
  Failure(status: Int, text: String)
}

/// The line the tool prints: the pinned character's race, gender, faction, class and level,
/// then the string.
fn line_of(profile profile: Profile, text text: String) -> String {
  [
    pinned_race,
    pinned_gender,
    profile.faction_id,
    profile.class_id,
    profile.level,
  ]
  |> list.map(int.to_string)
  |> list.append([text])
  |> string.join(" ")
}

fn run(
  arguments arguments: List(String),
  folder folder: String,
) -> Result(String, Failure) {
  use profile <- result.try(
    profile_of(arguments)
    |> result.replace_error(Failure(
      status: 2,
      text: "usage: gleam run -m tools/equip_string -- <faction> <class> <level>",
    )),
  )
  use tables <- result.try(
    server_table.read(from: folder)
    |> result.map_error(fn(error) {
      Failure(
        status: 3,
        text: "the client's tables did not load from "
          <> folder
          <> ": "
          <> table_store.describe(error)
          <> "; run python3.13 -I scripts/setup/extract_tables.py",
      )
    }),
  )
  string_of(tables:, profile:)
  |> result.map(line_of(profile:, text: _))
  |> result.map_error(fn(error) { Failure(status: 1, text: describe(error:)) })
}

pub fn main() -> Nil {
  case run(arguments: argv.load().arguments, folder: table_folder.path()) {
    Ok(line) -> {
      io.println(line)
      dev_exit.halt(0)
    }
    Error(Failure(status:, text:)) -> {
      io.println_error(text)
      dev_exit.halt(status)
    }
  }
}
