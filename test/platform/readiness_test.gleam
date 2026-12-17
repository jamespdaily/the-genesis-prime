//// The readiness ask and what the server says of it. Expected values come
//// from these places.
//// - The card's tests: the ready line is printed only after one `select 1`
////   returned; with the database unreachable until the deadline the server
////   logs a warning "the database is unreachable", prints no ready line and
////   answers a login `Unavailable`, as it did before the ask existed; the
////   ask watches the server's tree, so a tree that ends is no unreachable
////   database.
//// - The store's answer for a database that is away is `Unavailable`
////   (`genesis_prime/platform/store/store`), which the login maps to the client's refusal.
//// - The times are the server's choice (`genesis_prime`): the tests use shorter
////   ones so a database that never answers ends the ask in a fraction of a
////   second.

import genesis_prime
import genesis_prime/platform/migration.{Migration, NotApplied, Recorded}
import genesis_prime/platform/readiness
import genesis_prime/platform/service/service.{type Sent, ToWorker}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/store/store.{FindAccount, Login, Unavailable}
import genesis_prime/platform/store/worker.{type Probed, Reached, Unreached}
import genesis_prime/root/application
import genesis_prime/root/server
import gleam/erlang/process.{type Pid, type Subject}
import gleam/list
import gleam/option
import gleam/string
import platform/readiness_support
import platform/store/account_store_support
import pog
import root/application_support
import root/ask_support
import support/already_there
import support/database_support
import support/driven_time
import support/login_support
import support/mailbox_support
import tools/log_capture
import tools/open_wait
import tools/owned_test

/// What a test sends the process that holds the probe's answer back: let it go.
type Release {
  Release
}

/// The ask's times in these tests: a quarter of a second in all.
fn short() -> readiness.Settings {
  readiness.Settings(within_ms: 250, attempt_ms: 100, pause_ms: 20)
}

pub fn the_ask_ends_only_after_the_probe_is_answered_test() -> Nil {
  use <- owned_test.run(30_000)
  let second = Migration(name: "0001_second", sha256: string.repeat("b", 64))
  let held = process.new_subject()
  let outcomes = process.new_subject()
  let tree = process.spawn_unlinked(process.sleep_forever)
  let _asker =
    process.spawn_unlinked(fn() {
      process.send(
        outcomes,
        readiness.await(
          probe: fn(reply) { Ok(held_probe(held:, reply:)) },
          tree: option.Some(process.monitor(tree)),
          settings: patient(),
          files: [second],
        ),
      )
    })
  let release = open_wait.received(from: held, what: "the ask's probe")
  process.send(release, Release)
  // The worker's answer lacks the second file's migration, so the refusal is
  // an outcome only the answer can give: an outcome from before the release
  // would be another one, and is the first message read.
  assert open_wait.received(
      from: outcomes,
      what: "the outcome of the ask after its probe was answered",
    )
    == readiness.MigrationsRefused(NotApplied("0001_second"))
    as "the answer Reached, without the second migration, gives the refusal"
}

pub fn a_probe_that_reached_a_database_missing_a_migration_ends_the_ask_with_a_refusal_test() -> Nil {
  use <- owned_test.run(30_000)
  let tree = process.spawn_unlinked(process.sleep_forever)
  let first = Migration(name: "0000_first", sha256: string.repeat("a", 64))
  let second = Migration(name: "0001_second", sha256: string.repeat("b", 64))
  let asked = process.new_subject()
  assert readiness.await(
      probe: fn(reply) {
        process.send(asked, Nil)
        Ok(answering(
          reply:,
          probed: Reached(recorded: Recorded([first])),
          times: 1,
        ))
      },
      tree: option.Some(process.monitor(tree)),
      settings: patient(),
      files: [first, second],
    )
    == readiness.MigrationsRefused(NotApplied("0001_second"))
    as "the database answered but lacks the second file's migration: the ask ends with the refusal"
  assert list.length(already_there.drained(
      asked,
      because: "the probe closure ran in this process and await has returned",
    ))
    == 1
    as "and does not ask again"
}

