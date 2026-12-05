//// The sampler and its status supervisor (`genesis_prime/platform/health/sampler` and
//// `status`): what each tick writes, what a restart, a failed write and a late write leave in
//// the file, and what the status supervisor's end does to its parent. The ticks are driven by
//// hand (`health_support`), so no test names a clock. The dashboard is a development tool, so
//// the client has no say: the evidence is OTP's documented behaviour and the measurements on
//// issue 1805 (comment "Design"), named in each test.

import genesis_prime/platform/health/health
import genesis_prime/platform/health/report.{type Report, Counts, Report}
import genesis_prime/platform/health/status
import genesis_prime/platform/health/tree
import gleam/bit_array
import gleam/dict
import gleam/erlang/atom
import gleam/erlang/process.{type Pid, type Subject}
import gleam/list
import gleam/option.{None, Some}
import gleam/otp/actor
import gleam/otp/static_supervisor as supervisor
import gleam/otp/supervision
import gleam/string
import simplifile
import support/already_there
import support/event_wait
import support/factory_support
import support/health_logger_support
import support/health_support.{type Rig, Rig}
import support/late_write
import support/recording_support
import support/supervisor_children
import tools/log_capture
import tools/open_wait
import tools/owned_test
import unitest

/// The report of another VM with every field at its widest, for a file that held it before.
fn a_long_report(seq seq: Int) -> Report {
  Report(
    generation: 7,
    seq:,
    uptime_ms: 99_999_999_999,
    busy_share: Some(0.123456789012345),
    memory_bytes: 99_999_999_999,
    processes: 99_999,
    log: Some(Counts(
      warning: 99_999_999,
      error: 99_999_999,
      critical_or_worse: 99_999_999,
    )),
    tree: None,
  )
}

/// The report of another VM with every field at its narrowest, for a file that held it before.
fn a_short_report(seq seq: Int) -> Report {
  Report(
    generation: 7,
    seq:,
    uptime_ms: 5,
    busy_share: None,
    memory_bytes: 1,
    processes: 1,
    log: None,
    tree: None,
  )
}

fn framed(report_of: Report) -> String {
  report.frame(report.encode(report_of))
}

// ── The first tick ──────────────────────────────────────────────────────────

/// Source: the design's "Why a boot clear is not part of the design": every write truncates, so
/// the first tick replaces any record that was there; `unix_prim_file.c:147` (a write-only
/// open truncates; measured "XY" over "0123456789"). The first reading has no earlier one, so
/// its share is null (the design's "The report").
pub fn the_first_tick_writes_attempt_1_with_every_field_and_a_null_busy_share_replaces_an_earlier_vms_record_and_leaves_nothing_else_in_the_folder_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows = [
    #("a new folder", None, []),
    #(
      "a file that holds a whole record of another VM with a higher seq",
      Some(a_short_report(seq: 900)),
      [],
    ),
    // Source: `supervisor.erl:1213-1224`'s reply needs a process; with none holding a name the
    // entry is null, and the tree is an object with the five names.
    #(
      "five supervisors watched, none of them started",
      None,
      health_support.nobody_holds(),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, before, watched) = row
    recording_support.in_folder(fn(folder) {
      let rig =
        health_support.rig(folder:)
        |> health_support.watching(watched, bound_ms: 200)
      case before {
        Some(old) -> {
          let assert Ok(Nil) = simplifile.write(rig.file, framed(old))
            as "the earlier record is written"
          Nil
        }
        None -> Nil
      }
      health_support.feed(rig, health_support.reading(active: 10, total: 100))
      let #(_status, _sampler) = health_support.start(rig)
      let text = health_support.text(rig)
      let assert Ok(json_text) = report.unframe(text)
        as { name <> ": the file holds exactly one whole record" }
      assert health_support.keys_of(json_text)
        == [
          "busy_share", "generation", "log", "memory_bytes", "processes", "seq",
          "tree", "uptime_ms", "v",
        ]
        as { name <> ": the report's nine fields" }
      let first = health_support.whole_record(rig, seq: 1, generation: 1)
      assert first.busy_share == None
        as { name <> ": the first reading has no earlier one" }
      assert first.tree
        == case watched {
          [] -> None
          _ -> Some(health_support.all_null())
        }
        as {
          name
          <> ": nothing watched is a null tree, five unnamed are five null entries"
        }
      assert first.memory_bytes > 0 as { name <> ": the VM's memory" }
      assert first.processes > 0 as { name <> ": the VM's processes" }
      assert simplifile.read_directory(folder) == Ok(["health.rec"])
        as { name <> ": no file but the record is ever in the folder" }
    })
  })
}

