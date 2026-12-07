//// The looker when it cannot finish, as a child of the status supervisor: its write of the look
//// file held in a named pipe (`slot_pipe`; a write-only open of a pipe waits for a reader, and
//// the looker writes `look.rec.tmp` first, so the pipe takes that path), and its waits for Maps
//// and for a map held by suspending the process. The tests wait by event, never for a time. The
//// dashboard is a development tool, so the client has no say: the evidence is OTP's file and
//// supervisor behaviour, POSIX `rename`, and the measurements of the sampler's version of each
//// case (`blocked_test.gleam`), named in each test.

import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/health/health.{Deadline, ForAnswers, ForListing}
import genesis_prime/platform/health/look
import gleam/bit_array
import gleam/erlang/process
import root/ask_support
import simplifile
import support/driven_time
import support/event_wait
import support/health_support
import support/look_support
import support/mailbox_support
import support/slot_pipe
import support/world_support.{type World}
import support/world_watch_support
import tools/owned_test

/// The map of World 3460 (the ship).
const ship = MapId(world_id: 3460, instance: 0)

/// The look the file holds, which must be one whole record.
fn look_at(file: String) -> look.Look {
  let assert Ok(text) = simplifile.read(file) as "the look file is read"
  let assert Ok(found) = look.decode(text)
    as "the file holds one whole record, not a cut one"
  found
}

/// The text a released pipe gave, as the one whole look it must be.
fn look_of(bytes: BitArray) -> look.Look {
  let assert Ok(text) = bit_array.to_string(bytes)
    as "the pipe's bytes are text"
  let assert Ok(found) = look.decode(text)
    as "the pipe holds exactly one whole record"
  found
}

/// A world with no spawn on the driven clock, whose Maps runs the ship's map once the test has
/// found it.
fn driven_world() -> World {
  world_support.start(
    time: driven_time.new(),
    spawns: [],
    respawn_ms: 1000,
    idle_stop_ms: world_watch_support.idle_stop_ms,
    sweep_ms: world_watch_support.sweep_ms,
  )
}

/// Source: measured for the sampler in `blocked_test.gleam` (a killed process ends, its thread
/// stays until the OS returns it; a writer blocked in `open_nif`, killed, released, wrote
/// nothing); `look_file.gleam` (the record goes to `look.rec.tmp` and is renamed onto `look.rec`, so a write killed in the open
/// leaves `look.rec` as it was); `looker.gleam`, "Gaps" (the counters outlive the looker, so the
/// replacement's attempt is the next `seq` after the killed one, which took its number before it
/// wrote).
pub fn a_looker_killed_in_the_middle_of_a_write_leaves_the_last_whole_record_and_its_replacement_writes_the_next_one_test() -> Nil {
  use <- owned_test.run(60_000)
  health_support.with_both(fn(rig, look) {
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(status, _sampler, looker) = health_support.start_both(rig, look)
    let #(_sampler, killed) = health_support.sampler_and_looker(status)
    let _first = look_support.record(look, seq: 1, generation: 1)

    let pipe = slot_pipe.swap(file: look.file <> ".tmp")
    look_support.send_tick(looker)
    slot_pipe.wait_until_inside_the_call(killed)
    assert look_at(look.file).seq == 1
      as "while the write waits in the open of the sibling, look.rec holds the last whole record"

    process.kill(killed)
    let #(_sampler, replacement) =
      health_support.restarted(status, killed: killed)
    // The replacement's first tick begins at once and blocks the same way.
    slot_pipe.wait_until_inside_the_call(replacement)
    assert look_at(look.file).seq == 1
      as "the replacement, blocked in its first write, has not touched look.rec either"

    let reader = slot_pipe.open_reader(pipe)
    let looker = look_support.await_tick(look)
    let released = look_of(slot_pipe.drain(reader))
    assert released.seq == 3 && released.generation == 2
      as "the pipe holds the replacement's record whole and nothing from the killed call"
    assert health_support.pid_of(looker) == replacement
      as "the tick that wrote it was the replacement's"

    // The pipe was renamed onto look.rec by the write that filled it; the next write replaces it.
    let _looker = look_support.tick(look, looker)
    let _next = look_support.record(look, seq: 4, generation: 2)
    assert simplifile.is_file(look.file) == Ok(True)
      as "the next tick writes a regular look.rec again"
  })
}

