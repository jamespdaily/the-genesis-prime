//// The looker as the second child of the status supervisor (`genesis_prime/platform/health/status`
//// and `looker.supervised`): what a crash of either child does to the other, what a restart
//// leaves of the looker's ask table, what happens when the shared restart budget runs out, and
//// the children's order and settings. The ticks and the deadlines of the looker's waits are driven
//// by hand (`health_support`, `look_support`), so no test names a period or waits out a bound.
//// The dashboard is a development tool, so the client has no say. Expected values come from these
//// places.
//// - OTP `supervisor.erl`: a one-for-one supervisor starts a permanent child that ends again, in
////   its place, and the other children keep their processes; a supervisor whose restart intensity
////   is exceeded ends with the reason `shutdown` (line 1441), and a temporary child that ends is
////   not started again. The status supervisor's budget is 3 restarts in 60 seconds, shared by its
////   children (`status.gleam`).
//// - The counters outlive the looker (`looker.gleam`, "Gaps"): a restarted looker goes on from
////   the last `seq` and its `generation` rises by one, and it loses its table of outstanding
////   asks.
//// - The settings' shutdown time is the child's own (`blocked_test.gleam`, the shutdown row).

import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/health/health.{Deadline, ForAnswers, Settings}
import genesis_prime/platform/health/look.{MapEntry, NotAnswering}
import genesis_prime/platform/health/status
import gleam/erlang/process.{type Pid}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/otp/actor
import gleam/otp/static_supervisor as supervisor
import gleam/otp/supervision
import root/ask_support
import support/event_wait
import support/health_support
import support/look_support
import support/mailbox_support
import support/recording_support
import support/supervisor_children.{ChildSettings}
import tools/open_wait
import tools/owned_test

/// The map of World 3460 (the ship).
const ship = MapId(world_id: 3460, instance: 0)

// ── A crash of one child ────────────────────────────────────────────────────

/// Source: `status.gleam` (one-for-one) and OTP `supervisor.erl` (the other children keep their
/// processes); the counters outlive the looker, so the replacement's record is the next `seq`
/// and the next `generation` (`looker.gleam`, "Gaps").
pub fn a_looker_that_ends_is_restarted_and_the_sampler_keeps_its_process_and_goes_on_writing_test() -> Nil {
  use <- owned_test.run(30_000)
  health_support.with_both(fn(rig, look) {
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(status, sampler, _looker) = health_support.start_both(rig, look)
    let #(sampler_pid, looker_pid) = health_support.sampler_and_looker(status)
    let _first = look_support.record(look, seq: 1, generation: 1)

    process.kill(looker_pid)
    let #(sampler_after, replacement) =
      health_support.restarted(status, killed: looker_pid)
    assert sampler_after == sampler_pid
      as "the sampler keeps its process when the looker ends"
    let looker = look_support.await_tick(look)
    assert health_support.pid_of(looker) == replacement
      as "the looker's first tick is the replacement's"
    let _next = look_support.record(look, seq: 2, generation: 2)

    let _sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 20, total: 200),
      )
    let _written = health_support.whole_record(rig, seq: 2, generation: 1)
    assert process.is_alive(sampler_pid)
      as "the sampler is the process it was, and it wrote its next record"
  })
}

/// Source: as the test above, the other way: `status.gleam` (one-for-one) and OTP
/// `supervisor.erl`.
pub fn a_sampler_that_ends_is_restarted_and_the_looker_keeps_its_process_and_goes_on_writing_test() -> Nil {
  use <- owned_test.run(30_000)
  health_support.with_both(fn(rig, look) {
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(status, _sampler, looker) = health_support.start_both(rig, look)
    let #(sampler_pid, looker_pid) = health_support.sampler_and_looker(status)
    let _first = health_support.whole_record(rig, seq: 1, generation: 1)

    // The replacement's first tick takes the reading put before the kill.
    health_support.feed(rig, health_support.reading(active: 20, total: 200))
    process.kill(sampler_pid)
    let #(replacement, looker_after) =
      health_support.restarted(status, killed: sampler_pid)
    assert looker_after == looker_pid
      as "the looker keeps its process when the sampler ends"
    let replaced = health_support.await_tick(rig)
    assert health_support.pid_of(replaced) == replacement
      as "the sampler's first tick is the replacement's"
    let _next = health_support.whole_record(rig, seq: 2, generation: 2)

    let _looker = look_support.tick(look, looker)
    let _written = look_support.record(look, seq: 2, generation: 1)
    assert health_support.pid_of(looker) == looker_pid
      as "the looker is the process it was, and it wrote its next record"
  })
}

