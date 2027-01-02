//// The world a route run plays in (`route_bot_support.fill_world`): what the database holds
//// before the content load reads it. Expected values come from these places.
//// - The order is the play server's: the place files, the world database's rows, then the four
////   retail imports (`tools/import_retail_*`), each of which reads the stored stands.
//// - The stands of Creature2 40831 are `priv/places/grimvault.sql`'s, the lifts (Creature2
////   43196) `priv/migrations/0186_lifts.sql`'s and the Calmwater Lightning Chanters
////   (Creature2 34846) `0184_talk_creature_sets.sql`'s.
//// - The planted retail pages copy the names, zones and places of Jabbithole's pages
////   `phagelab-defector-70` and `helix-17`: the Phagelab Defector (Creature2 41977) is one of
////   Grimvault's place file, and Helix (13800) gives quests in Algoroc and has no stored
////   stand, so only the giver import stands the creature.

import data/world/terrain_support
import genesis_prime/platform/step/runtime
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import simplifile
import support/client_tables
import support/content_support
import support/database_support
import support/route_bot_support
import tools/owned_test
import tools/route_world
import unitest

/// A new database filled with the planted world folder and, where `record` names one, a
/// planted record, which is smaller than the retail rows the migrations hold.
fn filled(record record: Result(String, Nil)) -> #(String, List(String)) {
  let database = database_support.new_database(on: database_support.shared())
  let lines =
    route_bot_support.fill_world(
      db: content_support.connect(database:),
      database:,
      world_data: content_support.fixture_folder,
      record:,
      arguments: ["--accept-smaller-read"],
    )
  #(database, lines)
}

/// The source each line begins with, up to its colon.
fn sources(lines: List(String)) -> List(String) {
  list.filter_map(lines, fn(line) {
    case string.split_once(line, ":") {
      Ok(#(source, _)) -> Ok(source)
      Error(Nil) -> Error(Nil)
    }
  })
}

pub fn the_route_world_holds_the_places_and_the_migrations_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let #(database, _) = filled(record: Error(Nil))
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where place = 'grimvault' and creature_id = 40831 and world_id = 1061",
    )
    > 0
    as "a stand of the Grimvault place file"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where creature_id = 43196 and world_id = 1061 and place = ''",
    )
    == 20
    as "the 20 lifts of migration 0186"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where creature_id = 34846 and world_id = 51 and place = ''",
    )
    == 3
    as "the three chanters of migration 0184"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where source = 'world_database'",
    )
    == 27
    as "the planted folder's 27 rows"
}

/// One plain line of `npcs.jsonl`: the fields the four imports' readers ask for, and the tabs.
fn page(
  name name: String,
  zone zone: Int,
  url url: String,
  map map: String,
  x x: Int,
  z z: Int,
  tabs tabs: String,
) -> String {
  "{\"name\":\""
  <> name
  <> "\",\"zone\":"
  <> int.to_string(zone)
  <> ",\"variant\":null,\"url\":\""
  <> url
  <> "\",\"captured\":\"20170915072729\",\"locations\":[{\"map\":\""
  <> map
  <> "\",\"x\":"
  <> int.to_string(x)
  <> ",\"z\":"
  <> int.to_string(z)
  <> "}],\"tabs\":{"
  <> tabs
  <> "}}"
}

