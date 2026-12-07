//// The dashboard's web layer over plain requests and responses. Expected
//// values are the security rule: the key rides in the path and is never a
//// cookie, a stranger learns only that the port is open, and no answer is
//// cached, leaves a referrer or can be framed.

import gleam/bit_array
import gleam/http
import gleam/http/request.{type Request}
import gleam/http/response
import gleam/list
import gleam/option.{Some}
import gleam/string
import tools/dashboard
import tools/dashboard/access
import tools/dashboard/ground_zones.{Zone, ZoneWorld}
import tools/dashboard/page.{
  ControlsKey, CoverageKey, DeveloperKey, LogsKey, MapKey, OverviewKey,
} as dashboard_page
import tools/dashboard/web
import tools/dashboard_support
import tools/owned_test

const own_host = "127.0.0.1:7700"

fn with_origin(path: String) -> Request(String) {
  dashboard_support.request(
    method: http.Get,
    path:,
    host: Some(own_host),
    headers: [#("origin", "http://127.0.0.1:7700")],
  )
}

pub fn the_key_rides_in_the_path_and_no_answer_sets_a_cookie_or_can_be_cached_or_framed_test() -> Nil {
  use <- owned_test.run(5000)
  let context =
    dashboard_support.context(files: dashboard_support.planted_files())

  // The entry URL is the key prefix and a slash, and it opens the page.
  let gate = dashboard_support.gate()
  assert access.entry_url(gate)
    == "http://127.0.0.1:7700/k/Zk3x9QfW1m7TnV0cH4dYbR8uLs2PaE6jXgIoKqM5wNA/"
  let page =
    dashboard_support.answer(
      context,
      dashboard_support.get("/k/Zk3x9QfW1m7TnV0cH4dYbR8uLs2PaE6jXgIoKqM5wNA/"),
    )
  assert page.status == 200
  assert string.contains(result_text(page.body), "lustre-server-component")
  dashboard_support.assert_sealed(page, "the entry page")

  // The same body carries the theme toggle and the script that restores the
  // choice, under the same headers and with no cookie.
  assert string.contains(result_text(page.body), "class=\"theme-toggle\"")
  assert string.contains(result_text(page.body), dashboard_page.theme_script)
  assert response.get_header(page, "set-cookie") == Error(Nil)

  // Every route lives under the prefix: with it the route answers (the
  // websocket upgrades), without it the one refusal. No answer sets a cookie.
  list.each(
    web.routes(dashboard_support.pages(), dashboard_support.zones()),
    fn(route) {
      let inside = with_origin(dashboard_support.inside(route.path))
      let outside = with_origin(route.path)
      case route.serves {
        web.Websocket(page:) -> {
          assert web.handle(context, inside) == web.Upgrade(page) as route.path
          assert web.handle(context, outside) == web.Answer(web.refusal())
            as route.path
        }
        // A ground picture is the one route the web layer hands on: the request's
        // own process asks the cache for it.
        web.Ground(asset:) -> {
          assert web.handle(context, inside) == web.GroundPicture(asset)
            as route.path
          assert web.handle(context, outside) == web.Answer(web.refusal())
            as route.path
        }
        web.PageDocument(_) | web.Asset(_) -> {
          let answered = dashboard_support.answer(context, inside)
          assert answered.status == 200 as route.path
          assert response.get_header(answered, "set-cookie") == Error(Nil)
            as route.path
          dashboard_support.assert_sealed(answered, route.path)
          assert dashboard_support.answer(context, outside) == web.refusal()
            as route.path
        }
      }
    },
  )

  // A wrong, empty or missing key is the one refusal, with no cookie.
  let refused = [
    #("a wrong key", "/k/wrong/"),
    #("an empty key", "/k//"),
    #("no key", "/k/"),
    #("no prefix", "/"),
    #("the old entry path with the key in the query", "/enter?key=right"),
  ]
  list.each(refused, fn(row) {
    let reply = dashboard_support.answer(context, dashboard_support.get(row.1))
    assert reply == web.refusal() as row.0
    assert response.get_header(reply, "set-cookie") == Error(Nil) as row.0
    dashboard_support.assert_sealed(reply, row.0)
  })
}

pub fn a_listed_ground_path_gives_the_outcome_ground_picture_for_its_asset_and_makes_no_answer_itself_test() -> Nil {
  use <- owned_test.run(5000)
  // The first two rows are the zones of `dashboard_support.zones`; the third is a
  // folder whose name a path spells in percent-encoding, as a link to it does.
  let zones =
    list.append(dashboard_support.zones(), [
      Zone("Old Town", [ZoneWorld(4, "Old Town")]),
    ])
  let context = web.Context(..dashboard_support.context(files: []), zones:)
  let rows = [
    #("a zone with two worlds", "/ground/Western.png", "Western"),
    #("a zone with one world", "/ground/NewCentral.png", "NewCentral"),
    #("a folder whose name holds a space", "/ground/Old%20Town.png", "Old Town"),
  ]
  list.each(rows, fn(row) {
    // A picture is asked of a browser's request that carries no origin.
    assert web.handle(
        context,
        dashboard_support.get(dashboard_support.inside(row.1)),
      )
      == web.GroundPicture(row.2)
      as row.0
  })
}

pub fn a_ground_path_that_is_not_in_the_zone_list_is_not_found_test() -> Nil {
  use <- owned_test.run(5000)
  let context =
    dashboard_support.context(files: dashboard_support.planted_files())
  // The whole-path rule keeps the listed path and refuses each spelling below,
  // so the listed path is asked first: a route that refused every path would
  // pass the rows.
  assert web.handle(
      context,
      dashboard_support.get(dashboard_support.inside("/ground/Western.png")),
    )
    == web.GroundPicture("Western")
    as "the listed path itself is not refused"
  let rows = [
    #("an asset that is not listed", http.Get, "/ground/Nowhere.png"),
    #("a parent folder", http.Get, "/ground/../Western.png"),
    #("an encoded parent folder", http.Get, "/ground/%2e%2e/Western.png"),
    #("an encoded dot in a name", http.Get, "/ground/Western%2epng"),
    #("another case", http.Get, "/ground/western.png"),
    #("an encoded letter", http.Get, "/ground/%57estern.png"),
    #("a trailing slash", http.Get, "/ground/Western.png/"),
    #("no extension", http.Get, "/ground/Western"),
    #("no name", http.Get, "/ground/.png"),
    #("a method the route is not listed for", http.Post, "/ground/Western.png"),
  ]
  list.each(rows, fn(row) {
    let request =
      dashboard_support.request(
        method: row.1,
        path: dashboard_support.inside(row.2),
        host: Some(own_host),
        headers: [],
      )
    let reply = dashboard_support.answer(context, request)
    assert reply.status == 404 as row.0
    assert reply.body == <<>> as row.0
    assert response.get_header(reply, "set-cookie") == Error(Nil) as row.0
    dashboard_support.assert_sealed(reply, row.0)
  })
}

fn result_text(body: BitArray) -> String {
  let assert Ok(text) = bit_array.to_string(body)
  text
}

pub fn every_page_has_its_own_path_and_websocket_path_and_the_tabs_are_in_order_test() -> Nil {
  use <- owned_test.run(5000)
  let pages = dashboard.pages()
  // The tabs in order, each with its key, title and path.
  assert list.map(pages, fn(page) { #(page.key, page.title, page.path) })
    == [
      #(OverviewKey, "Overview", "/"),
      #(LogsKey, "Logs", "/logs"),
      #(MapKey, "Map", "/map"),
      #(DeveloperKey, "Developer", "/developer"),
      #(ControlsKey, "Controls", "/controls"),
      #(CoverageKey, "Coverage", "/coverage"),
    ]
  // The websocket path of each page follows from its path.
  assert list.map(pages, dashboard_page.runtime_path)
    == [
      "/ws",
      "/logs-ws",
      "/map-ws",
      "/developer-ws",
      "/controls-ws",
      "/coverage-ws",
    ]
  // No two pages share a path, and no page's websocket path is another's page.
  let every_path =
    list.append(
      list.map(pages, fn(page) { page.path }),
      list.map(pages, dashboard_page.runtime_path),
    )
  assert list.length(list.unique(every_path)) == list.length(every_path)
    as "no two pages or websockets share a path"
}