// ── A restarted sampler ─────────────────────────────────────────────────────

/// Source: the sampler's state is its own previous reading (the design's "Processes and
/// ownership"), so a replacement has none; the maths is test 1. Shares: (40-10)/(200-100) and
/// (560-500)/(1100-1000).
pub fn a_restarted_sampler_has_no_busy_share_in_its_first_report_and_the_share_of_its_own_two_readings_in_its_second_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    // The creatures' factory supervisor is restarted by its parent between the first sampler's
    // second tick and the sampler's own restart.
    let creatures = factory_support.new_name("creatures_of_the_restart_row")
    let _parent =
      factory_support.start(
        supervisor.OneForOne,
        intensity: 3,
        period: 10,
        names: [creatures],
      )
    let rig =
      health_support.rig(folder:)
      |> health_support.watching(
        [health.watch(tree.Creatures, creatures)],
        bound_ms: 60_000,
      )
    let counted = fn(restarts: Int) {
      Some(dict.from_list([#(tree.Creatures, Some(tree.Counted(0, restarts)))]))
    }
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(_status, sampler) = health_support.start(rig)
    assert health_support.facts(rig) == #(None, 1, 1)
      as "tick 1: no earlier reading, generation 1"
    assert health_support.tree_of(rig) == counted(0)
      as "tick 1: the supervisor is seen the first time, no restart"
    let sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 40, total: 200),
      )
    assert health_support.facts(rig) == #(Some(0.3), 1, 2)
      as "tick 2: the share of its two readings"
    assert health_support.tree_of(rig) == counted(0)
      as "tick 2: the same supervisor, no restart"

    // The supervisor's restart is not seen by the sampler that is killed next.
    let killed_supervisor = factory_support.kill(creatures)
    let _restarted =
      factory_support.restarted(creatures, killed: killed_supervisor)

    // The replacement's first tick takes the reading put before the kill.
    health_support.feed(rig, health_support.reading(active: 500, total: 1000))
    health_support.kill(sampler)
    let sampler = health_support.await_tick(rig)
    assert health_support.facts(rig) == #(None, 2, 3)
      as "tick 3: the replacement does not pair its reading with the killed sampler's"
    assert health_support.tree_of(rig) == counted(0)
      as "tick 3: the restart before the sampler's own is not counted, the stated reset"
    let _sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 560, total: 1100),
      )
    assert health_support.facts(rig) == #(Some(0.6), 2, 4)
      as "tick 4: the share of the replacement's two readings"
    assert health_support.tree_of(rig) == counted(0)
      as "tick 4: still no restart seen by the replacement"
  })
}

// ── The real reading ────────────────────────────────────────────────────────

/// Source: OTP `erlang.erl:9205-9207` (`scheduler_wall_time` gives `undefined` until the runtime
/// has a sample) and `dev/load/load_sample_ffi.erl:53-71`, which waits for a valid sample by
/// event and never for a time. The wait has no limit of its own, so a runtime that never gives
/// a sample shows as the test's deadline, never as a pass.
pub fn the_real_scheduler_reading_gives_a_busy_share_from_0_to_1_once_the_runtime_has_a_valid_sample_test() -> Nil {
  use <- owned_test.run(60_000)
  recording_support.in_folder(fn(folder) {
    let rig = health_support.rig(folder:)
    let rig =
      Rig(
        ..rig,
        settings: health.Settings(
          ..rig.settings,
          sample: health.production_sample,
        ),
      )
    let #(_status, sampler) = health_support.start(rig)
    let first = health_support.whole_record(rig, seq: 1, generation: 1)
    assert first.busy_share == None as "tick 1 has no earlier reading"
    let share = until_a_share(rig, sampler)
    assert share >=. 0.0 && share <=. 1.0
      as "the first sampler's share is from 0 to 1"
    let #(_share, _generation, last_seq) = health_support.facts(rig)

    health_support.kill(sampler)
    let sampler = health_support.await_tick(rig)
    assert health_support.facts(rig) == #(None, 2, last_seq + 1)
      as "the replacement's first report has no earlier reading"
    let share = until_a_share(rig, sampler)
    assert share >=. 0.0 && share <=. 1.0
      as "the replacement's share is from 0 to 1"
  })
}

