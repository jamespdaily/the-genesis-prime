//// The Overview's poller and the process shell under it, with a page that is a
//// process of its own, a read the test answers by hand and a timer the test
//// drives, so no test waits on a clock. Expected values are the poller's rules:
//// the last page to leave takes nothing from the poller (the reading and the
//// history stay), a page that joins is handed that reading with every fact
//// that is old stale, and a read that ends after the last page left shows
//// nothing and adds no sample, though a page that joined meanwhile gets a fresh
//// read.

import genesis_prime/platform/health/report as health_report
import gleam/erlang/process.{type Pid, type Subject}
import gleam/int
import gleam/list
import support/already_there
import support/login_clock
import tools/dashboard/dashboard_reading_support as support
import tools/dashboard/dashboard_timer_support as timers
import tools/dashboard/history
import tools/dashboard/host
import tools/dashboard/host_reading.{
  type Reading, type Section, Fresh, Never, NoNewReading, ReadFailed, Stale,
  Unchanged,
}
import tools/dashboard/read_poll
import tools/dashboard/script
import tools/dashboard/subscribers
import tools/open_wait
import tools/owned_test

/// An interval and a deadline that no test reaches.
const day_ms = 86_400_000

/// A page: a process of its own, since the poller monitors the process that
/// owns a page's subject. It hands the test the subject and forwards what that
/// subject is sent to `seen`.
fn a_page(seen: Subject(item)) -> #(Pid, Subject(item)) {
  let handed = process.new_subject()
  let page =
    process.spawn_unlinked(fn() {
      let mine = process.new_subject()
      process.send(handed, mine)
      forward(from: mine, to: seen)
    })
  #(page, open_wait.received(from: handed, what: "the page's subject"))
}

fn forward(from from: Subject(item), to to: Subject(item)) -> Nil {
  process.send(to, process.receive_forever(from))
  forward(from:, to:)
}

/// How a fact is shown: fresh, stale and why, or never read.
fn how(section: Section(a)) -> String {
  case section {
    Fresh(read_ms:, ..) -> "fresh, read at " <> int.to_string(read_ms)
    Stale(cause: NoNewReading, read_ms:, ..) ->
      "stale for want of a new reading, read at " <> int.to_string(read_ms)
    Stale(cause: Unchanged, read_ms:, ..) ->
      "stale, unchanged, read at " <> int.to_string(read_ms)
    Stale(cause: ReadFailed(reason:), read_ms:, ..) ->
      "stale, " <> reason <> ", read at " <> int.to_string(read_ms)
    Never(reason:) -> "never read: " <> reason
  }
}

/// The sequence numbers of the history's samples, oldest first.
fn ring_seqs(reading: Reading) -> List(Int) {
  list.flat_map(reading.history.segments, fn(segment: history.Segment) {
    list.map(segment.samples, fn(sample) { sample.seq })
  })
}

/// What the state script prints with everything healthy and a health report of
/// sequence number `seq`, as a finished read.
fn read_with_seq(seq: Int) -> Result(script.Finished, script.Failure) {
  let report =
    health_report.Report(
      ..support.healthy_health(),
      seq:,
      uptime_ms: seq * 5000,
    )
  Ok(script.Finished(
    output: support.text(
      support.changed([support.Set("health_hex", support.record_hex(report))]),
    ),
    status: 0,
  ))
}

pub fn the_poller_keeps_its_reading_and_history_when_the_last_page_leaves_and_hands_a_joiner_the_reading_stale_test() -> Nil {
  use <- owned_test.run(5000)
  let events = process.new_subject()
  let starts = process.new_subject()
  let clock = login_clock.new()
  let name = process.new_name("dashboard_host_test_poller")
  let spec =
    host.supervised(
      settings: host.Settings(
        start_read: fn(deliver) { process.send(starts, deliver) },
        now_ms: fn() { login_clock.read(clock) },
        interval_ms: day_ms,
        deadline_ms: day_ms,
        arm: timers.arm(events),
      ),
      name:,
    )
  let assert Ok(started) = spec.start() as "the poller started"
  let poller = started.data
  let seen = process.new_subject()

  // A page joins, a read answers at 10 s, and the page is handed the reading
  // with the one sample of the health report the read found.
  let #(first, first_subject) = a_page(seen)
  read_poll.subscribe(poll: poller, subscriber: first_subject)
  let assert timers.Armed(..) =
    open_wait.received(from: events, what: "the timer the first page started")
  let first_read = open_wait.received(from: starts, what: "the first read")
  login_clock.set(clock, 10_000)
  first_read(read_with_seq(12))
  let first_reading =
    open_wait.received(from: seen, what: "the reading of the first read")
  assert ring_seqs(first_reading) == [12]
    as "the first reading holds the first report's sample"
  assert how(first_reading.server) == "fresh, read at 10000"

  // The last page leaves; the poller ends its timer, so it has handled the
  // page's end when the end of the timer is here.
  process.kill(first)
  let assert timers.Cancelled(..) =
    open_wait.received(
      from: events,
      what: "the end of the timer when the last page left",
    )

  // A page joins 10 s later and is handed that reading at once: the same
  // history, every fact read 10 s ago stale for want of a new reading, and the
  // health report, which goes stale only after 15 s of the same record, fresh.
  login_clock.set(clock, 20_000)
  let #(second, second_subject) = a_page(seen)
  read_poll.subscribe(poll: poller, subscriber: second_subject)
  let joiner =
    open_wait.received(
      from: seen,
      what: "the reading the poller hands the joiner",
    )
  assert ring_seqs(joiner) == [12] as "the joiner's reading holds the ring"
  assert joiner.composed_ms == 20_000 as "the joiner's reading is of this time"
  let stale = "stale for want of a new reading, read at 10000"
  assert [
      how(joiner.machine),
      how(joiner.server),
      how(joiner.connections),
      how(joiner.database),
      how(joiner.updater),
      how(joiner.live_lock),
      how(joiner.bots),
    ]
    == [stale, stale, stale, stale, stale, stale, stale]
    as "every fact read 10 s ago is stale"
  assert how(joiner.health) == "fresh, read at 10000"
    as "a report that changed 10 s ago is not yet stale"

  // The join started a read, and its answer goes on from the kept ring: one
  // sample more, in the same line.
  let second_read =
    open_wait.received(from: starts, what: "the read the joiner started")
  login_clock.set(clock, 22_000)
  second_read(read_with_seq(13))
  let after =
    open_wait.received(from: seen, what: "the reading of the second read")
  assert ring_seqs(after) == [12, 13]
    as "the second report adds a sample to the kept ring"
  process.kill(second)
}

