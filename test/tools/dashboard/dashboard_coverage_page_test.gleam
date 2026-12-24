//// The Coverage page, read as the rule it follows, the HTML text its view
//// draws, and a runtime on a real coverage runner. Expected values are the
//// page's contract: the head names the key the run is kept under, the status in
//// words (0, 1 with both of its meanings, any other number as a number) and the
//// run's age on the clock the runner stamped it with; the tool's text is one
//// block, whole, as text and never as markup; a state with no text (nothing
//// told, nothing kept, a failed run) says so in words and shows no block; and
//// the page holds no button, form, input or link. Evidence: the issue's test
//// list and `coverage_reading` (`Held`, `Kept`, `Outcome`, `Cut`).

import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/factory_supervisor
import gleam/string
import lustre
import lustre/element
import lustre/server_component
import root/ask_support
import support/event_wait
import support/login_clock
import support/mailbox_support
import tools/dashboard
import tools/dashboard/access
import tools/dashboard/coverage
import tools/dashboard/coverage_reading.{
  type Held, type Kept, Cut, Failed, Held, Kept, Ran,
}
import tools/dashboard/coverage_runner
import tools/dashboard/dashboard_coverage_support as rig
import tools/dashboard/dashboard_markup_support as markup
import tools/dashboard/dashboard_page_support
import tools/dashboard/page as dashboard_page
import tools/dashboard_support
import tools/owned_test
import unitest

// ---------------------------------------------------------------------------
// What the page says, as the tests expect it

fn key_a_words() -> String {
  "commit " <> string.repeat("a", 40) <> ", no tracked changes"
}

fn key_b_words() -> String {
  "commit "
  <> string.repeat("b", 40)
  <> ", tracked changes "
  <> string.repeat("c", 40)
}

const status_0 = "Status 0: the tool found no breach."

const status_1 =
  "Status 1: the tool found a breach, or the script found the password missing in env.sh. The text below says which."

const nothing_told = "The runner has not told this page anything yet."

const nothing_kept = "No run is kept and none is running."

// ---------------------------------------------------------------------------
// Reading the markup

/// The page, drawn for what the runner last told it and the clock it last read.
fn shown(held: Option(Held), now_ms: Int) -> String {
  let model =
    coverage.Model(start: start_of(clock_ms: fn() { now_ms }), held:, now_ms:)
  element.to_string(coverage.view(model))
}

/// What a runtime starts with, for a rule or a view that joins no runner: the
/// name is one no process holds.
fn start_of(clock_ms clock_ms: fn() -> Int) -> coverage.Start {
  coverage.Start(
    runner: process.new_name("coverage_page_test_runner_nobody_holds"),
    clock_ms:,
    tick_ms: 10_000,
  )
}

/// The text a piece of markup holds once the five characters the view escapes
/// are read back.
fn unescaped(markup: String) -> String {
  markup
  |> string.replace("&lt;", "<")
  |> string.replace("&gt;", ">")
  |> string.replace("&quot;", "\"")
  |> string.replace("&#39;", "'")
  |> string.replace("&amp;", "&")
}

