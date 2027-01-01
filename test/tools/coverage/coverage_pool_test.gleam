//// The play database's rows of the coverage report, read in one pool (`tools/coverage`'s `main` opens it
//// once and hands it to each section). Expected values come from these places.
//// - A Postgres server refuses a connection past its limit ("too many clients already"), and the pool of the
////   server's settings (`genesis_prime.pool_settings`) holds 10 connections open for as long as it lives, so
////   a run that opens a pool for each of its nine database sections asks for 90.
//// - Each section's text is the line its own code prints for what the planted rows hold (the row's doc in
////   `tools/coverage/*`); a section given a pool that failed says the play database is needed, in its own
////   words.
//// - The seeded rows are the migrations': 27 spawns of creature 73465 in world 3460 (0008) and the Coldburrow
////   Xenobreeder 36884 in world 426 with its drop list (0072), and the 96 rows of World 1336 (0102) and its 11 doors (0107),
////   and the exit pad of a plot in World 1229 (0103).
//// - A count that grows with the migrations' spawns or the committed quests is not written here: the route
////   line's total is counted in the planted database, and the loot, virtual-item and both placement lines are read
////   up to a count: a migration that stands one creature in a world opens that world's markers.

import envoy
import genesis_prime
import genesis_prime/data/table/loader/store
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_tables
import support/content_support
import support/database_support
import support/retail_giver_support as giver
import support/whole_data
import tools/coverage
import tools/coverage/creature_set_reach
import tools/coverage/loot
import tools/coverage/play_row.{type Pool}
import tools/coverage/route
import tools/dev_database
import tools/owned_test
import unitest

/// A section of the report that reads the play database: its name, the start of the text it gives for a pool
/// that failed, a line it gives for the rows `planted` makes (`sections` is given how many spawns those hold),
/// and how it is run on a pool.
type Section {
  Section(
    name: String,
    needs: String,
    reads: String,
    run: fn(Pool, store.Tables) -> String,
  )
}

fn sections(spawns spawns: Int) -> List(Section) {
  [
    Section(
      name: "loot",
      needs: "The loot coverage needs the play database: ",
      // The 2 are creature 73465 (planted) and the Xenobreeder 36884 (0072). The count of
      // fighting creatures after them grows with each dungeon's solo kinds, so it is not read.
      reads: "Loot: 2 of ",
      run: fn(pool, tables) { loot.report(tables:, pool:) },
    ),
    Section(
      name: "route",
      needs: "The route coverage needs the play database: ",
      // The planted walker, and the lifts of World 1061 (0186).
      reads: "Routes: 21 of "
        <> int.to_string(spawns)
        <> " spawns have a route, 1 of them walk, 20 are platforms, 0 are left out",
      run: fn(pool, _) { route.report(pool:) },
    ),
    Section(
      name: "creature set",
      needs: "The creature set coverage needs the play database: ",
      // The count after it grows with the fixture's kill objectives, so it is not read.
      reads: "served by a seeded creature 0, unreached ",
      run: fn(pool, tables) { creature_set_reach.measure(tables:, pool:) },
    ),
    Section(
      name: "tooltip list",
      needs: "The tooltip list needs the play database: ",
      reads: "The tooltip list needs Proxies the load takes: ",
      run: fn(pool, tables) {
        case coverage.named_by_tooltips(tables:, pool:) {
          Ok(#(count, _)) -> count
          Error(why) -> coverage.describe_named_failure(why)
        }
      },
    ),
    Section(
      name: "spawn",
      needs: "The spawn coverage needs the play database: ",
      reads: "- world 3460: 27 spawns start;",
      run: fn(pool, tables) { coverage.spawn_coverage(tables:, pool:) },
    ),
    Section(
      name: "collect placement",
      needs: "The collect placement needs the play database: ",
      reads: "- a creature stands at a marker, placed: ",
      run: fn(pool, tables) {
        coverage.collect_placement_coverage(tables:, pool:)
      },
    ),
    Section(
      name: "receiver placement",
      needs: "The receiver placement needs the play database: ",
      reads: "- a creature stands at the circle, placed: ",
      run: fn(pool, tables) {
        coverage.receiver_placement_coverage(tables:, pool:)
      },
    ),
    Section(
      name: "virtual item",
      needs: "The virtual-item measure needs the play database: ",
      reads: "- no creature of its reward pane has a stored spawn row, here or in another unlinked virtual-item slot of the quest: ",
      run: fn(pool, tables) { coverage.virtual_pane_coverage(tables:, pool:) },
    ),
    Section(
      name: "quest giver",
      needs: "The quest giver measure needs the play database: ",
      reads: "- the giver stands at the retail page's position: 1 quests",
      run: fn(pool, _) {
        coverage.giver_standing_coverage(pool:, record: fn() {
          let scene = giver.inputs()
          let text = giver.file(pages: scene.pages)
          Ok(coverage.GiverRecord(
            text:,
            file: giver.page_file,
            file_size: giver.size_reader(text:),
            context: giver.context(inputs: scene),
          ))
        })
      },
    ),
  ]
}

/// A database of the test's own with the seeded rows and these: a drop list for creature 73465, a route for
/// one of its spawns, no creature_set row, the stored row of the quest giver scene, and a server_proxy row of a
/// spell no plan holds.
fn planted() -> String {
  let database = giver.planted()
  content_support.change(
    database:,
    sql: "insert into creature_drop_list (creature_id, kills, page_url, captured, source) values (73465, 20, 'u', '20170902095552', 'server_choice');
insert into spawn_route (spawn_id, spline_id, mode, speed, offset_x, offset_y, offset_z) select id, 1, 1, 5, 0, 0, 0 from spawn where creature_id = 73465 limit 1;
delete from creature_set;
insert into server_proxy (spell4_base_id, phase, spell4_id, source) values (999999, 1, 1, 'server_choice');",
  )
  database
}

pub fn a_database_section_reads_the_pool_it_is_given_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["coverage"])
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let database = planted()
  let tables = character_tables.content_tables()
  let given = Ok(content_support.connect(database:))
  let failed = Error(dev_database.DatabaseDown)
  list.each(sections(spawns: spawns_in(database)), fn(section) {
    let read = section.run(given, tables)
    assert string.contains(read, section.reads)
      as {
        section.name
        <> " reports from the rows of the pool it is given: "
        <> read
      }
    let refused = section.run(failed, tables)
    assert string.starts_with(refused, section.needs)
      as { section.name <> " says it needs the play database: " <> refused }
    assert string.contains(refused, "the database could not be reached")
      as { section.name <> " gives the failure's own sentence" }
  })
  Nil
}

