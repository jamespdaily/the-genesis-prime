//// The Map page, read as the rule it follows and the HTML text its runtime
//// renders. Expected values are the page's rules: the zones are listed with their
//// worlds and the first one is chosen; the chosen zone's picture is a mask in the
//// data colour whose address is relative to the document; a choice asks again and
//// drops the picture; an answer or a deadline for a zone that is no longer
//// chosen is dropped; a zone whose picture cannot be had says why, never a blank
//// frame; and a runtime keeps the answer a cache gives the moment the page joins.

import genesis_prime/root/content/terrain as content_terrain
import gleam/erlang/process
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import lustre
import lustre/element
import lustre/server_component
import root/ask_support
import simplifile
import tools/dashboard/ground_cache.{Figures}
import tools/dashboard/ground_cache_support
import tools/dashboard/ground_picture
import tools/dashboard/ground_zones.{type Zone, Zone, ZoneWorld}
import tools/dashboard/map
import tools/dashboard/png
import tools/dashboard_support
import tools/open_wait
import tools/owned_test

/// What a runtime of the page starts with, for a rule or a view that asks no
/// cache: the name is one no process holds.
fn start_of(zones: List(Zone)) -> map.Start {
  map.Start(
    zones:,
    cache: process.new_name("map_test_cache_nobody_holds"),
    deadline_ms: ask_support.beyond_the_test_ms,
  )
}

/// The figures of a picture 512 pixels wide and 448 high.
fn wide() -> ground_cache.Figures {
  Figures(lowest: -1122.1, highest: 897.2, width: 512, height: 448)
}

/// The model after the page's start.
fn begun(zones: List(Zone)) -> map.Model {
  let #(model, _actions) = map.begin(start_of(zones))
  model
}

/// The model after the page was told `message`.
fn told(model: map.Model, message: map.Message) -> map.Model {
  let #(model, _actions) = map.decide(model, message)
  model
}

fn html_of(model: map.Model) -> String {
  element.to_string(map.view(model))
}

pub fn the_map_page_lists_each_zone_and_draws_the_first_one_through_a_mask_of_the_data_role_test() -> Nil {
  use <- owned_test.run(5000)
  let western =
    Zone("Western", [ZoneWorld(1, "Alizar"), ZoneWorld(2, "Deradune")])
  let rows = [
    #(
      "several zones",
      dashboard_support.zones(),
      "Western",
      "mask-image:url(ground/Western.png)",
    ),
    #("one zone", [western], "Western", "mask-image:url(ground/Western.png)"),
    #(
      "a folder whose name needs encoding",
      [Zone("Old Town", [ZoneWorld(4, "Old Town")])],
      "Old Town",
      "mask-image:url(ground/Old%20Town.png)",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, zones, first, mask) = row
    let model = begun(zones)
    assert model.chosen == Some(first) as what
    let html = html_of(told(model, map.AboutAnswered(first, Ok(wide()))))
    assert string.contains(html, mask) as what
    assert string.contains(html, "background:var(--data)") as what
    assert string.contains(html, "aspect-ratio:512 / 448") as what
    // The address is relative to the document, which is under the key's prefix.
    assert !string.contains(html, "url(/") as what
    // Every zone is listed with its worlds; only the first is drawn.
    list.each(zones, fn(zone) {
      assert string.contains(html, zone.folder) as what
      list.each(zone.worlds, fn(world) {
        assert string.contains(html, world.name) as what
      })
    })
    assert count(html, "mask-image") == 1 as what
  })

  // No zone: the page says there is no ground and draws no frame.
  let nothing = begun([])
  assert nothing.chosen == None
  let html = html_of(nothing)
  assert string.contains(html, "no ground") as "the empty list is said"
  assert !string.contains(html, "mask-image")
  assert !string.contains(html, "class=\"ground\"")
  assert map.decide(nothing, map.Chose("Western")) == #(nothing, [])
    as "a choice with no zone listed is refused"
}

fn count(text: String, word: String) -> Int {
  list.length(string.split(text, word)) - 1
}