/// The ask's times when the answer is what the test checks, not the wait: the
/// server's own, 30 s in all, so no machine is too slow for an attempt. An ask
/// that is answered ends at once.
fn patient() -> readiness.Settings {
  readiness.Settings(within_ms: 30_000, attempt_ms: 30_000, pause_ms: 20)
}

/// A probe worker that sends `held` the subject that lets it go, then answers
/// `Reached` once it has been let go.
fn held_probe(
  held held: Subject(Subject(Release)),
  reply reply: fn(Probed) -> Nil,
) -> Sent {
  let worker =
    process.spawn(fn() {
      let release = process.new_subject()
      process.send(held, release)
      let Release =
        open_wait.received(from: release, what: "the test to let the probe go")
      reply(Reached(recorded: Recorded([])))
    })
  ToWorker(pid: worker)
}

/// A stand-in for the tree that a test ends while the ask waits. Erlang orders
/// signals only per sender, so the asker's monitor and the test's kill can
/// reach the tree in either order, and a monitor that arrives second reports
/// `noproc`, not the kill. The asker sends the tree a message after it
/// monitors, and a message from the same sender arrives after the monitor; the
/// tree then tells `watched`, and only then does the test kill it.
fn watched_tree(
  inboxes inboxes: Subject(Subject(Nil)),
  watched watched: Subject(Nil),
) -> Pid {
  process.spawn_unlinked(fn() {
    let inbox = process.new_subject()
    process.send(inboxes, inbox)
    let Nil =
      open_wait.received(from: inbox, what: "the asker to say it monitors me")
    process.send(watched, Nil)
    process.sleep_forever()
  })
}

pub fn the_ask_ends_with_the_trees_end_when_the_tree_ends_while_it_waits_test() -> Nil {
  use <- owned_test.run(30_000)
  let inboxes = process.new_subject()
  let watched = process.new_subject()
  let tree = watched_tree(inboxes:, watched:)
  let inbox = open_wait.received(from: inboxes, what: "the tree's inbox")
  let asked = process.new_subject()
  let outcomes = process.new_subject()
  let _asker =
    process.spawn_unlinked(fn() {
      let monitor = process.monitor(tree)
      process.send(inbox, Nil)
      process.send(
        outcomes,
        readiness.await(
          probe: fn(_reply) {
            // A worker that never answers.
            let worker = process.spawn_unlinked(process.sleep_forever)
            process.send(asked, worker)
            Ok(ToWorker(pid: worker))
          },
          tree: option.Some(monitor),
          settings: readiness.Settings(
            within_ms: 30_000,
            attempt_ms: 30_000,
            pause_ms: 20,
          ),
          files: [],
        ),
      )
    })
  let worker = open_wait.received(from: asked, what: "the ask's probe")
  let worker_ended = process.monitor(worker)
  let Nil =
    open_wait.received(
      from: watched,
      what: "the tree to hold the ask's monitor",
    )
  process.kill(tree)
  let assert readiness.TreeEnded(reason: process.Killed) =
    open_wait.received(
      from: outcomes,
      what: "the ask's outcome once the tree ended",
    )
  let _reason =
    ask_support.ended(
      watched: worker_ended,
      what: "the ask's probe to end with its tree",
    )
  Nil
}

pub fn an_ask_the_database_never_answers_keeps_asking_until_its_time_runs_out_test() -> Nil {
  use <- owned_test.run(30_000)
  // Every attempt is answered at once, so the ask is back in a few
  // milliseconds: only the time it was given keeps it from giving up after the
  // first failure.
  let settings =
    readiness.Settings(within_ms: 500, attempt_ms: 20, pause_ms: 100)
  let outcomes = process.new_subject()
  let tree = process.spawn_unlinked(process.sleep_forever)
  let started_ms = runtime.now().monotonic_ms
  let _asker =
    process.spawn_unlinked(fn() {
      process.send(
        outcomes,
        readiness.await(
          probe: fn(reply) {
            Ok(answering(reply:, probed: Unreached, times: 1))
          },
          tree: option.Some(process.monitor(tree)),
          settings: settings,
          files: [],
        ),
      )
    })
  assert open_wait.received(
      from: outcomes,
      what: "the ask's outcome once no attempt reached the database",
    )
    == readiness.DatabaseUnreachable
    as "no attempt reached the database, so the ask gives up"
  assert runtime.now().monotonic_ms - started_ms >= settings.within_ms
    as "and only when its time has run out, not at the first failure"
}