/// The text of each paragraph of the page, in order: the head's lines.
fn head_lines(html: String) -> List(String) {
  case string.split(html, "<p") {
    [] -> []
    [_, ..pieces] ->
      list.filter_map(pieces, fn(piece) {
        case string.first(piece), string.split_once(piece, ">") {
          Ok(" "), Ok(#(_, after)) | Ok(">"), Ok(#(_, after)) ->
            case string.split_once(after, "</p>") {
              Ok(#(text, _)) -> Ok(unescaped(text))
              Error(Nil) -> Error(Nil)
            }
          _, _ -> Error(Nil)
        }
      })
  }
}

/// The text of the block that holds the tool's text, or nothing when the page
/// draws none.
fn block_text(html: String) -> Option(String) {
  case string.split_once(html, "<pre class=\"coverage-text\">") {
    Error(Nil) -> None
    Ok(#(_, after)) ->
      case string.split_once(after, "</pre>") {
        Ok(#(text, _)) -> Some(unescaped(text))
        Error(Nil) -> None
      }
  }
}

fn ran(text: String, status: Int, ended_ms: Int) -> Kept {
  Kept(key: rig.key_a(), outcome: Ran(text:, cut: None, status:, ended_ms:))
}

// ---------------------------------------------------------------------------
// The view

pub fn the_page_shows_the_tools_text_whole_as_text_in_one_block_and_markup_in_it_stays_text_test() -> Nil {
  use <- owned_test.run(5000)

  // A line that is markup, a line of 10,000 characters, and the five characters
  // a view escapes: the block holds them all, in order, as the tool printed.
  let long_line = string.repeat("x", 10_000)
  let text =
    "first line\n<script>alert(\"1\")</script>\n"
    <> long_line
    <> "\nlast line with & and 'quotes'\n"
  let html = shown(Some(rig.only_kept(kept: ran(text, 0, 1000))), 6000)

  assert block_text(html) == Some(text)
  // The markup is text: no script element opens, and the long line is not cut.
  assert markup.opening_tags(html, "script") == []
  assert string.contains(html, "&lt;script&gt;")
  assert string.contains(html, long_line)
  // One block, and it is the only element that holds the tool's text.
  assert list.length(markup.opening_tags(html, "pre")) == 1

  // The reader of the block can fail: a text read back from other markup.
  assert unescaped(
      "&lt;script&gt;alert(&quot;1&quot;)&lt;/script&gt; &amp;amp;",
    )
    == "<script>alert(\"1\")</script> &amp;"
}

pub fn the_head_line_names_the_key_the_changes_word_the_status_in_words_and_the_runs_age_test() -> Nil {
  use <- owned_test.run(5000)

  // Each row: the kept run's key, status and end, the clock the page last read,
  // the head's lines, and the class the status line carries (none for a number
  // with no word, which is neither a breach nor a clean run).
  let rows = [
    #(
      "status 0, no tracked changes, 5 seconds",
      rig.key_a(),
      0,
      1000,
      6000,
      [
        "Kept run: " <> key_a_words() <> ".",
        status_0,
        "Ended 5 s ago.",
      ],
      "coverage-status coverage-clean",
    ),
    #(
      "status 1, a hash of changes, 3 minutes",
      rig.key_b(),
      1,
      0,
      180_000,
      [
        "Kept run: " <> key_b_words() <> ".",
        status_1,
        "Ended 3 min ago.",
      ],
      "coverage-status coverage-breach",
    ),
    #(
      "status 137, a number with no word of its own, 2 hours",
      rig.key_a(),
      137,
      0,
      7_200_000,
      [
        "Kept run: " <> key_a_words() <> ".",
        "Status 137: this page has no word for it.",
        "Ended 2 h ago.",
      ],
      "coverage-status",
    ),
    #(
      "a run that ended after the page last read the clock is 0 seconds old",
      rig.key_a(),
      0,
      10_000,
      5000,
      [
        "Kept run: " <> key_a_words() <> ".",
        status_0,
        "Ended 0 s ago.",
      ],
      "coverage-status coverage-clean",
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, key, status, ended_ms, now_ms, lines, status_class) = row
    let kept =
      Kept(key:, outcome: Ran(text: "text", cut: None, status:, ended_ms:))
    let html = shown(Some(rig.only_kept(kept: kept)), now_ms)
    assert head_lines(html) == lines as what
    // The status line is its own paragraph, and its class is the colour's role:
    // the words carry the meaning, the colour never carries it alone.
    let assert [status_tag] =
      list.filter(markup.opening_tags(html, "p"), fn(tag) {
        string.contains(tag, "coverage-status")
      })
      as what
    assert markup.attribute_value(status_tag, "class") == Ok(status_class)
      as what
  })
}