/// Drives ticks by hand until the report has a share, and returns it. The number of ticks it
/// takes is not stated.
fn until_a_share(rig: Rig, sampler: Subject(health.Tick)) -> Float {
  event_wait.until("a report with a busy share", fn() {
    let _same = health_support.tick_unfed(rig, sampler)
    case health_support.latest(rig) {
      Some(Report(busy_share: Some(_), ..)) -> True
      _ -> False
    }
  })
  let assert Some(Report(busy_share: Some(share), ..)) =
    health_support.latest(rig)
    as "the report that ended the wait has a share"
  share
}

// ── A killed sampler ────────────────────────────────────────────────────────

/// Source: the counters outlive the sampler (the design's "Processes and ownership");
/// `unix_prim_file.c:147` (a truncating write leaves one record); OTP `logger_server` checks the
/// handler id at the add call, so a replacement that did not add the handler again lists it
/// once; `dev/tools/log_capture_ffi.erl:1-9,84-88`.
pub fn a_killed_sampler_leaves_one_whole_record_per_tick_the_sequence_going_the_handler_listed_once_and_the_counts_going_on_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = health_support.rig(folder:) |> health_support.with_handler
    let warn = fn() {
      health_logger_support.log_in_domain(
        "warning",
        rig.names.domain,
        "a warning of the test",
      )
    }
    let counted = fn(found: Report, warnings: Int) {
      assert found.log
        == Some(Counts(warning: warnings, error: 0, critical_or_worse: 0))
        as {
          "the counts in the report of attempt " <> string.inspect(found.seq)
        }
    }
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(_status, sampler) = health_support.start(rig)
    counted(health_support.whole_record(rig, seq: 1, generation: 1), 0)

    warn()
    let sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 20, total: 200),
      )
    counted(health_support.whole_record(rig, seq: 2, generation: 1), 1)
    let sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 30, total: 300),
      )
    counted(health_support.whole_record(rig, seq: 3, generation: 1), 1)

    health_support.feed(rig, health_support.reading(active: 40, total: 400))
    health_support.kill(sampler)
    let sampler = health_support.await_tick(rig)
    counted(health_support.whole_record(rig, seq: 4, generation: 2), 1)
    let #(_module, held) =
      health_logger_support.handler_config(rig.names.handler, rig.counters)
    assert held
      as "the handler still holds the run's counters after the restart"

    warn()
    let sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 50, total: 500),
      )
    counted(health_support.whole_record(rig, seq: 5, generation: 2), 2)
    let _sampler =
      health_support.tick(
        rig,
        sampler,
        health_support.reading(active: 60, total: 600),
      )
    counted(health_support.whole_record(rig, seq: 6, generation: 2), 2)
  })
}

// ── A failed write ──────────────────────────────────────────────────────────

