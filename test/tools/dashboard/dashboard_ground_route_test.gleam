//// The answer to a request for a ground picture, built by the request's own
//// process from what the cache gives. Expected values are the route's rules: a
//// picture is a 200 PNG, a picture that cannot be had is a 404 with no body, and
//// both carry the sealed headers (`web.sealed`); the log line names the asset and
//// the reason, and the body names no path.

import data/world/terrain_support
import genesis_prime/root/content/terrain as content_terrain
import gleam/erlang/process
import gleam/http/response
import gleam/list
import gleam/string
import root/ask_support
import simplifile
import tools/dashboard/ground_cache
import tools/dashboard/ground_cache_support
import tools/dashboard/ground_route
import tools/dashboard/png_support
import tools/dashboard_support
import tools/log_capture
import tools/open_wait
import tools/owned_test

pub fn the_picture_of_a_listed_asset_is_served_as_a_png_with_the_sealed_headers_test() -> Nil {
  use <- owned_test.run(10_000)
  use folder <- terrain_support.planted_folder(files: [
    #(
      "Western/" <> terrain_support.file_name(row: 64, column: 64),
      terrain_support.flat_file(),
    ),
  ])
  let cache =
    ground_cache_support.started(
      zones: ["Western"],
      make: ground_cache.from_folder(folder),
    )
  let reply =
    ground_route.serve(
      cache:,
      asset: "Western",
      deadline_ms: ask_support.beyond_the_test_ms,
    )
  assert reply.status == 200
  assert response.get_header(reply, "content-type") == Ok("image/png")
  assert response.get_header(reply, "set-cookie") == Error(Nil)
  dashboard_support.assert_sealed(reply, "the picture")
  let assert Ok(decoded) = png_support.decode(png: reply.body)
    as "the body is a PNG file"
  assert decoded.width == 64
  assert decoded.height == 64
}

pub fn a_picture_that_cannot_be_had_is_not_found_with_the_sealed_headers_and_an_answer_that_names_no_path_test() -> Nil {
  use <- owned_test.run(10_000)
  let failing =
    ground_cache_support.started(zones: ["Western"], make: fn(_asset) {
      Error(
        ground_cache.NotRead(content_terrain.FolderUnreadable(
          "/the/terrain/Western",
          simplifile.Enoent,
        )),
      )
    })
  // A process that holds the name and never answers.
  let silent = process.new_name("ground_cache_that_never_answers")
  let silent_pid =
    process.spawn(fn() { process.receive_forever(process.new_subject()) })
  let assert Ok(Nil) = process.register(silent_pid, silent)
    as "the silent process took the name"
  let nobody = process.new_name("ground_cache_nobody_holds")

  // Each row: what happened, the cache asked, the deadline given, and what the
  // log line holds. A deadline of 0 has passed before the ask is sent, so the
  // silent cache gives no answer within it and no clock is read.
  let rows = [
    #(
      "the render failed",
      failing,
      ask_support.beyond_the_test_ms,
      "/the/terrain/Western",
    ),
    #("no answer within the deadline", silent, 0, "no answer"),
    #(
      "no cache registered",
      nobody,
      ask_support.beyond_the_test_ms,
      "not running",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, cache, deadline_ms, line_holds) = row
    let lines = process.new_subject()
    let capture = log_capture.start(from: process.self(), into: lines)
    let reply = ground_route.serve(cache:, asset: "Western", deadline_ms:)
    let #(level, text) =
      open_wait.received(from: lines, what: "the line of " <> what)
    log_capture.stop(capture)
    assert reply.status == 404 as what
    assert reply.body == <<>> as what
    assert response.get_header(reply, "set-cookie") == Error(Nil) as what
    dashboard_support.assert_sealed(reply, what)
    assert level == "warning" as what
    assert string.contains(text, "Western") as what
    assert string.contains(text, line_holds) as what
  })
}