pub fn a_page_the_runner_has_told_nothing_or_that_holds_no_run_yet_says_so_in_words_and_shows_no_text_test() -> Nil {
  use <- owned_test.run(5000)

  let rows = [
    #("nothing told yet", None, [nothing_told]),
    #("told with nothing running, kept or noted", Some(rig.nothing_held()), [
      nothing_kept,
    ]),
    #(
      "a run in flight with nothing kept",
      Some(rig.running_for(key: rig.key_b())),
      [
        "A run is in flight: " <> key_b_words() <> ".",
        "No run is kept yet.",
      ],
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, held, lines) = row
    let html = shown(held, 6000)
    assert head_lines(html) == lines as what
    // Never an empty block: no block at all where there is no text.
    assert block_text(html) == None as what
    assert markup.opening_tags(html, "pre") == [] as what
  })
}

pub fn a_run_in_flight_beside_a_kept_run_shows_the_kept_text_under_its_own_key_and_says_a_newer_one_runs_test() -> Nil {
  use <- owned_test.run(5000)

  let held =
    Held(
      running: Some(rig.key_b()),
      kept: Some(ran("the older text", 0, 1000)),
      note: None,
    )
  let html = shown(Some(held), 6000)

  // The newer run is named first; the kept run's own head and text stay.
  assert head_lines(html)
    == [
      "A newer run is in flight: " <> key_b_words() <> ".",
      "Kept run: " <> key_a_words() <> ".",
      status_0,
      "Ended 5 s ago.",
    ]
  assert block_text(html) == Some("the older text")
}

pub fn a_failed_run_says_why_in_words_with_its_key_and_no_text_and_a_key_that_could_not_be_read_says_so_beside_the_kept_text_test() -> Nil {
  use <- owned_test.run(5000)

  let kept_line = "Kept run: " <> key_a_words() <> "."
  // A kept failure: each reason the runner gives, with the key it was for.
  let reasons = [
    "the coverage run did not finish in 600 s",
    "the output is not text",
    "the coverage worker ended before it answered: killed",
  ]
  list.each(reasons, fn(reason) {
    let held =
      rig.only_kept(kept: Kept(key: rig.key_a(), outcome: Failed(reason:)))
    let html = shown(Some(held), 6000)
    assert head_lines(html) == [kept_line, "The run failed: " <> reason]
      as reason
    assert block_text(html) == None as reason
  })

  // A note of the runner, with no kept run and with one: the note comes first,
  // and the kept text stays below it.
  let note = "the key script exited with status 1: boom"
  let note_line = "The runner reports a problem: " <> note
  let html =
    shown(Some(Held(running: None, kept: None, note: Some(note))), 6000)
  assert head_lines(html) == [note_line, nothing_kept]
  assert block_text(html) == None
  let with_text =
    Held(
      running: None,
      kept: Some(ran("the kept text", 0, 1000)),
      note: Some(note),
    )
  let html = shown(Some(with_text), 6000)
  assert head_lines(html) == [note_line, kept_line, status_0, "Ended 5 s ago."]
  assert block_text(html) == Some("the kept text")
}