pub fn choosing_a_zone_changes_only_the_chosen_zone_and_asks_again_test() -> Nil {
  use <- owned_test.run(5000)
  let zones = dashboard_support.zones()
  let first = begun(zones)
  let drawn = told(first, map.AboutAnswered("Western", Ok(wide())))
  let asking = fn(asset) { [map.AskAbout(asset), map.ArmDeadline(asset)] }

  // The start asks for the first zone's figures, with the deadline armed.
  assert map.begin(start_of(zones)).1 == asking("Western")
  assert first.shown == map.Asking

  // A choice while a picture is drawn drops it and asks for the new zone.
  let #(chose, actions) = map.decide(drawn, map.Chose("NewCentral"))
  assert chose
    == map.Model(
      start: drawn.start,
      chosen: Some("NewCentral"),
      shown: map.Asking,
    )
  assert actions == asking("NewCentral")

  // The same zone again asks again.
  let #(again, actions) = map.decide(drawn, map.Chose("Western"))
  assert again.shown == map.Asking
  assert actions == asking("Western")

  // A value the page's zone list does not hold is refused, and nothing is asked.
  list.each(["Nowhere", "western", "../Western", ""], fn(asset) {
    assert map.decide(drawn, map.Chose(asset)) == #(drawn, []) as asset
  })
}

pub fn the_page_shows_the_lowest_and_highest_height_the_picture_is_shaded_from_test() -> Nil {
  use <- owned_test.run(5000)
  let model = begun(dashboard_support.zones())
  // Each zone's own scale, read with the lowest first.
  let rows = [
    #("Western", Figures(-1122.1, 897.2, 512, 448), [
      "Lowest",
      "-1122.1",
      "Highest",
      "897.2",
    ]),
    #("NewCentral", Figures(-1151.2, -366.2, 256, 256), [
      "Lowest",
      "-1151.2",
      "Highest",
      "-366.2",
    ]),
  ]
  list.each(rows, fn(row) {
    let #(asset, figures, in_order) = row
    let chosen = told(model, map.Chose(asset))
    let html = html_of(told(chosen, map.AboutAnswered(asset, Ok(figures))))
    assert in_this_order(html, in_order) as asset
  })
  // The scale of the zone that is not chosen is not on the page.
  let html =
    html_of(told(
      model,
      map.AboutAnswered("Western", Ok(Figures(-1122.1, 897.2, 512, 448))),
    ))
  assert !string.contains(html, "-1151.2")
}

/// Whether the words come in this order in the text.
fn in_this_order(text: String, words: List(String)) -> Bool {
  case words {
    [] -> True
    [word, ..rest] ->
      case string.split_once(text, word) {
        Ok(#(_, after)) -> in_this_order(after, rest)
        Error(Nil) -> False
      }
  }
}

pub fn a_zone_whose_picture_cannot_be_made_says_so_instead_of_showing_a_blank_frame_test() -> Nil {
  use <- owned_test.run(5000)
  let model = begun(dashboard_support.zones())
  // One row for each way an asset has no picture, with the words the page says.
  let rows = [
    #(
      "not in the zone list",
      ground_cache.NotServed,
      "is not in the list of zones that have ground",
    ),
    #(
      "a folder that cannot be read",
      ground_cache.NotRead(content_terrain.FolderUnreadable(
        "/terrain/Western",
        simplifile.Enoent,
      )),
      "the folder /terrain/Western could not be read: No such file or directory",
    ),
    #(
      "a file cut short",
      ground_cache.NotRead(content_terrain.NotAGroundFile(
        "/terrain/Western/4040.heights",
      )),
      "the file /terrain/Western/4040.heights is not the 184,864 bytes of a ground file",
    ),
    #(
      "no area file",
      ground_cache.NoGround(ground_picture.NoArea),
      "the folder of the zone holds no ground file",
    ),
    #(
      "no height",
      ground_cache.NoGround(ground_picture.NoHeight),
      "no place in the ground files of the zone has a height",
    ),
    #(
      "no pixels",
      ground_cache.NotWritten(png.NoPixels),
      "the picture could not be written as a PNG: it has no pixels",
    ),
    #(
      "a pixel count that does not fit",
      ground_cache.NotWritten(png.WrongPixelCount(expected: 10, found: 12)),
      "the picture could not be written as a PNG: it holds 12 bytes of pixels, not the 10 its size needs",
    ),
    #(
      "no cache",
      ground_cache.CacheUnavailable,
      "the picture cache is not running",
    ),
    #(
      "no answer",
      ground_cache.NoAnswer,
      "no answer from the picture cache in time",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, failure, words) = row
    let html =
      html_of(told(model, map.AboutAnswered("Western", Error(failure))))
    assert string.contains(html, words) as what
    assert !string.contains(html, "mask-image") as what
    assert !string.contains(html, "class=\"ground\"") as what
  })
  // While the answer is awaited the frame is not drawn either.
  let asking = html_of(model)
  assert string.contains(asking, "Reading the ground") as "the wait is said"
  assert !string.contains(asking, "mask-image")
  assert !string.contains(asking, "class=\"ground\"")
}

