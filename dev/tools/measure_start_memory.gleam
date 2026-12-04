//// What the real start holds: starts the server as `gleam run` does, with the three listeners on port 0,
//// on the play data, and prints once a second the VM's memory and the process's footprint (macOS
//// `footprint`; it prints 0 where the tool is absent) with the second since the start. The load's info
//// lines are shown, so each phase's seconds are the gaps between their log times and the samples'
//// seconds. Thirty seconds after the ready line it prints the highest footprint and VM memory, the
//// second the footprint peaked at, and the settled footprint, and stops.
////
//// Run it in a VM of its own, as `gleam run` starts the server (build first with `gleam build`):
//// `erl +S 6 +hmqd off_heap -noshell -pa build/dev/erlang/*/ebin -eval 'genesis_prime@@main:run(tools@measure_start_memory)'`,
//// with the variables the server reads (GENESIS_TABLE_DIR, GENESIS_TERRAIN_DIR, GENESIS_CLIENT_FILES_DIR, the database) and, for
//// the start's own listeners, no GENESIS_RECORD_DIR. The play database is read-only here: the start only
//// reads the content tables.

import genesis_prime
import genesis_prime/platform/step/runtime
import genesis_prime/root/server
import gleam/erlang/process
import gleam/int
import gleam/io
import tools/dev_exit

@external(erlang, "measure_start_memory_ffi", "start")
fn start_sampler() -> Nil

@external(erlang, "measure_start_memory_ffi", "summary")
fn summary() -> #(Int, Int, Int)

/// How long after the ready line the settled size is read, in milliseconds.
const settle_ms = 30_000

pub fn main() -> Nil {
  start_sampler()
  runtime.show_info_lines()
  genesis_prime.run(
    change: fn(settings) {
      server.Settings(
        ..settings,
        login: server.Login(
          sts: server.Served(..settings.login.sts, port: 0),
          auth: server.Served(..settings.login.auth, port: 0),
        ),
        game: server.Served(..settings.game, port: 0),
      )
    },
    say: fn(line) {
      io.println(line)
      process.spawn(report_after_settling)
      Nil
    },
  )
}

fn report_after_settling() -> Nil {
  process.sleep(settle_ms)
  let #(footprint, total, at) = summary()
  io.println(
    "peak footprint "
    <> int.to_string(footprint)
    <> " MiB at second "
    <> int.to_string(at)
    <> ", peak VM memory "
    <> int.to_string(total)
    <> " MiB; the last sample above is the settled size",
  )
  dev_exit.halt(0)
}