/// Source: `simplifile_erl.erl:104` (`write` fails on a directory and on a missing folder);
/// `sitting.gleam:80` makes the folder before the tree starts, and the sampler calls no
/// directory function, so a removed folder stays removed until the test makes it again.
pub fn a_failed_write_warns_once_leaves_the_sampler_alive_and_the_next_tick_that_can_write_says_so_test() -> Nil {
  use <- owned_test.run(30_000)
  // The test VM's primary level is notice, which drops the info line; the server's start sets
  // info (`show_info_lines`). The level is the node's, so the test is serial.
  use <- unitest.tag("serial")
  use <- log_capture.at_level(level: atom.create("info"))
  let rows = [
    #(
      "the file is a directory",
      fn(rig: Rig) {
        let assert Ok(Nil) = simplifile.delete(rig.file)
          as "the file is removed"
        let assert Ok(Nil) = simplifile.create_directory(rig.file)
          as "a directory is made in its place"
        Nil
      },
      fn(rig: Rig) {
        let assert Ok(Nil) = simplifile.delete(rig.file)
          as "the directory is removed"
        Nil
      },
    ),
    #(
      "the folder is gone",
      fn(rig: Rig) {
        let assert Ok(Nil) = simplifile.delete(rig.folder)
          as "the folder is removed"
        Nil
      },
      fn(rig: Rig) {
        let assert Ok(Nil) = simplifile.create_directory(rig.folder)
          as "the folder is made again"
        Nil
      },
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, break, restore) = row
    recording_support.in_folder(fn(folder) {
      let rig = health_support.rig(folder:)
      health_support.feed(rig, health_support.reading(active: 10, total: 100))
      let #(_status, sampler) = health_support.start(rig)
      let _first = health_support.whole_record(rig, seq: 1, generation: 1)
      let logged = process.new_subject()
      let capture =
        log_capture.start(from: health_support.pid_of(sampler), into: logged)

      break(rig)
      let sampler =
        health_support.tick(
          rig,
          sampler,
          health_support.reading(active: 20, total: 200),
        )
      let sampler =
        health_support.tick(
          rig,
          sampler,
          health_support.reading(active: 30, total: 300),
        )
      let assert [#("warning", _)] =
        already_there.drained(
          from: logged,
          because: "the sampler logs before it asks for its next tick, and the test took that ask",
        )
        as { name <> ": two failed ticks give one warning" }
      assert process.is_alive(health_support.pid_of(sampler))
        as { name <> ": the sampler is alive and ticks on" }

      restore(rig)
      let sampler =
        health_support.tick(
          rig,
          sampler,
          health_support.reading(active: 40, total: 400),
        )
      let _written = health_support.whole_record(rig, seq: 4, generation: 1)
      let assert [#("info", _)] =
        already_there.drained(
          from: logged,
          because: "the sampler logs before it asks for its next tick, and the test took that ask",
        )
        as { name <> ": the tick that writes again says so once" }
      let _sampler =
        health_support.tick(
          rig,
          sampler,
          health_support.reading(active: 50, total: 500),
        )
      assert already_there.drained(
          from: logged,
          because: "the sampler logs before it asks for its next tick, and the test took that ask",
        )
        == []
        as { name <> ": a second write that works says nothing" }
      log_capture.stop(capture)
    })
  })
}

// ── Out of restarts ─────────────────────────────────────────────────────────

/// Source: OTP `supervisor.erl:1441` (a supervisor that exceeds its restart intensity ends with
/// reason `shutdown`; a temporary child that ends is not restarted and its end does not count
/// against its parent); measured the same shape (v2) on issue 1805.
pub fn a_sampler_that_runs_out_of_restarts_ends_its_status_supervisor_and_the_parent_keeps_its_children_and_its_budget_test() -> Nil {
  use <- owned_test.run(30_000)
  recording_support.in_folder(fn(folder) {
    let rig = health_support.rig(folder:)
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let siblings = process.new_subject()
    let assert Ok(actor.Started(pid: parent, ..)) =
      supervisor.new(supervisor.OneForOne)
      |> supervisor.restart_tolerance(intensity: 3, period: 60)
      |> supervisor.add(status.supervised(rig.settings))
      |> supervisor.add(sibling(siblings))
      |> supervisor.start
      as "the parent starts"
    let sampler = health_support.await_tick(rig)
    // The control: the sampler writes before it is crashed.
    let _first = health_support.whole_record(rig, seq: 1, generation: 1)
    let sibling_pid = open_wait.received(siblings, "the sibling's start")
    let assert [status_pid, only_sibling] =
      supervisor_children.in_start_order(parent)
      as "the parent runs the status supervisor, then the sibling"
    assert only_sibling == sibling_pid

    // Three crashes are restarted: each replacement takes the reading put before the kill.
    let sampler =
      list.fold([1, 2, 3], sampler, fn(sampler, _crash) {
        health_support.feed(rig, health_support.reading(active: 10, total: 100))
        health_support.kill(sampler)
        health_support.await_tick(rig)
      })
    let monitor = process.monitor(status_pid)
    health_support.kill(sampler)
    let _down =
      process.new_selector()
      |> process.select_specific_monitor(monitor, fn(down) { down })
      |> open_wait.selected("the status supervisor's end")
    assert supervisor_children.in_start_order(parent) == [sibling_pid]
      as "the status supervisor stays down and the sibling keeps its process"

    // The parent's budget is whole: it restarts its sibling three times and stays up.
    let last =
      list.fold([1, 2, 3], sibling_pid, fn(current, _crash) {
        process.kill(current)
        let next = open_wait.received(siblings, "the sibling's restart")
        assert next != current as "the sibling is a new process"
        next
      })
    assert process.is_alive(parent)
      as "the parent survives three crashes of its sibling"
    assert supervisor_children.in_start_order(parent) == [last]
      as "the status supervisor is still not restarted"
  })
}