pub fn a_kept_text_that_was_cut_says_the_cap_and_the_size_in_bytes_above_the_block_test() -> Nil {
  use <- owned_test.run(5000)

  let kept =
    Kept(
      key: rig.key_a(),
      outcome: Ran(
        text: "the first part",
        cut: Some(Cut(cap_bytes: 1_000_000, size_bytes: 1_500_000)),
        status: 0,
        ended_ms: 1000,
      ),
    )
  let html = shown(Some(rig.only_kept(kept: kept)), 6000)
  let sentence =
    "The text is cut: the first 1000000 bytes of 1500000 bytes are shown."
  assert head_lines(html)
    == [
      "Kept run: " <> key_a_words() <> ".",
      status_0,
      "Ended 5 s ago.",
      sentence,
    ]
  assert block_text(html) == Some("the first part")

  // The sentence is above the block, not below it.
  let assert Ok(#(above, _)) = string.split_once(html, "<pre")
    as "the page draws the block"
  assert string.contains(above, sentence)
}

pub fn the_coverage_page_holds_no_button_form_input_or_link_in_its_body_in_any_state_test() -> Nil {
  use <- owned_test.run(5000)

  let cut =
    Kept(
      key: rig.key_a(),
      outcome: Ran(
        text: "the first part",
        cut: Some(Cut(cap_bytes: 10, size_bytes: 20)),
        status: 1,
        ended_ms: 0,
      ),
    )
  let states = [
    #("nothing told", None),
    #("nothing held", Some(rig.nothing_held())),
    #("a run in flight", Some(rig.running_for(key: rig.key_b()))),
    #("a kept run", Some(rig.only_kept(kept: ran("text", 0, 0)))),
    #(
      "a newer run beside a kept run",
      Some(Held(
        running: Some(rig.key_b()),
        kept: Some(ran("text", 1, 0)),
        note: None,
      )),
    ),
    #(
      "a failed run",
      Some(
        rig.only_kept(kept: Kept(key: rig.key_a(), outcome: Failed("killed"))),
      ),
    ),
    #("a note", Some(Held(running: None, kept: None, note: Some("refused")))),
    #("a cut text", Some(rig.only_kept(kept: cut))),
  ]
  list.each(states, fn(state) {
    let #(what, held) = state
    let html = shown(held, 6000)
    // The page draws something, so the check is not read of an empty page.
    assert head_lines(html) != [] as what
    list.each(["button", "form", "input", "a"], fn(tag) {
      assert markup.opening_tags(html, tag) == [] as { what <> ": " <> tag }
    })
  })
}

// ---------------------------------------------------------------------------
// The rule

pub fn begin_joins_the_runner_and_arms_the_first_tick_and_a_tick_reads_the_clock_and_arms_the_next_test() -> Nil {
  use <- owned_test.run(5000)

  let start = start_of(clock_ms: fn() { 1000 })
  let #(model, actions) = coverage.begin(start:, now_ms: 1000)
  // A join and a tick, and nothing else; nothing is held before the runner's
  // first word, and the clock is the one the start read.
  assert actions == [coverage.Subscribe, coverage.ArmTick]
  assert model.held == None
  assert model.now_ms == 1000

  // The join runs in the runtime's own process: the message carries it out.
  let join = fn() { Nil }
  let #(joining, actions) =
    coverage.decide(model:, message: coverage.Joining(join:))
  assert actions == [coverage.Join(join:)]
  assert joining.held == None

  // A tick sets the clock the page read and arms the next one; what the runner
  // told is not touched.
  let kept = rig.only_kept(kept: ran("text", 0, 1000))
  let #(told, _) = coverage.decide(model:, message: coverage.Told(held: kept))
  let #(ticked, actions) =
    coverage.decide(model: told, message: coverage.Ticked(at_ms: 11_000))
  assert actions == [coverage.ArmTick]
  assert ticked.now_ms == 11_000
  assert ticked.held == Some(kept)

  // The age in the head line grows with the clock the page read.
  let age = fn(model: coverage.Model) {
    let assert [_, _, age] = head_lines(element.to_string(coverage.view(model)))
    age
  }
  assert age(told) == "Ended 0 s ago."
  assert age(ticked) == "Ended 10 s ago."
  let #(later, _) =
    coverage.decide(model: ticked, message: coverage.Ticked(at_ms: 181_000))
  assert age(later) == "Ended 3 min ago."
}

