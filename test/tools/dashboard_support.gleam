//// What the dashboard's tests share: a free loopback port, raw HTTP and
//// websocket exchanges over `gen_tcp` (the dashboard is read as a browser or
//// another program reads it, not through its own functions), a planted
//// folder for `GENESIS_HOME`, and requests and a web context for the pure
//// tests. A request's host and path are written out in each test so the row
//// shows what it presents; the key rides in the path, as `/k/<key>/...`.

import envoy
import genesis_prime/platform/step/runtime
import gleam/bit_array
import gleam/erlang/process.{type Pid}
import gleam/http.{type Method}
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import simplifile
import support/event_wait
import support/planted_table
import tools/dashboard
import tools/dashboard/access.{type Gate, Gate}
import tools/dashboard/ground_zones.{type Zone, Zone, ZoneWorld}
import tools/dashboard/page.{type Page}
import tools/dashboard/socket.{type Runtimes}
import tools/dashboard/web
import tools/open_wait

/// A connection a test opened and keeps open, for a websocket.
pub type Connection

/// What the server answered: its status, its headers with lower-case names and
/// its body.
pub type Reply {
  Reply(status: Int, headers: List(#(String, String)), body: BitArray)
}

/// The key a pure test's gate holds. It is not any real start's key.
pub const key = "Zk3x9QfW1m7TnV0cH4dYbR8uLs2PaE6jXgIoKqM5wNA"

/// A key an earlier start might have made.
pub const previous_key = "p4Rb7YwQ2sTxNf1kJmV9LcHd0uEzA6oGiXaK3qMnW8Y"

/// The port a pure test's gate stands on.
pub const port = 7700

/// The path of a route written without its prefix, under a pure test's key
/// prefix.
pub fn inside(path path: String) -> String {
  "/k/" <> key <> path
}

@external(erlang, "dashboard_support_ffi", "free_port")
pub fn free_port() -> Int

/// The local addresses of this VM's TCP sockets on `port`: what the dashboard's
/// listener and its connections are bound to.
@external(erlang, "dashboard_support_ffi", "bound_addresses")
pub fn bound_addresses(port: Int) -> List(String)

/// Whether a connection to the loopback address on `port` is accepted.
@external(erlang, "dashboard_support_ffi", "accepts")
pub fn accepts(port: Int) -> Bool

/// Holds the factory of page runtimes: a start asked of it waits in its
/// mailbox. Gives the process held.
@external(erlang, "dashboard_support_ffi", "suspend")
fn suspend(runtimes: Runtimes(argument, message)) -> Pid

/// Lets a held factory go; a factory that has ended is left as it is.
@external(erlang, "dashboard_support_ffi", "resume")
fn resume(held: Pid) -> Nil

/// Ends the process that is the factory now, as a crash does.
@external(erlang, "dashboard_support_ffi", "kill")
fn kill(runtimes: Runtimes(argument, message)) -> Nil

/// How many asks wait in the factory's mailbox.
@external(erlang, "dashboard_support_ffi", "queued_calls")
fn queued_calls(runtimes: Runtimes(argument, message)) -> Int

/// Whether the factory's name is held by a live process: it is not while the
/// tree is rebuilding the factory.
@external(erlang, "dashboard_support_ffi", "is_running")
fn is_running(runtimes: Runtimes(argument, message)) -> Bool

@external(erlang, "dashboard_support_ffi", "open")
fn open_unnamed(
  port: Int,
  request: BitArray,
) -> #(Connection, Int, List(#(String, String)), BitArray)

/// Connects, sends the request and reads the answer: a wait that the test's
/// deadline names while the server has not answered.
fn open(
  port: Int,
  request: BitArray,
) -> #(Connection, Int, List(#(String, String)), BitArray) {
  open_wait.named("the server's answer to the request", fn() {
    open_unnamed(port, request)
  })
}

@external(erlang, "dashboard_support_ffi", "close")
pub fn close(connection: Connection) -> Nil

/// What a read of a websocket gives: one text frame, or the end of the
/// connection (the server's close frame, or its socket closed).
pub type Frame {
  Text(String)
  Closed
}

@external(erlang, "dashboard_support_ffi", "send_text")
fn send_text_frame(connection: Connection, text: BitArray) -> Nil

/// Sends the text as one frame, as a browser sends it.
pub fn send_text(connection connection: Connection, text text: String) -> Nil {
  send_text_frame(connection, bit_array.from_string(text))
}

@external(erlang, "dashboard_support_ffi", "read_text_frame")
fn read_text_frame_unnamed(connection: Connection) -> Frame

/// The next text frame the server sent on a websocket, or `Closed` when it
/// ended the connection: a wait that the test's deadline names while the server
/// has sent nothing.
pub fn read_frame(connection connection: Connection) -> Frame {
  open_wait.named("the next frame of the page's websocket", fn() {
    read_text_frame_unnamed(connection)
  })
}

/// The process that owns the port that runs the operating-system process
/// `os_pid`: the process that ran it.
@external(erlang, "dashboard_support_ffi", "owner_of_os_pid")
pub fn owner_of_os_pid(os_pid os_pid: Int) -> Result(Pid, Nil)

/// Whether the operating-system process is alive.
@external(erlang, "dashboard_support_ffi", "os_process_alive")
pub fn os_process_alive(os_pid os_pid: Int) -> Bool

pub fn gate() -> Gate {
  Gate(key:, port:)
}

/// A request for the pure tests: the path, the `Host` header, and each other
/// header as written.
pub fn request(
  method method: Method,
  path path: String,
  host host: Option(String),
  headers headers: List(#(String, String)),
) -> Request(String) {
  let #(route, query) = case string.split_once(path, "?") {
    Ok(#(route, query)) -> #(route, query)
    Error(Nil) -> #(path, "")
  }
  let assert Ok(pairs) = uri.parse_query(query)
    as "the test's query is malformed"
  let base =
    request.new()
    |> request.set_method(method)
    |> request.set_path(route)
    |> request.set_query(pairs)
  let with_host = case host {
    Some(host) -> request.set_header(base, "host", host)
    None -> base
  }
  list.fold(headers, with_host, fn(request, header) {
    request.set_header(request, header.0, header.1)
  })
}

/// A GET of `path` as written, with the dashboard's own host.
pub fn get(path path: String) -> Request(String) {
  request(
    method: http.Get,
    path:,
    host: Some("127.0.0.1:" <> int.to_string(port)),
    headers: [],
  )
}

/// The dashboard's own page list.
pub fn pages() -> List(Page) {
  dashboard.pages()
}

/// The zones a pure test's web context serves a ground picture of: two asset
/// folders, the first with two worlds and the second with one.
pub fn zones() -> List(Zone) {
  [
    Zone("Western", [ZoneWorld(1, "Alizar"), ZoneWorld(2, "Deradune")]),
    Zone("NewCentral", [ZoneWorld(3, "Whitevale")]),
  ]
}

/// A web context whose files are `files`, by the path the route reads.
pub fn context(files files: List(#(String, BitArray))) -> web.Context {
  web.Context(
    gate: gate(),
    pages: pages(),
    zones: zones(),
    read_file: fn(path) { list.key_find(files, path) },
    client_fonts_folder: "fonts",
    stylesheet_folder: "styles",
  )
}

/// The six files the dashboard serves, planted where `context` reads them,
/// each holding "planted " and its path.
pub fn planted_files() -> List(#(String, BitArray)) {
  list.map(
    [
      "fonts/CubeOffcCond.ttf",
      "fonts/CubeOffcCondLight.ttf",
      "fonts/segoeui.ttf",
      "fonts/seguisb.ttf",
      "styles/style.css",
      "styles/palette.css",
    ],
    fn(path) { #(path, bit_array.from_string("planted " <> path)) },
  )
}

/// The reply the dashboard's web layer gives a request.
pub fn answer(
  context context: web.Context,
  request request: Request(body),
) -> Response(BitArray) {
  case web.handle(context, request) {
    web.Answer(response) -> response
    web.Upgrade(_) -> panic as "the request was upgraded, not answered"
    web.GroundPicture(_) ->
      panic as "the request was handed on for a ground picture, not answered"
  }
}

/// How many times `word` appears in `text`.
pub fn count(text: String, word: String) -> Int {
  list.length(string.split(text, word)) - 1
}

/// The answer carries the headers that forbid caching, a referrer and framing,
/// written out here as the security rule gives them (`web`'s header).
pub fn assert_sealed(reply: Response(BitArray), what: String) -> Nil {
  assert response.get_header(reply, "cache-control") == Ok("no-store") as what
  assert response.get_header(reply, "referrer-policy") == Ok("no-referrer")
    as what
  assert response.get_header(reply, "content-security-policy")
    == Ok("frame-ancestors 'none'")
    as what
  assert response.get_header(reply, "x-frame-options") == Ok("DENY") as what
}

/// The value of the first header of that name in the reply.
pub fn header(reply reply: Reply, name name: String) -> Option(String) {
  list.key_find(reply.headers, name) |> option.from_result
}

/// The headers a browser sends to the dashboard on `port`.
pub fn browser(port port: Int) -> List(#(String, String)) {
  [#("Host", "127.0.0.1:" <> int.to_string(port))]
}

/// Runs `during` while the factory of page runtimes holds every ask made of it,
/// and lets the factory go afterwards (a factory that `during` ended stays
/// ended). `during` is given a function that waits until an ask is in the
/// factory's mailbox.
pub fn with_factory_held(
  runtimes runtimes: Runtimes(argument, message),
  during during: fn(fn() -> Nil) -> a,
) -> a {
  let held = suspend(runtimes)
  let result =
    during(fn() {
      event_wait.until("a start to be asked of the held factory", fn() {
        queued_calls(runtimes) > 0
      })
    })
  resume(held)
  result
}

/// Ends the factory of page runtimes as a crash does, and with it the asks
/// waiting in it. The tree starts a new factory. A factory that the tree is
/// still rebuilding has no process to end, so this waits until it runs.
pub fn kill_factory(runtimes runtimes: Runtimes(argument, message)) -> Nil {
  event_wait.until("the factory to be running before it is ended", fn() {
    is_running(runtimes)
  })
  kill(runtimes)
}

/// Waits until no page runtime is alive, of any page. Ending one page factory
/// makes the tree end and rebuild the factories after it too, and a factory that
/// is being rebuilt has no process to count (the count ends with `noproc`). The
/// tree ends the factories after the one that ended before it starts any, and
/// starts them in order, so once all six run the rebuild is over and none is
/// ended again; the count is made then.
pub fn runtimes_ended(running running: dashboard.Running) -> Nil {
  event_wait.until("the page runtimes to end", fn() {
    factories_run(running) && dashboard.runtime_count(running) == 0
  })
}

fn factories_run(running: dashboard.Running) -> Bool {
  is_running(running.runtimes)
  && is_running(running.developer_runtimes)
  && is_running(running.controls_runtimes)
  && is_running(running.log_runtimes)
  && is_running(running.map_runtimes)
  && is_running(running.coverage_runtimes)
}

/// A websocket handshake as a browser makes it, with a `Sec-WebSocket-Key`,
/// asked again while the server answers 503 (`asked_until_started`). A 101
/// reply leaves the connection open for `read_frame` and `send_text`.
pub fn handshake(
  port port: Int,
  path path: String,
  headers headers: List(#(String, String)),
) -> #(Connection, Reply) {
  upgrade_asked(port:, path:, headers:, upgrade: upgrade_headers)
}

/// A POST of an empty body to `path` with these headers, answered and closed.
pub fn post(
  port port: Int,
  path path: String,
  headers headers: List(#(String, String)),
) -> Reply {
  let #(connection, status, reply_headers, body) =
    open(
      port,
      request_bytes(method: "POST", path:, headers: [
        #("Content-Length", "0"),
        ..headers
      ]),
    )
  close(connection)
  Reply(status:, headers: reply_headers, body:)
}

/// A handshake as `handshake` makes it but with no `Sec-WebSocket-Key`, which
/// the server's websocket upgrade refuses, asked again while the server answers
/// 503 (`asked_until_started`).
pub fn handshake_without_key(
  port port: Int,
  path path: String,
  headers headers: List(#(String, String)),
) -> #(Connection, Reply) {
  upgrade_asked(
    port:,
    path:,
    headers:,
    upgrade: list.filter(upgrade_headers, fn(header) {
      header.0 != "Sec-WebSocket-Key"
    }),
  )
}

/// A handshake with these upgrade headers added to the browser's, asked again
/// while the server answers 503.
fn upgrade_asked(
  port port: Int,
  path path: String,
  headers headers: List(#(String, String)),
  upgrade upgrade: List(#(String, String)),
) -> #(Connection, Reply) {
  use <- asked_until_started
  let #(connection, status, reply_headers, body) =
    open(
      port,
      request_bytes(
        method: "GET",
        path:,
        headers: list.append(headers, upgrade),
      ),
    )
  #(connection, Reply(status:, headers: reply_headers, body:))
}

/// How many times `asked_until_started` asks before it fails the test.
const asks_allowed = 100

/// Makes `ask` (a handshake) and asks again for as long as the server answers
/// 503, closing the connection of each such answer. The dashboard answers 503
/// when the runtime a handshake needed did not start (its factory was rebuilt, or
/// the runtime missed its start time, as the first start of a cold machine can),
/// and means the client to ask again; a 503 neither passes nor fails what a test
/// checks. Each ask ends with the server's answer, so the next is made at once.
pub fn asked_until_started(
  ask ask: fn() -> #(Connection, Reply),
) -> #(Connection, Reply) {
  asked_again(ask:, asks_left: asks_allowed)
}

fn asked_again(
  ask ask: fn() -> #(Connection, Reply),
  asks_left asks_left: Int,
) -> #(Connection, Reply) {
  let #(connection, reply) = ask()
  case reply.status {
    503 if asks_left > 1 -> {
      close(connection)
      asked_again(ask:, asks_left: asks_left - 1)
    }
    503 ->
      panic as {
        "the server answered 503 to each of "
        <> int.to_string(asks_allowed)
        <> " asks"
      }
    _ -> #(connection, reply)
  }
}

const upgrade_headers = [
  #("Upgrade", "websocket"),
  #("Connection", "Upgrade"),
  #("Sec-WebSocket-Key", "dGhlIHNhbXBsZSBub25jZQ=="),
  #("Sec-WebSocket-Version", "13"),
]

fn request_bytes(
  method method: String,
  path path: String,
  headers headers: List(#(String, String)),
) -> BitArray {
  let lines =
    list.map(headers, fn(header) { header.0 <> ": " <> header.1 <> "\r\n" })
  bit_array.from_string(
    method <> " " <> path <> " HTTP/1.1\r\n" <> string.concat(lines) <> "\r\n",
  )
}

/// Runs the body with a folder of its own as `GENESIS_HOME`, removed
/// afterwards.
pub fn with_home(body body: fn(String) -> a) -> a {
  planted_table.with_folder(result.unwrap(envoy.get("TMPDIR"), "/tmp"), body)
}

/// Settings for a dashboard on a free port that keeps its entry file under
/// `home`, serves the client's fonts from `home`'s `client-files/UI/Fonts` and
/// the stylesheets from the repository. Its state script prints a fixed report
/// (`test/tools/dashboard_state_report.sh`), so no test that opens a page runs the
/// developer's real `podman`. Its poller's timer never comes within a test (the
/// interval is a day) and no read is ended by its deadline (a day): a read is
/// made when a page subscribes or a test asks for one, and ends with the script.
/// The log followers' timers never come either (a day): a log is read when a page
/// subscribes or a test calls `follow.read_now`. The containers' logs are
/// read through a `podman` that is not there (`home`'s `no-podman`), so no test
/// that opens the Logs page runs the developer's real `podman`: each container
/// shows as unreadable until a test plants one; the container followers' timers
/// never come and no call is ended by its deadline (a day). The Map page has no
/// worlds and no language file, and no picture's wait or figures' wait is ended
/// by its deadline (a day). The Controls page's `control.sh` is not there
/// (`home`'s `no-control`), so no test runs a real stop or start; a test that
/// runs one plants its own. The coverage script is not there either (`home`'s
/// `no-coverage`), so no test runs the real coverage tool; a test that needs a
/// run plants its own script. The dashboard reads the real monotonic clock; a
/// test that moves time passes its own `clock_ms`.
pub fn settings(home home: String) -> dashboard.Settings {
  dashboard.Settings(
    port: free_port(),
    genesis_home: home,
    client_fonts_folder: home <> "/client-files/UI/Fonts",
    terrain_folder: home <> "/terrain",
    worlds: [],
    language: None,
    picture_deadline_ms: 86_400_000,
    figures_deadline_ms: 86_400_000,
    stylesheet_folder: "dev/tools/dashboard",
    state_script: "test/tools/dashboard_state_report.sh",
    control_script: home <> "/no-control",
    clock_ms: runtime.monotonic_ms,
    poll_interval_ms: 86_400_000,
    read_deadline_ms: 86_400_000,
    log_interval_ms: 86_400_000,
    podman_path: home <> "/no-podman",
    container_interval_ms: 86_400_000,
    container_call_deadline_ms: 86_400_000,
    coverage_script: home <> "/no-coverage",
    coverage_key_deadline_ms: 86_400_000,
    coverage_run_deadline_ms: 86_400_000,
    coverage_interval_ms: 86_400_000,
    coverage_text_max_bytes: 1_000_000,
  )
}

/// The entry URL a started dashboard wrote to its entry file.
pub fn written_url(home home: String) -> String {
  let assert Ok(text) = simplifile.read(home <> "/dashboard/entry-url")
    as "the entry file was not written"
  string.trim(text)
}

/// The key a started dashboard wrote to its entry file: the path segment
/// after `/k/` in the entry URL.
pub fn written_key(home home: String) -> String {
  let assert [_, after] = string.split(written_url(home:), "/k/")
    as "the entry URL holds no key prefix"
  let assert [key, ""] = string.split(after, "/")
    as "the entry URL is not the key prefix and a slash"
  key
}