pub fn a_late_answer_for_a_zone_no_longer_chosen_is_dropped_test() -> Nil {
  use <- owned_test.run(5000)
  let model = told(begun(dashboard_support.zones()), map.Chose("NewCentral"))
  // The rows are what the page was told about the zone it left: its answer, a
  // failure, and its deadline.
  let rows = [
    #("an answer", map.AboutAnswered("Western", Ok(wide()))),
    #("a failure", map.AboutAnswered("Western", Error(ground_cache.NotServed))),
    #("its deadline", map.AskLate("Western")),
  ]
  list.each(rows, fn(row) {
    let #(what, message) = row
    assert map.decide(model, message) == #(model, []) as what
  })
}

pub fn a_page_whose_ask_gets_no_answer_in_its_deadline_says_so_and_the_next_choice_asks_again_test() -> Nil {
  use <- owned_test.run(5000)
  let asking = begun(dashboard_support.zones())
  let asked = fn(asset) { [map.AskAbout(asset), map.ArmDeadline(asset)] }

  // The deadline of the zone asked says so, and asks nothing.
  let #(late, actions) = map.decide(asking, map.AskLate("Western"))
  assert late.shown == map.Unmade(ground_cache.NoAnswer)
  assert actions == []
  assert string.contains(html_of(late), "no answer")

  // The next choice asks again, whichever zone it is.
  let #(next, actions) = map.decide(late, map.Chose("NewCentral"))
  assert next.shown == map.Asking
  assert actions == asked("NewCentral")
  let #(same, actions) = map.decide(late, map.Chose("Western"))
  assert same.shown == map.Asking
  assert actions == asked("Western")

  // An answer that comes after the deadline, for the zone still chosen, is shown.
  let #(answered, actions) =
    map.decide(late, map.AboutAnswered("Western", Ok(wide())))
  assert answered.shown == map.Drawn(wide())
  assert actions == []

  // A deadline that comes after the answer changes nothing.
  assert map.decide(answered, map.AskLate("Western")) == #(answered, [])
}

pub fn a_map_runtime_keeps_an_answer_the_cache_gives_the_moment_it_joins_test() -> Nil {
  use <- owned_test.run(30_000)
  let renders = process.new_subject()
  // A cache that answers at once, as the Overview's poller does.
  let cache =
    ground_cache_support.started(
      zones: ["Western"],
      make: ground_cache_support.counting(renders:),
    )
  let start =
    map.Start(
      zones: [Zone("Western", [ZoneWorld(1, "Alizar")])],
      cache:,
      deadline_ms: ask_support.beyond_the_test_ms,
    )
  let assert Ok(runtime) = lustre.start_server_component(map.app(), start)
    as "the Map page's runtime started"
  let client = process.new_subject()
  lustre.send(to: runtime, message: server_component.register_subject(client))
  // The cache's figures are 897.2 at the highest: the page shows them once its
  // join is made, and an answer that came before the selector was merged would
  // never be shown, leaving the page waiting.
  read_until(client, "897.2")
}

/// Reads what the runtime sends the client until a message holds `text`.
fn read_until(
  client: process.Subject(server_component.ClientMessage(map.Message)),
  text: String,
) -> Nil {
  let message =
    open_wait.received(
      from: client,
      what: "a message of the Map page's runtime holding " <> text,
    )
  let sent = json.to_string(server_component.client_message_to_json(message))
  case string.contains(sent, text) {
    True -> Nil
    False -> read_until(client, text)
  }
}