pub fn what_the_runner_tells_replaces_what_the_page_holds_and_a_later_tell_replaces_it_again_test() -> Nil {
  use <- owned_test.run(5000)

  let #(model, _) =
    coverage.begin(start: start_of(clock_ms: fn() { 0 }), now_ms: 7000)
  assert model.held == None

  // What is told is held as it came, and nothing else changes: no action, and
  // the clock stays where the page read it.
  let first = Held(running: Some(rig.key_a()), kept: None, note: None)
  let #(after_first, actions) =
    coverage.decide(model:, message: coverage.Told(held: first))
  assert after_first.held == Some(first)
  assert after_first.now_ms == 7000
  assert actions == []

  // A later tell replaces it, whole: the run that ended is kept and no longer
  // runs, and a tell of nothing held empties what the page showed.
  let second = rig.only_kept(kept: ran("text", 0, 5000))
  let #(after_second, actions) =
    coverage.decide(model: after_first, message: coverage.Told(held: second))
  assert after_second.held == Some(second)
  assert after_second.now_ms == 7000
  assert actions == []
  let #(after_third, _) =
    coverage.decide(
      model: after_second,
      message: coverage.Told(held: rig.nothing_held()),
    )
  assert after_third.held == Some(rig.nothing_held())
}

// ---------------------------------------------------------------------------
// The runtime

/// The next thing a runner handed its page that holds a kept run.
fn await_kept(seen: Subject(Held)) -> Held {
  let held = rig.handed(seen:, what: "what the runner holds with a run kept")
  case held.kept {
    Some(_) -> held
    None -> await_kept(seen)
  }
}

pub fn a_coverage_runtime_joins_the_runner_is_handed_what_it_holds_at_once_and_leaves_it_when_the_tab_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use stand_in <- rig.with_stand_in
  let started = rig.started(script: stand_in.script, cap_bytes: 1_000_000)

  // A page that is a process of its own opens the runner's read and run; the
  // runner keeps "run text" under the first key, and the page's end leaves it
  // with no page.
  let seen = process.new_subject()
  let tab = rig.another_page_joined(runner: started.runner, seen:)
  let _kept = await_kept(seen)
  process.kill(tab)
  event_wait.until("the runner to drop the closed tab", fn() {
    coverage_runner.subscriber_count(runner: started.runner) == 0
  })

  // The clock the runner stamped the run with reads 0; three minutes later a
  // runtime of the page starts. Its first view shows the run the runner holds,
  // with the age on that clock: an answer that came before the runtime's
  // selector was merged would never be shown.
  login_clock.set(started.clock, 180_000)
  let start =
    coverage.Start(
      runner: started.runner,
      clock_ms: fn() { login_clock.read(started.clock) },
      tick_ms: ask_support.beyond_the_test_ms,
    )
  let assert Ok(runtime) = lustre.start_server_component(coverage.app(), start)
    as "the Coverage page's runtime started"
  let client = process.new_subject()
  lustre.send(to: runtime, message: server_component.register_subject(client))
  let sent = dashboard_page_support.read_through(client, "run text")
  assert string.contains(string.join(sent, "\n"), "Ended 3 min ago.")
  assert coverage_runner.subscriber_count(runner: started.runner) == 1

  // The tab ends: the runtime ends with it, and the runner drops its page.
  lustre.send(to: runtime, message: lustre.shutdown())
  event_wait.until("the runner to drop the ended runtime", fn() {
    coverage_runner.subscriber_count(runner: started.runner) == 0
  })
}