pub fn an_ask_waits_a_whole_pause_after_each_attempt_that_failed_before_it_asks_again_test() -> Nil {
  use <- owned_test.run(30_000)
  // The pause is far longer than an attempt, so an ask that paused for an
  // attempt's time would come much sooner than a pause after the one before.
  let settings =
    readiness.Settings(within_ms: 30_000, attempt_ms: 20, pause_ms: 100)
  let asked = process.new_subject()
  let outcomes = process.new_subject()
  let tree = process.spawn_unlinked(process.sleep_forever)
  let _asker =
    process.spawn_unlinked(fn() {
      // The first two attempts fail and the one after them reaches the
      // database. The asker takes each in turn, so what an attempt gets does
      // not depend on how long any attempt waited.
      let answers = process.new_subject()
      list.each([Unreached, Unreached], process.send(answers, _))
      process.send(
        outcomes,
        readiness.await(
          probe: fn(reply) {
            process.send(asked, runtime.now().monotonic_ms)
            let probed = case
              already_there.look(
                answers,
                because: "this asker queued every answer before the ask, and the probe runs in it",
              )
            {
              Ok(failed) -> failed
              Error(Nil) -> Reached(recorded: Recorded([]))
            }
            Ok(answering(reply:, probed:, times: 1))
          },
          tree: option.Some(process.monitor(tree)),
          settings: settings,
          files: [],
        ),
      )
    })
  assert open_wait.received(
      from: outcomes,
      what: "the ask's outcome once the third attempt reached the database",
    )
    == readiness.Ready
    as "the third attempt reached the database"
  let times =
    already_there.drained(
      asked,
      because: "the asker sent its outcome after every probe, and the outcome was read",
    )
  assert list.length(times) >= 3
    as "at least one attempt for each failed answer"
  assert list.all(list.window_by_2(times), fn(pair) {
    pair.1 - pair.0 >= settings.pause_ms
  })
    as "each ask came a whole pause after the one before, not after the attempt's own time"
}

/// A probe worker that answers `probed` `times` times at once and ends.
fn answering(
  reply reply: fn(Probed) -> Nil,
  probed probed: Probed,
  times times: Int,
) -> Sent {
  let worker =
    process.spawn_unlinked(fn() {
      list.repeat(Nil, times)
      |> list.each(fn(_) { reply(probed) })
    })
  ToWorker(pid: worker)
}