/// Source: OTP `supervisor.erl` (a supervisor that ends sends each child `exit(Pid, shutdown)`
/// and waits for its shutdown time before it kills); measured for the sampler in
/// `blocked_test.gleam` (a process blocked in a raw write ended within 300 ms of
/// `exit(shutdown)`). The shutdown time passed through the settings is the rig's 60,000 ms, so
/// no race with the production 1000 ms is possible. The wait has no limit of its own, so an exit
/// the looker ignores shows as the test's deadline, never as a pass. No clock is read.
pub fn stopping_the_status_supervisor_while_the_looker_is_blocked_in_a_write_ends_it_with_the_reason_shutdown_test() -> Nil {
  use <- owned_test.run(60_000)
  health_support.with_both(fn(rig, look) {
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let #(parent, status) = health_support.start_under_own_parent(rig)
    let #(_sampler, blocked) = health_support.sampler_and_looker(status)
    let looker = look_support.await_tick(look)
    // The monitor is in place while the looker is idle, before anything is sent that ends it.
    let monitor = mailbox_support.monitor_in_place(blocked)
    let _first = look_support.record(look, seq: 1, generation: 1)

    let pipe = slot_pipe.swap(file: look.file <> ".tmp")
    look_support.send_tick(looker)
    slot_pipe.wait_until_inside_the_call(blocked)

    process.kill(parent)
    assert ask_support.ended(watched: monitor, what: "the looker's end")
      == ask_support.shutdown()
      as "the looker's exit reason is shutdown"

    let reader = slot_pipe.open_reader_that_waits_for_no_writer(pipe)
    slot_pipe.remove(pipe)
    assert slot_pipe.drain(reader) == <<>>
      as "the killed call wrote nothing, so the pipe gives eof"
  })
}

/// Source: OTP `supervisor.erl` (as the test above) and the looker's waits (`looker.gleam`: a
/// plain receive for the answers of the maps it asked, a plain receive for Maps' list); no
/// deadline is fired, so only the exit can end the wait. The bounds are 60,000 ms, so the
/// settings' timer would not end it within the test either. A row for a map that does not answer
/// (a stand-in held by suspending its process) and one for Maps that does not answer (the real
/// Maps held the same way).
pub fn stopping_the_status_supervisor_while_the_looker_waits_for_a_map_or_for_maps_ends_it_with_the_reason_shutdown_test() -> Nil {
  use <- owned_test.run(60_000)
  health_support.with_both(fn(rig, look) {
    // A map: the second tick finds one map in the list and waits for its answer.
    let look =
      look_support.with_bounds(look, registry_ms: 60_000, ask_ms: 60_000)
    let rig = health_support.with_look(rig, look.settings)
    let held = look_support.standin(map: ship, incarnation: 1)
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    ask_support.while_suspended(process: held.pid, body: fn() {
      let #(parent, status) = health_support.start_under_own_parent(rig)
      let #(_sampler, waiting) = health_support.sampler_and_looker(status)
      let looker = look_support.await_tick(look)
      let monitor = mailbox_support.monitor_in_place(waiting)
      look_support.give_listing(look, [held])
      look_support.send_tick(looker)
      let asked =
        look_support.deadline_asked(look, Deadline(tick: 2, wait: ForAnswers))
      assert asked.bound_ms == 60_000
        as "the wait the looker is in is the one the settings' bound gives"
      event_wait.until("the looker waits for the held map's answer", fn() {
        mailbox_support.monitored(waiting) == [held.pid]
        && mailbox_support.in_a_receive(waiting)
      })

      process.kill(parent)
      assert ask_support.ended(watched: monitor, what: "the looker's end")
        == ask_support.shutdown()
        as "the looker that waits for a map ends with the reason shutdown"
    })
  })

  health_support.with_both(fn(rig, look) {
    // Maps: the first tick asks the real Maps for the list and waits for it.
    let world = driven_world()
    let _run = world_watch_support.started(world)
    let assert Ok(maps) = process.named(world.maps) as "Maps runs"
    let look =
      look_support.with_bounds(look, registry_ms: 60_000, ask_ms: 60_000)
    let rig =
      health_support.with_look(
        rig,
        look_support.world_settings(look, maps: world.maps),
      )
    health_support.feed(rig, health_support.reading(active: 10, total: 100))
    let queued_before = mailbox_support.queued(mailbox_support.settled(maps))
    ask_support.while_suspended(process: maps, body: fn() {
      let #(parent, status) = health_support.start_under_own_parent(rig)
      let #(_sampler, waiting) = health_support.sampler_and_looker(status)
      let monitor = mailbox_support.monitor_in_place(waiting)
      let asked =
        look_support.deadline_asked(look, Deadline(tick: 1, wait: ForListing))
      assert asked.bound_ms == 60_000
        as "the wait the looker is in is the one the settings' bound gives"
      event_wait.until(
        "Maps holds the looker's Running and the looker waits for the list",
        fn() {
          mailbox_support.queued(maps) == queued_before + 1
          && mailbox_support.monitored(waiting) == [maps]
          && mailbox_support.in_a_receive(waiting)
        },
      )

      process.kill(parent)
      assert ask_support.ended(watched: monitor, what: "the looker's end")
        == ask_support.shutdown()
        as "the looker that waits for Maps ends with the reason shutdown"
    })
    world_support.stop(world:)
  })
}
