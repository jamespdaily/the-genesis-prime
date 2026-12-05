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
import tools/dashboard/access
import tools/dashboard/page as dashboard_page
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

/// The answer carries the headers that forbid caching, a referrer and framing.
fn assert_private(reply: response.Response(BitArray), what: String) -> Nil {
  assert response.get_header(reply, "cache-control") == Ok("no-store") as what
  assert response.get_header(reply, "referrer-policy") == Ok("no-referrer")
    as what
  assert response.get_header(reply, "content-security-policy")
    == Ok("frame-ancestors 'none'")
    as what
  assert response.get_header(reply, "x-frame-options") == Ok("DENY") as what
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
  assert_private(page, "the entry page")

  // The same body carries the theme toggle and the script that restores the
  // choice, under the same headers and with no cookie.
  assert string.contains(result_text(page.body), "class=\"theme-toggle\"")
  assert string.contains(result_text(page.body), dashboard_page.theme_script)
  assert response.get_header(page, "set-cookie") == Error(Nil)

  // Every route lives under the prefix: with it the route answers (the
  // websocket upgrades), without it the one refusal. No answer sets a cookie.
  list.each(web.routes(dashboard_support.pages()), fn(route) {
    let inside = with_origin(dashboard_support.inside(route.path))
    let outside = with_origin(route.path)
    case route.serves {
      web.Websocket(page:) -> {
        assert web.handle(context, inside) == web.Upgrade(page) as route.path
        assert web.handle(context, outside) == web.Answer(web.refusal())
          as route.path
      }
      web.PageDocument(_) | web.Asset(_) -> {
        let answered = dashboard_support.answer(context, inside)
        assert answered.status == 200 as route.path
        assert response.get_header(answered, "set-cookie") == Error(Nil)
          as route.path
        assert_private(answered, route.path)
        assert dashboard_support.answer(context, outside) == web.refusal()
          as route.path
      }
    }
  })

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
    assert_private(reply, row.0)
  })
}

fn result_text(body: BitArray) -> String {
  let assert Ok(text) = bit_array.to_string(body)
  text
}