/// The planted record: a drop and an auto-attack or special for a creature of a place file, and
/// a list to sell for a creature that only the giver import stands.
fn planted_record() -> String {
  let folder = "build/route_world_record_" <> int.to_string(runtime.unique_id())
  let assert Ok(Nil) = simplifile.create_directory_all(folder)
    as "the planted record's folder"
  let defector =
    page(
      name: "Phagelab Defector",
      zone: 70,
      url: "http://www.jabbithole.com/npcs/phagelab-defector-70",
      map: "Western Grimvault",
      x: -829,
      z: -5331,
      tabs: "\"Drops\":[{\"rows\":[{\"Name\":{\"id\":7447},\"Drop chance\":{\"text\":\"50.00% (5/10)\",\"drops\":5,\"kills\":10}}]}],"
        <> "\"Abilities\":[{\"rows\":[{\"Name\":{\"id\":46405},\"Tier\":\"0\"},{\"Name\":{\"id\":28693},\"Tier\":\"0\"},{\"Name\":{\"id\":28694},\"Tier\":\"0\"}]}]",
    )
  let helix =
    page(
      name: "Helix",
      zone: 17,
      url: "http://www.jabbithole.com/npcs/helix-17",
      map: "Algoroc",
      x: 4198,
      z: -3989,
      tabs: "\"Sells\":[{\"rows\":[{\"Name\":{\"id\":7447},\"Cost\":{\"copper\":1}}]}]",
    )
  let assert Ok(Nil) =
    simplifile.write(folder <> "/npcs.jsonl", defector <> "\n" <> helix <> "\n")
    as "the planted record"
  folder
}

pub fn the_route_world_runs_the_imports_in_the_play_servers_order_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use <- unitest.guard(
    client_tables.present() && terrain_support.real_folder_present(),
  )
  let #(database, lines) = filled(record: Ok(planted_record()))
  assert sources(lines)
    == [
      "place files", "migrations", "world database", "retail quest givers",
      "retail attacks", "retail drop lists", "retail vendors",
    ]
    as { "a line for each source, in order: " <> string.inspect(lines) }
  assert content_support.count(
      database:,
      sql: "select count(*) from creature_drop_list where creature_id = 41977 and source = 'retail_record'",
    )
    == 1
    as "a creature of a place file gets its drop list"
  assert content_support.count(
      database:,
      sql: "select (select count(*) from creature_auto_attack where creature_id = 41977 and import_id is not null) + (select count(*) from creature_special where creature_id = 41977 and import_id is not null)",
    )
    > 0
    as "and its attacks"
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where creature_id = 13800 and world_id = 51 and source = 'retail_record' and import_id is not null",
    )
    > 0
    as "the giver import stands Helix"
  assert content_support.count(
      database:,
      sql: "select count(*) from vendor where creature_id = 13800 and source = 'retail_record'",
    )
    == 1
    as "the vendor import, run after it, gives the stand its list"
}

pub fn a_route_world_without_the_retail_record_says_so_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let folder = "build/no_record_" <> int.to_string(runtime.unique_id())
  let #(database, lines) = filled(record: Ok(folder))
  assert sources(lines) == ["place files", "migrations", "world database"]
    as { "no line of a retail source: " <> string.inspect(lines) }
  assert list.any(lines, string.starts_with(_, "no retail record"))
    as { "a line that says so: " <> string.inspect(lines) }
  assert content_support.count(
      database:,
      sql: "select count(*) from spawn where source = 'world_database'",
    )
    == 27
    as "the run goes on with the rest"
}

pub fn done_and_only_are_read_and_told_as_stand_ins_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(asked) =
    route_world.asked([
      "--creation", "477", "--leg", "377", "--level", "45", "--done", "7374",
      "--only", "7375,7376", "--quests", "4",
    ])
  assert asked.done == [7374]
  assert asked.only == Some([7375, 7376])
  assert asked.quests == Some(4)
  assert route_world.stand_ins(asked)
    == [
      "stand-in: quest 7374 marked done before the start",
      "stand-in: only quests 7375, 7376 are taken up",
    ]
  assert result.is_error(
    route_world.asked(["--creation", "477", "--only", "7375,x"]),
  )
  let assert Ok(plain) = route_world.asked(["--creation", "477"])
  assert route_world.stand_ins(plain) == []
}

pub fn the_result_argument_names_the_file_of_the_line_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(asked) =
    route_world.asked(["--creation", "477", "--result", "folder/477_46.part"])
  assert asked.result == Some("folder/477_46.part")
  let assert Ok(plain) = route_world.asked(["--creation", "477"])
  assert plain.result == None
}