pub fn an_ask_leaves_no_answer_behind_in_its_mailbox_test() -> Nil {
  use <- owned_test.run(30_000)
  let outcomes = process.new_subject()
  let tree = process.spawn_unlinked(process.sleep_forever)
  let _asker =
    process.spawn_unlinked(fn() {
      let outcome =
        readiness.await(
          probe: fn(reply) {
            Ok(answering(reply:, probed: Unreached, times: 3))
          },
          tree: option.Some(process.monitor(tree)),
          settings: short(),
          files: [],
        )
      process.send(outcomes, #(outcome, mailbox_support.queued(process.self())))
    })
  assert open_wait.received(
      from: outcomes,
      what: "the ask's outcome and the answers left in its mailbox",
    )
    == #(readiness.DatabaseUnreachable, 0)
    as "the answers of each attempt beyond the one the ask took are dropped, so none stays in the mailbox of the process that asked"
}

/// A server on a database that does not exist as a server: its pool's port has
/// no Postgres, and its connection waits are short. Every clock of its tree is
/// the driven clock `time`.
fn unreachable_settings(time time: driven_time.Time) -> server.Settings {
  let shared = database_support.shared()
  login_support.settings(
    time:,
    pool: database_support.config(
      for: shared.settings,
      database: "unreachable",
      pool_name: process.new_name("pool"),
      pool_size: 1,
    )
      |> pog.port(1)
      |> pog.queue_target(50)
      |> pog.queue_interval(100),
  )
}

/// What a process that serves a tree under the application's root sends the
/// test.
type Serving {
  Serving(serving: Pid, tree: Pid, said: Subject(String))
}

/// Starts the tree under the application's root with `settings` in a process
/// of its own, which serves it with the ask `ready` and the real probe,
/// saying the lines to the subject, and logs what it logs to `logged`.
fn serve_in_a_process(
  settings settings: server.Settings,
  ready ready: readiness.Settings,
  logged logged: Subject(#(String, String)),
) -> Serving {
  let said = process.new_subject()
  let started = process.new_subject()
  let waiting = process.new_subject()
  let serving =
    process.spawn_unlinked(fn() {
      let go = process.new_subject()
      process.send(waiting, go)
      let Nil = open_wait.received(from: go, what: "the test to be ready")
      let assert Ok(tree) = application.start_server(settings:)
        as "the tree started under the application's root"
      process.send(started, tree.pid)
      genesis_prime.serve(
        tree:,
        settings:,
        tables: 7,
        ready:,
        probe: fn(reply) { worker.probe(store: settings.store, reply:) },
        migrations: genesis_prime.load_migrations(),
        say: fn(line) { process.send(said, line) },
      )
    })
  let go =
    open_wait.received(
      from: waiting,
      what: "the process to wait for the capture",
    )
  let _capture = log_capture.start(from: serving, into: logged)
  process.send(go, Nil)
  let tree =
    open_wait.received(from: started, what: "the process to start the tree")
  application_support.guard(tree)
  Serving(serving:, tree:, said:)
}

/// Ends the process that serves, then stops the tree it started.
fn stop(serving: Serving) -> Nil {
  process.kill(serving.serving)
  application_support.stop(serving.tree)
}

// Whole server: the ready line and the login's Unavailable answer come from the real server's start against a database that does or does not answer, which no layer below holds
pub fn a_database_that_does_not_answer_gets_a_warning_no_ready_line_and_a_login_answered_unavailable_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let settings = unreachable_settings(time:)
  let logged = process.new_subject()
  let serving = serve_in_a_process(settings:, ready: short(), logged:)
  let assert #("warning", line) =
    open_wait.received(
      from: logged,
      what: "the server's warning that the ask's time ran out",
    )
  assert string.contains(line, "the database is unreachable")
  already_there.nothing(
    serving.said,
    because: "the serving process logs the warning for the first ask's outcome before it acts on that outcome, so a line for the first ask would come after the warning; this look shows only that none came before it, and the later asks meet the same unreachable database",
  )
  let #(_sent, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      worker.ask(
        settings.store,
        Login(request: FindAccount(login_name: "jim")),
        account_store_support.ask_deadline(),
        reply,
      )
    })
  assert answer == Unavailable
    as "a login's read of the store is answered Unavailable, as it was before the ask"
  stop(serving)
}

// Whole server: the ready line and the login's Unavailable answer come from the real server's start against a database that does or does not answer, which no layer below holds
pub fn a_database_that_answers_gets_the_ready_line_once_the_probe_returns_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let time = driven_time.new()
  let settings =
    login_support.settings(
      time:,
      pool: database_support.config(
        for: shared.settings,
        database: database_support.new_database(on: shared),
        pool_name: process.new_name("pool"),
        pool_size: 2,
      ),
    )
  let serving =
    serve_in_a_process(
      settings:,
      ready: readiness_support.settings(),
      logged: process.new_subject(),
    )
  let line =
    open_wait.received(
      from: serving.said,
      what: "the server's ready line once the database answered",
    )
  assert string.starts_with(line, "the server loaded 7 game tables and serves")
    as "the line names the tables the server loaded, as the live-play scripts read it"
  stop(serving)
}