// ── A restart loses the ask table ───────────────────────────────────────────

/// Waits until the held stand-in has been sent `count` `Look`s; one more than `count` fails the
/// test at once. A `Look` is a message that came by a subject; the stand-in is suspended, so
/// none is taken.
fn holds_looks(held: look_support.Standin, count: Int) -> Nil {
  event_wait.until(
    "the held stand-in holds " <> int.to_string(count) <> " Looks",
    fn() {
      let held_looks = mailbox_support.tagged_by_reference(held.pid)
      assert held_looks <= count
        as "the held stand-in holds one Look for each life of the looker and no more"
      held_looks == count
    },
  )
}

/// Source: the design (the table of outstanding asks lives in the looker, so a replacement has
/// none; `looker.gleam`, "Gaps": at most the restart intensity in extra Looks to a map that is
/// blocked); `status.gleam` (3 restarts in 60 s). The stand-in is suspended throughout, so it
/// takes no `Look` and answers none.
pub fn a_looker_restart_loses_its_outstanding_asks_and_a_blocked_map_holds_at_most_one_look_more_for_each_restart_test() -> Nil {
  use <- owned_test.run(30_000)
  health_support.with_both(fn(rig, look) {
    let held = look_support.standin(map: ship, incarnation: 1)
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    ask_support.while_suspended(process: held.pid, body: fn() {
      look_support.give_listing(look, [held])
      let #(status, _sampler, first) = health_support.start_children(rig)

      // Three kills, each in the middle of the collection of a life that has asked the held map.
      let fourth =
        list.fold([1, 2, 3], first, fn(current, life) {
          let _asked =
            look_support.deadline_asked(
              look,
              Deadline(tick: life, wait: ForAnswers),
            )
          holds_looks(held, life)
          process.kill(current)
          let #(_sampler, next) =
            health_support.restarted(status, killed: current)
          next
        })

      // The fourth life asks again: the ask of the third is not in its table.
      let asked =
        look_support.deadline_asked(look, Deadline(tick: 4, wait: ForAnswers))
      holds_looks(held, 4)
      let fourth_subject =
        look_support.run_out(look, asked:, looker: fourth, held: [held.pid])
      let written = look_support.record(look, seq: 4, generation: 4)
      assert written.maps == Some([MapEntry(map: ship, outcome: NotAnswering)])
        as "the fourth life lists the held map not answering"

      // Within a life the ask stays outstanding: the next tick asks no more.
      let _next = look_support.tick(look, fourth_subject)
      let _written = look_support.record(look, seq: 5, generation: 4)
      holds_looks(held, 4)
    })
  })
}

// ── The shared restart budget ───────────────────────────────────────────────

/// A child of the status supervisor to end.
type Which {
  Sampler
  Looker
}