pub fn the_coverage_run_holds_one_pool_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["coverage"])
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let database = planted()
  let tables = character_tables.content_tables()
  use <- with_play_database(database)
  // What `tools/coverage`'s `main` does: one pool, made from the environment.
  let pool = dev_database.connect()
  list.each(sections(spawns: spawns_in(database)), fn(section) {
    let read = section.run(pool, tables)
    assert string.contains(read, section.reads)
      as { section.name <> " read the pool's rows: " <> read }
  })
  let held =
    content_support.count(
      database: "postgres",
      sql: "select count(*) from pg_stat_activity where datname = '"
        <> database
        <> "'",
    )
  assert held > 0 as "the pool is open on the test database"
  assert held <= genesis_prime.pool_settings.pool_size
    as {
      "the run holds "
      <> int.to_string(held)
      <> " connections to the database, more than the pool's "
      <> int.to_string(genesis_prime.pool_settings.pool_size)
    }
  Nil
}

fn spawns_in(database: String) -> Int {
  content_support.count(database:, sql: "select count(*) from spawn")
}

/// Runs `body` with the environment that points the server's pool (`genesis_prime.pool`) at the database, and
/// puts the variables back as they were after it.
fn with_play_database(database: String, body: fn() -> a) -> a {
  let settings = database_support.settings()
  let names = ["PGHOST", "PGPORT", "PGUSER", "PGPASSWORD", "PGDATABASE"]
  let before = list.map(names, fn(name) { #(name, envoy.get(name)) })
  envoy.set("PGHOST", settings.tcp_host)
  envoy.set("PGPORT", int.to_string(settings.port))
  envoy.set("PGUSER", settings.user)
  case settings.password {
    Some(password) -> envoy.set("PGPASSWORD", password)
    None -> envoy.unset("PGPASSWORD")
  }
  envoy.set("PGDATABASE", database)
  let result = body()
  list.each(before, fn(entry) {
    case entry.1 {
      Ok(value) -> envoy.set(entry.0, value)
      Error(Nil) -> envoy.unset(entry.0)
    }
  })
  result
}