/// A child that does nothing and tells the test its process id each time it starts.
fn sibling(
  started: Subject(Pid),
) -> supervision.ChildSpecification(Subject(Nil)) {
  supervision.worker(fn() {
    let result =
      actor.new(Nil)
      |> actor.on_message(fn(state, _message: Nil) { actor.continue(state) })
      |> actor.start
    case result {
      Ok(running) -> {
        process.send(started, running.pid)
        Ok(running)
      }
      Error(reason) -> Error(reason)
    }
  })
}

// ── A late write ────────────────────────────────────────────────────────────

/// How the killed sampler's call ends in the file.
type Late {
  /// Its open came before the newer tick, its bytes are an older, shorter record.
  OlderShorter
  /// The same with an older record longer than the newer one.
  OlderLonger
  /// Its open came after the newer tick, and it wrote nothing.
  OpenOnly
}

/// Source: measured on issue 1805 (the design's "Late writes from a killed sampler": 130 bytes
/// with the older record whole and the newer tail, 100 bytes the older record whole, 0 bytes);
/// `unix_prim_file.c:147`. A regular file cannot hold a blocked open, so the late write is made
/// by hand: tests 25 to 27 cover the blocked call itself. What a reader does with the older
/// whole record is the next step's.
pub fn a_late_write_from_a_killed_sampler_leaves_a_whole_older_record_or_a_file_the_checksum_rejects_and_the_next_tick_names_the_newest_test() -> Nil {
  use <- owned_test.run(30_000)
  list.each([OlderShorter, OlderLonger, OpenOnly], fn(row) {
    recording_support.in_folder(fn(folder) {
      let rig = health_support.rig(folder:)
      health_support.feed(rig, health_support.reading(active: 10, total: 100))
      let #(_status, sampler) = health_support.start(rig)
      let _first = health_support.whole_record(rig, seq: 1, generation: 1)

      // The killed sampler's call opened the file before the newer tick wrote it.
      let early = case row {
        OpenOnly -> None
        OlderShorter | OlderLonger -> Some(late_write.open(rig.file))
      }
      let sampler =
        health_support.tick(
          rig,
          sampler,
          health_support.reading(active: 40, total: 200),
        )
      let newer = health_support.text(rig)
      let _newest = health_support.whole_record(rig, seq: 2, generation: 1)

      case row, early {
        OlderShorter, Some(handle) -> {
          let older_text = framed(a_short_report(seq: 1))
          assert string.length(older_text) < string.length(newer)
            as "the older record is shorter than the newer, as the row says"
          late_write.write(handle, bit_array.from_string(older_text))
          late_write.close(handle)
          assert health_support.text(rig)
            == older_text <> string.drop_start(newer, string.length(older_text))
            as "the older record whole and the newer one's tail"
          assert health_support.latest(rig) == None
            as "the checksum rejects the file"
        }
        OlderLonger, Some(handle) -> {
          let older = a_long_report(seq: 1)
          let older_text = framed(older)
          assert string.length(older_text) > string.length(newer)
            as "the older record is longer than the newer, as the row says"
          late_write.write(handle, bit_array.from_string(older_text))
          late_write.close(handle)
          assert health_support.text(rig) == older_text
            as "the older record whole"
          assert health_support.latest(rig) == Some(older)
            as "the older record is whole, so latest returns it, with a seq below the newest tick's"
        }
        _, _ -> {
          // The late open comes after the newer write and empties the file.
          late_write.close(late_write.open(rig.file))
          assert health_support.text(rig) == "" as "the file is empty"
          assert health_support.latest(rig) == None as "latest is none"
        }
      }

      let _sampler =
        health_support.tick(
          rig,
          sampler,
          health_support.reading(active: 50, total: 300),
        )
      let _replaced = health_support.whole_record(rig, seq: 3, generation: 1)
      Nil
    })
  })
}
