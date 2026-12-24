//// The cache of the ground pictures, run as its own named process. Expected
//// values are the cache's rules: an asset's picture is made once however it is
//// first asked for and kept, a failure is kept and answered like a picture, an
//// asset outside the zone list is refused without a render, a name nobody holds
//// answers `CacheUnavailable` and never crashes the asker, and a restarted cache
//// answers by the same name with an empty memory. The failures of a read are the
//// values of `content_terrain.ReadError`, written out in full, and a file is the
//// 184,864 bytes of a ground file or `NotAGroundFile`.

import data/world/terrain_support
import exception
import genesis_prime/data/table/world
import genesis_prime/root/content/terrain as content_terrain
import gleam/erlang/process
import gleam/float
import gleam/otp/factory_supervisor
import gleam/otp/static_supervisor
import gleam/result
import root/ask_support
import simplifile
import support/already_there
import support/event_wait
import support/fixture_tables
import tools/dashboard
import tools/dashboard/ground_cache
import tools/dashboard/ground_cache_support
import tools/dashboard/ground_picture
import tools/dashboard/map
import tools/dashboard/png_support
import tools/dashboard/socket
import tools/dashboard_support
import tools/owned_test
import unitest

pub fn the_cache_makes_an_assets_picture_once_whichever_message_asks_first_and_answers_the_next_ask_from_memory_test() -> Nil {
  use <- owned_test.run(5000)
  let renders = process.new_subject()
  let cache =
    ground_cache_support.started(
      zones: ["Western", "NewCentral", "Alizar", "Whitevale"],
      make: ground_cache_support.counting(renders:),
    )
  let figures = ground_cache_support.figures()

  // PictureOf twice: the second ask is answered from memory.
  assert ground_cache_support.picture_of(cache:, asset: "Western")
    == Ok(<<"Western":utf8>>)
  assert ground_cache_support.picture_of(cache:, asset: "Western")
    == Ok(<<"Western":utf8>>)

  // About, then PictureOf: the figures' ask made the picture the next one takes.
  assert ground_cache_support.figures_of(cache:, asset: "NewCentral")
    == Ok(figures)
  assert ground_cache_support.picture_of(cache:, asset: "NewCentral")
    == Ok(<<"NewCentral":utf8>>)

  // PictureOf, then About.
  assert ground_cache_support.picture_of(cache:, asset: "Alizar")
    == Ok(<<"Alizar":utf8>>)
  assert ground_cache_support.figures_of(cache:, asset: "Alizar") == Ok(figures)

  // About twice.
  assert ground_cache_support.figures_of(cache:, asset: "Whitevale")
    == Ok(figures)
  assert ground_cache_support.figures_of(cache:, asset: "Whitevale")
    == Ok(figures)

  // One render for each asset, in the order the assets were first asked for.
  assert already_there.drained(
      renders,
      because: "the cache sends a render's signal before the answer this test has already taken",
    )
    == ["Western", "NewCentral", "Alizar", "Whitevale"]
}

pub fn the_cache_answers_a_failed_asset_with_the_failure_and_still_serves_the_others_test() -> Nil {
  use <- owned_test.run(10_000)
  let cut_name = terrain_support.file_name(row: 64, column: 64)
  use folder <- terrain_support.planted_folder(files: [
    #("Good/" <> cut_name, terrain_support.flat_file()),
    // A file of 3 bytes and not of 184,864.
    #("Cut/" <> cut_name, <<1, 2, 3>>),
    // A folder that holds no `.heights` file.
    #("Empty/notes.txt", <<"no ground here":utf8>>),
  ])
  let cache =
    ground_cache_support.started(
      zones: ["Good", "Missing", "Cut", "Empty"],
      make: ground_cache.from_folder(folder),
    )
  let unreadable =
    ground_cache.NotRead(content_terrain.FolderUnreadable(
      folder <> "/Missing",
      simplifile.Enoent,
    ))
  let cut =
    ground_cache.NotRead(content_terrain.NotAGroundFile(
      folder <> "/Cut/" <> cut_name,
    ))
  let no_area = ground_cache.NoGround(ground_picture.NoArea)

  // Each failure comes by both messages, and again from memory.
  let rows = [
    #("a folder that cannot be read", "Missing", unreadable),
    #("a file cut short", "Cut", cut),
    #("a folder with no area file", "Empty", no_area),
  ]
  assert_each_failure(cache, rows)
  assert_each_failure(cache, rows)

  // The asset that is whole is still served after the failures.
  let assert Ok(file) = ground_cache_support.picture_of(cache:, asset: "Good")
  let assert Ok(decoded) = png_support.decode(png: file)
  assert decoded.width == 64
  assert decoded.height == 64
  let assert Ok(figures) =
    ground_cache_support.figures_of(cache:, asset: "Good")
  let flat = terrain_support.height(raw: terrain_support.flat_raw)
  assert float.loosely_equals(figures.lowest, flat, tolerating: 0.000001)
  assert float.loosely_equals(figures.highest, flat, tolerating: 0.000001)
  assert figures.width == 64
  assert figures.height == 64
}