/// The state of a poll of pages that are numbers and of reads that answer with
/// words: the reads it starts reach `starts` as the function that delivers
/// their answer.
type Rig {
  Rig(
    owner: Subject(read_poll.Message(Int, String)),
    starts: Subject(fn(String) -> Nil),
    seen: Subject(Int),
    start: read_poll.Start(String),
  )
}

fn a_rig() -> Rig {
  let starts = process.new_subject()
  Rig(
    owner: process.new_subject(),
    starts:,
    seen: process.new_subject(),
    start: fn(deliver) { process.send(starts, deliver) },
  )
}

fn a_poll(rig: Rig) -> read_poll.Poll(Int, String) {
  read_poll.new(
    owner: rig.owner,
    interval_ms: day_ms,
    deadline_ms: day_ms,
    arm: timers.arm(process.new_subject()),
  )
}

/// The poll after a page's request, and what it did.
fn asked(
  rig: Rig,
  poll: read_poll.Poll(Int, String),
  request: subscribers.Request(Int),
) -> #(read_poll.Poll(Int, String), read_poll.Happened(Int, String)) {
  read_poll.handle(
    poll:,
    message: read_poll.page_request(request),
    start: rig.start,
  )
}

/// A new page joins the poll.
fn joined(
  rig: Rig,
  poll: read_poll.Poll(Int, String),
) -> #(Pid, Subject(Int), read_poll.Poll(Int, String)) {
  let #(page, subject) = a_page(rig.seen)
  let #(poll, happened) = asked(rig, poll, subscribers.Join(subject))
  assert happened == read_poll.PageJoined(subscriber: subject)
    as "the page joined"
  #(page, subject, poll)
}

/// The page's process ends and the poll handles the end the poll's monitor
/// reports.
fn left(
  rig: Rig,
  poll: read_poll.Poll(Int, String),
  page: Pid,
) -> read_poll.Poll(Int, String) {
  process.kill(page)
  let ended =
    open_wait.selected(
      selector: subscribers.select_ended(process.new_selector(), fn(request) {
        request
      }),
      what: "the end of the page",
    )
  let #(poll, happened) = asked(rig, poll, ended)
  assert happened == read_poll.PageLeft(last: True) as "the last page left"
  poll
}

/// The read's answer, as the poll's own message and what it did.
fn answered(
  rig: Rig,
  poll: read_poll.Poll(Int, String),
  deliver: fn(String) -> Nil,
  answer: String,
) -> #(read_poll.Poll(Int, String), read_poll.Happened(Int, String)) {
  deliver(answer)
  let message =
    already_there.message(
      rig.owner,
      because: "deliver sends the answer to the owner, in this process, before it returns",
    )
  read_poll.handle(poll:, message:, start: rig.start)
}

pub fn a_read_that_ends_after_the_last_page_left_shows_nothing_and_adds_no_sample_test() -> Nil {
  use <- owned_test.run(5000)

  // No page is left: the answer is dropped, and no read starts.
  let rig = a_rig()
  let #(page, _subject, poll) = joined(rig, a_poll(rig))
  let deliver =
    already_there.message(
      rig.starts,
      because: "the first page's join started the read, and start sends its deliver function before handle returns",
    )
  let poll = left(rig, poll, page)
  let #(_poll, happened) = answered(rig, poll, deliver, "late")
  assert happened == read_poll.Nothing
    as "an answer after the last page left shows nothing"
  already_there.nothing(
    rig.starts,
    because: "no page is subscribed when the answer ends the read, so none starts",
  )

  // A page joined before the answer: the answer is still dropped, and the
  // page gets a fresh read, whose answer is shown.
  let rig = a_rig()
  let #(first, _first_subject, poll) = joined(rig, a_poll(rig))
  let deliver =
    already_there.message(
      rig.starts,
      because: "the first page's join started the read, and start sends its deliver function before handle returns",
    )
  let poll = left(rig, poll, first)
  let #(second, _second_subject, poll) = joined(rig, poll)
  already_there.nothing(
    rig.starts,
    because: "a read runs when the second page joins, so the join starts none",
  )
  let #(poll, happened) = answered(rig, poll, deliver, "late")
  assert happened == read_poll.Nothing
    as "an answer after the last page left shows nothing, though a page joined since"
  let fresh =
    already_there.message(
      rig.starts,
      because: "the page that joined meanwhile gets a fresh read when the unwanted one ends, and start sends its deliver function before handle returns",
    )
  let #(_poll, happened) = answered(rig, poll, fresh, "fresh")
  assert happened == read_poll.ReadAnswered(answer: "fresh")
    as "the fresh read's answer is shown"
  process.kill(second)
}