/// Source: OTP `supervisor.erl:1441` (a supervisor that exceeds its restart intensity ends with
/// the reason `shutdown`, taking its children, and a temporary child that ends is not started
/// again and does not count against its parent); `status.gleam` (one budget for both children,
/// temporary supervisor); the same shape for the sampler alone in `sampler_test.gleam`. A row for
/// each mix of the two children.
pub fn a_looker_killed_once_more_than_the_budget_ends_the_status_supervisor_with_both_children_and_the_parent_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("the looker four times", [Looker, Looker, Looker, Looker]),
      #("the sampler twice and the looker twice", [
        Sampler,
        Looker,
        Sampler,
        Looker,
      ]),
    ],
    fn(row) {
      let #(name, kills) = row
      health_support.with_both(fn(rig, look) {
        health_support.feed(rig, health_support.reading(active: 10, total: 100))
        let siblings = process.new_subject()
        let assert Ok(actor.Started(pid: parent, ..)) =
          supervisor.new(supervisor.OneForOne)
          |> supervisor.restart_tolerance(intensity: 3, period: 60)
          |> supervisor.add(status.supervised(rig.settings))
          |> supervisor.add(health_support.sibling(siblings))
          |> supervisor.start
          as { name <> ": the parent starts" }
        let sibling_pid = open_wait.received(siblings, "the sibling's start")
        let assert [status_pid, only_sibling] =
          supervisor_children.in_start_order(parent)
          as {
            name <> ": the parent runs the status supervisor, then the sibling"
          }
        assert only_sibling == sibling_pid
        // Both children stand before either is waited for, so a status supervisor without the
        // looker fails here and does not wait for a tick that never comes.
        let _children = health_support.sampler_and_looker(status_pid)
        let _sampler = health_support.await_tick(rig)
        let _looker = look_support.await_tick(look)

        // Three kills are restarted: the replacement of a sampler takes the reading put before.
        let #(first_three, rest) = list.split(kills, 3)
        let last =
          list.fold(
            first_three,
            health_support.sampler_and_looker(status_pid),
            fn(current, which) {
              let killed = kill_of(rig, current, which)
              health_support.restarted(status_pid, killed:)
            },
          )

        // The fourth ends the status supervisor, with the reason a supervisor gives that is out
        // of restarts, and takes both its children.
        let assert [final] = rest as "the row has four kills"
        let monitor = mailbox_support.monitor_in_place(status_pid)
        let #(sampler_pid, looker_pid) = last
        let _killed = kill_of(rig, last, final)
        assert ask_support.ended(
            watched: monitor,
            what: "the status supervisor's end",
          )
          == ask_support.shutdown()
          as { name <> ": the status supervisor ends with the reason shutdown" }
        assert !process.is_alive(sampler_pid) && !process.is_alive(looker_pid)
          as { name <> ": both children are gone with it" }
        assert process.is_alive(parent) as { name <> ": the parent goes on" }
        assert supervisor_children.in_start_order(parent) == [sibling_pid]
          as {
            name
            <> ": the status supervisor stays down and the sibling keeps its process"
          }
        // The parent's budget is whole: it restarts its sibling three times and stays up.
        let last_sibling =
          list.fold([1, 2, 3], sibling_pid, fn(current, _crash) {
            process.kill(current)
            let next = open_wait.received(siblings, "the sibling's restart")
            assert next != current
              as { name <> ": the sibling is a new process" }
            next
          })
        assert process.is_alive(parent)
          as { name <> ": the parent survives three crashes of its sibling" }
        assert supervisor_children.in_start_order(parent) == [last_sibling]
          as { name <> ": the status supervisor is still not restarted" }
      })
    },
  )
}

/// Ends the child `which` of the pair, after a reading for the sampler's replacement; returns
/// the process it ended.
fn kill_of(rig: health_support.Rig, pair: #(Pid, Pid), which: Which) -> Pid {
  let #(sampler, looker) = pair
  let killed = case which {
    Sampler -> {
      health_support.feed(rig, health_support.reading(active: 10, total: 100))
      sampler
    }
    Looker -> looker
  }
  process.kill(killed)
  killed
}

// ── The children's order and settings ───────────────────────────────────────

/// Source: `status.gleam` (the sampler, then the looker when the settings hold a look; every
/// child permanent with the settings' shutdown time, `sampler.supervised`); the shutdown time in
/// the settings is one no other test uses, so the production 1000 ms cannot satisfy it by
/// chance.
pub fn the_status_supervisors_children_in_start_order_are_the_sampler_then_the_looker_both_permanent_with_the_settings_shutdown_time_and_only_the_sampler_when_the_look_is_off_test() -> Nil {
  use <- owned_test.run(30_000)
  let shutdown_ms = 12_345
  let permanent = ChildSettings(supervision.Permanent, Some(shutdown_ms))

  health_support.with_both(fn(rig, look) {
    let rig =
      health_support.Rig(
        ..rig,
        settings: Settings(..rig.settings, shutdown_ms:),
      )
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(status, sampler, looker) = health_support.start_both(rig, look)
    assert supervisor_children.in_start_order(status)
      == [health_support.pid_of(sampler), health_support.pid_of(looker)]
      as "the sampler is started first, then the looker"
    assert supervisor_children.settings_in_start_order(status)
      == [permanent, permanent]
      as "both children are permanent, with the settings' shutdown time"
  })

  recording_support.in_folder(fn(folder) {
    let rig = health_support.rig(folder:)
    let rig =
      health_support.Rig(
        ..rig,
        settings: Settings(..rig.settings, shutdown_ms:),
      )
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(status, sampler) = health_support.start(rig)
    assert supervisor_children.in_start_order(status)
      == [health_support.pid_of(sampler)]
      as "with no look the status supervisor runs the sampler alone"
    assert supervisor_children.settings_in_start_order(status) == [permanent]
      as "and the sampler's settings are the same"
  })
}