fn assert_each_failure(
  cache: process.Name(ground_cache.Message),
  rows: List(#(String, String, ground_cache.Failure)),
) -> Nil {
  case rows {
    [] -> Nil
    [#(what, asset, failure), ..rest] -> {
      assert ground_cache_support.picture_of(cache:, asset:) == Error(failure)
        as what
      assert ground_cache_support.figures_of(cache:, asset:) == Error(failure)
        as what
      assert_each_failure(cache, rest)
    }
  }
}

pub fn an_asset_that_is_not_in_the_zone_list_is_refused_by_the_cache_and_never_rendered_test() -> Nil {
  use <- owned_test.run(5000)
  let renders = process.new_subject()
  let cache =
    ground_cache_support.started(
      zones: ["Western"],
      make: ground_cache_support.counting(renders:),
    )
  // An asset that is not listed, and one that spells a listed one another way.
  let rows = [
    #("an asset that is not listed", "Nowhere"),
    #("another case", "western"),
    #("a path out of the folder", "../Western"),
    #("no name", ""),
  ]
  assert_each_refused(cache, rows)
  already_there.nothing(
    renders,
    because: "the cache sends a render's signal before the answer this test has already taken",
  )
}

fn assert_each_refused(
  cache: process.Name(ground_cache.Message),
  rows: List(#(String, String)),
) -> Nil {
  case rows {
    [] -> Nil
    [#(what, asset), ..rest] -> {
      assert ground_cache_support.picture_of(cache:, asset:)
        == Error(ground_cache.NotServed)
        as what
      assert ground_cache_support.figures_of(cache:, asset:)
        == Error(ground_cache.NotServed)
        as what
      assert_each_refused(cache, rest)
    }
  }
}

pub fn asking_a_cache_nobody_holds_gives_unavailable_and_does_not_crash_the_asker_test() -> Nil {
  use <- owned_test.run(5000)
  // A name no process was given: `process.send` to it would assert.
  let nobody = process.new_name("ground_cache_nobody_holds")
  assert ground_cache_support.picture_of(cache: nobody, asset: "Western")
    == Error(ground_cache.CacheUnavailable)
  let reply = process.new_subject()
  ground_cache.about(cache: nobody, asset: "Western", reply:)
  assert already_there.message(
      reply,
      because: "`about` answers an unregistered name in the asker's own process before it returns",
    )
    == Error(ground_cache.CacheUnavailable)
}

pub fn a_restarted_cache_answers_by_the_same_name_with_an_empty_memory_test() -> Nil {
  use <- owned_test.run(10_000)
  let renders = process.new_subject()
  let name = process.new_name("ground_cache_to_restart")
  let assert Ok(tree) =
    static_supervisor.new(static_supervisor.OneForOne)
    |> static_supervisor.add(ground_cache.supervised(
      settings: ground_cache.Settings(
        zones: ["Western"],
        make: ground_cache_support.counting(renders:),
      ),
      name:,
    ))
    |> static_supervisor.start
    as "the cache started"
  process.unlink(tree.pid)
  ask_support.guard(tree.pid)

  assert ground_cache_support.picture_of(cache: name, asset: "Western")
    == Ok(<<"Western":utf8>>)
  let assert Ok(old) = process.named(name)
  process.kill(old)
  let new = ask_support.await_new_pid(name:, not: old)
  assert new != old

  // The memory went with the old process: the same asset is made again.
  assert ground_cache_support.picture_of(cache: name, asset: "Western")
    == Ok(<<"Western":utf8>>)
  assert already_there.drained(
      renders,
      because: "the cache sends a render's signal before the answer this test has already taken",
    )
    == ["Western", "Western"]
}

pub fn a_cache_restart_ends_the_map_runtimes_and_the_dashboard_starts_the_cache_first_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("real_process")
  use home <- dashboard_support.with_home
  use folder <- terrain_support.planted_folder(files: [
    #(
      "Protopia/" <> terrain_support.file_name(row: 64, column: 64),
      terrain_support.flat_file(),
    ),
  ])
  let settings =
    dashboard.Settings(
      ..dashboard_support.settings(home),
      terrain_folder: folder,
      worlds: world.all(fixture_tables.shared()),
    )
  let assert Ok(running) = dashboard.start(settings)
    as "the dashboard did not start"

  // An ask by the name the dashboard holds gets the picture of a listed asset.
  let assert Ok(file) =
    ground_cache_support.picture_of(
      cache: running.ground_cache,
      asset: "Protopia",
    )
    as "the cache the dashboard started answers by its name"
  let assert Ok(decoded) = png_support.decode(png: file)
  assert decoded.width == 64

  // A Map runtime that the cache's death ends, as the poller's ends the
  // Overview's.
  let start =
    map.Start(
      zones: running.zones,
      cache: running.ground_cache,
      deadline_ms: ask_support.beyond_the_test_ms,
    )
  let assert Ok(runtime) =
    factory_supervisor.start_child(running.map_runtimes, start)
    as "a Map runtime started"
  let ended = process.monitor(runtime.pid)
  let assert Ok(cache_pid) = process.named(running.ground_cache)
  process.kill(cache_pid)
  let _reason =
    ask_support.ended(
      watched: ended,
      what: "the Map runtime to end with the cache's restart",
    )
  let restarted =
    ask_support.await_new_pid(name: running.ground_cache, not: cache_pid)

  // The factory is after the cache, so its own death leaves the cache alone.
  dashboard_support.kill_factory(running.map_runtimes)
  event_wait.until("the rebuilt factory to start a runtime", fn() {
    started_a_runtime(running.map_runtimes, start)
  })
  assert process.named(running.ground_cache) == Ok(restarted)
  assert result.is_ok(ground_cache_support.picture_of(
    cache: running.ground_cache,
    asset: "Protopia",
  ))
    as "the cache answers after both rebuilds"
}

/// Whether the factory started a runtime: it did not while it is being rebuilt,
/// when the ask of it exits instead of answering.
fn started_a_runtime(
  runtimes: socket.Runtimes(map.Start, map.Message),
  start: map.Start,
) -> Bool {
  exception.rescue(fn() { factory_supervisor.start_child(runtimes, start) })
  |> result.map(result.is_ok)
  |> result.unwrap(or: False)
}