pub fn a_coverage_runtime_shows_the_age_its_timer_read_from_the_clock_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use stand_in <- rig.with_stand_in
  let started = rig.started(script: stand_in.script, cap_bytes: 1_000_000)

  // The runner keeps "run text", stamped with the clock at 0.
  let seen = process.new_subject()
  let tab = rig.another_page_joined(runner: started.runner, seen:)
  let _kept = await_kept(seen)
  process.kill(tab)
  event_wait.until("the runner to drop the closed tab", fn() {
    coverage_runner.subscriber_count(runner: started.runner) == 0
  })

  // A runtime with a short period starts with the clock at 0 and says the run
  // ended 0 s ago. The clock then moves three minutes, and nothing is sent to the
  // runtime but its own timer's reading: the page shows the age of that reading.
  let start =
    coverage.Start(
      runner: started.runner,
      clock_ms: fn() { login_clock.read(started.clock) },
      tick_ms: 20,
    )
  let assert Ok(runtime) = lustre.start_server_component(coverage.app(), start)
    as "the Coverage page's runtime started"
  let client = process.new_subject()
  lustre.send(to: runtime, message: server_component.register_subject(client))
  let first = dashboard_page_support.read_through(client, "run text")
  assert string.contains(string.join(first, "\n"), "Ended 0 s ago.")
  login_clock.set(started.clock, 180_000)
  let _later = dashboard_page_support.read_through(client, "Ended 3 min ago.")
  lustre.send(to: runtime, message: lustre.shutdown())
}

pub fn the_timer_of_a_coverage_runtime_ends_with_the_runtime_when_the_tab_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use stand_in <- rig.with_stand_in
  let started = rig.started(script: stand_in.script, cap_bytes: 1_000_000)

  // The period is longer than the test, so the timer is still waiting when the
  // tab ends. The process linked to the runtime, besides the test that started
  // it, is that timer. A tab that ends stops the runtime with a normal exit,
  // which a linked process that does not watch for it outlives.
  let start =
    coverage.Start(
      runner: started.runner,
      clock_ms: fn() { login_clock.read(started.clock) },
      tick_ms: ask_support.beyond_the_test_ms,
    )
  let assert Ok(runtime) = lustre.start_server_component(coverage.app(), start)
    as "the Coverage page's runtime started"
  let assert [timer] =
    list.filter(
      mailbox_support.linked(server_component.pid(runtime)),
      fn(linked) { linked != process.self() },
    )
    as "one process besides the test is linked to the runtime: its timer"
  assert process.is_alive(timer)
  lustre.send(to: runtime, message: lustre.shutdown())
  event_wait.until("the timer to end with its runtime", fn() {
    !process.is_alive(timer)
  })
}

// ---------------------------------------------------------------------------
// The dashboard

pub fn the_coverage_page_is_listed_in_the_navigation_once_and_its_path_is_served_by_its_own_runtimes_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")

  // The page list holds the Coverage page once, with its title and path, and
  // its runtime has a path of its own.
  let pages = dashboard.pages()
  let coverage_pages =
    list.filter(pages, fn(page) { page.key == dashboard_page.CoverageKey })
  assert list.map(coverage_pages, fn(page) { #(page.title, page.path) })
    == [#("Coverage", "/coverage")]
  assert dashboard_page.runtime_path(coverage.page()) == "/coverage-ws"
  // Every document links to it once.
  list.each(pages, fn(current) {
    let links =
      list.filter(
        markup.opening_tags(dashboard_page.document(pages:, current:), "a"),
        fn(tag) { markup.attribute_value(tag, "href") == Ok("coverage") },
      )
    assert list.length(links) == 1 as current.title
  })

  // The dashboard upgrades `/coverage-ws` to a runtime of the Coverage
  // factory, and to no other page's.
  use home <- dashboard_support.with_home
  let settings = dashboard_support.settings(home)
  let assert Ok(running) = dashboard.start(settings)
    as "the dashboard did not start"
  let #(connection, reply) =
    dashboard_support.handshake(
      port: settings.port,
      path: "/k/" <> dashboard_support.written_key(home:) <> "/coverage-ws",
      headers: [
        #("Origin", access.origin(settings.port)),
        ..dashboard_support.browser(port: settings.port)
      ],
    )
  assert reply.status == 101 as "the page's websocket was upgraded"
  event_wait.until("the Coverage runtime to start", fn() {
    factory_supervisor.count_children(running.coverage_runtimes) == 1
  })
  assert dashboard.runtime_count(running:) == 1
  dashboard_support.close(connection)
}
