//// How a node that serves the server ends. Expected values come from these
//// places.
//// - CLAUDE.md and the designing-processes skill: shutdown is ordered, so a
////   stopping server gives every process its `Stopping`, and a recorded
////   connection closes its recording with its closing line, naming the server
////   as the side that closed it (`genesis_prime/platform/step/runtime`).
//// - OTP: SIGTERM makes the VM run `init:stop`, which stops the applications
////   in order, so the server, started as the application and its tree under
////   the application's root, stops through OTP, and the VM halts with status
////   0. A node whose program crashes while it runs ends with status 1
////   (`genesis_prime@@main`, which `gleam run` starts the server with).
//// - The tree's restart limit (`genesis_prime/root/server`, the settings'
////   `tree_restarts`; the server's is 3 restarts in 10 seconds, the test's
////   node has an hour as its period): a fourth restart in the period ends the
////   tree with the reason `shutdown`, the reason of a stop too, so only the
////   node's own state tells the two ends apart.
//// - The ready line is printed only when the server can serve: the database
////   answered and no stop has begun.
//// - OTP's `init` (`init:stop`): it stops the applications, then closes the
////   kernel's processes, `user` among them, and kills every process left, so a
////   program still running then dies after the node's output is closed. A node
////   ended by SIGTERM prints no error of that: neither "Failed to eval" nor a
////   `badarg`, which `genesis_prime@@main:run` prints for a program that was
////   killed. The race needs a loaded machine to show: 50 nodes ended one at a
////   time on a machine at load 5.6 to 7 printed no such line, so one node is
////   the test (measured 2026-12-14, `UnreachableDatabase`, on the issue of
////   the step that made it one).
//// Each test starts a node of its own (`serving_node`), sends it SIGTERM or
//// lets it fail, and reads what it printed, the recording it left and how it
//// ended.

import genesis_prime/platform/recording/wire_recording.{Recording, Server}
import gleam/list
import gleam/option.{Some}
import gleam/string
import root/serving_node.{
  GivesUp, Serving, SlowStop, StoppedBeforeTree, UnreachableDatabase,
}
import simplifile
import support/database_support
import support/recording_support
import tools/owned_test
import unitest

/// What the node prints when the server can serve: the start of its ready
/// line.
const ready_line = "serves the STS login on port"

/// A node in `mode` on a database of its own, recording into a folder of its
/// own, handed to `body` with the folder.
fn with_node(
  mode: serving_node.Mode,
  body: fn(serving_node.Node, String) -> a,
) -> a {
  use folder <- recording_support.in_folder
  let database = database_support.new_database(on: database_support.shared())
  body(serving_node.start(mode:, folder:, database:), folder)
}

/// Fails the test when the node printed that its tree ended while it ran or
/// that its program crashed: a stop that went in order prints neither, and the
/// status alone cannot tell, since a node already stopping keeps the status 0
/// its first stop set.
fn assert_no_crash(node: serving_node.Node) -> Nil {
  let printed = serving_node.output(node)
  assert !string.contains(
    printed,
    "the supervision tree ended while the node runs",
  )
    as "the node took the end of its tree as orderly, not as a failure"
  assert !string.contains(printed, "runtime error")
    as "the node's program did not crash"
}

/// Fails the test when what the node printed holds an error: the program's
/// crash, or what `genesis_prime@@main:run` prints for a program killed while
/// the node's output was closing (`Failed to eval` and its `badarg`).
fn assert_no_error_printed(node: serving_node.Node, which: String) -> Nil {
  let printed = which <> " printed: " <> serving_node.output(node)
  assert !string.contains(printed, "Failed to eval") as printed
  assert !string.contains(printed, "badarg") as printed
  assert !string.contains(printed, "runtime error") as printed
}

/// The side that closed each recording in the folder, which must be whole: a
/// file whose closing line is missing is no recording of a process that was
/// stopped in order.
fn closed_by(folder: String) -> List(wire_recording.Side) {
  let assert Ok(names) = simplifile.read_directory(folder)
    as "the recording folder reads"
  list.map(names, fn(name) {
    let assert Ok(text) = simplifile.read(folder <> "/" <> name)
      as "a recording reads"
    let assert Ok(Recording(closing: Some(closing), ..)) =
      wire_recording.read(text)
      as { name <> " is whole: the stop reached its process" }
    closing.by
  })
}

// Whole server: a SIGTERM ends a real node with status 0 through OTP's stop callback and the connection's recording ends with its closing line
pub fn sigterm_stops_the_server_through_otp_and_its_recording_ends_with_its_closing_line_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use node, folder <- with_node(Serving)
  assert serving_node.await_output(node, ready_line)
    as "the node printed its ready line"
  assert serving_node.await_output(node, "a connection is recorded")
    as "the node holds a connection to its STS listener, and the shell has opened its recording"
  serving_node.terminate(node)
  assert serving_node.await_exit(node) == 0
    as "SIGTERM ends the node with status 0"
  assert_no_crash(node)
  assert closed_by(folder) == [Server]
    as "the connection's recording ends with its closing line, the server as the side that closed it: the stop reached its process"
  let printed = serving_node.output(node)
  assert string.contains(printed, "every listener stopped accepting")
    as "the closer, the tree's first child to stop, closed the listeners"
  assert string.contains(printed, "the server stopped")
    as "the application's stop callback ran: the stop went through OTP"
}

// Whole server: a SIGTERM while the readiness ask waits on a database that does not answer ends a real node with status 0 and no ready line
/// The node is ended while its readiness ask still waits on a database that does
/// not answer.
pub fn sigterm_before_the_ready_line_ends_the_node_with_status_0_no_ready_line_and_no_error_in_its_output_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use node, folder <- with_node(UnreachableDatabase)
  assert serving_node.await_output(node, "the tree started")
    as "the tree started under the application"
  serving_node.terminate(node)
  assert serving_node.await_exit(node) == 0
    as "SIGTERM while the readiness ask waits ends the node with status 0"
  assert_no_crash(node)
  assert_no_error_printed(node, "the node")
  assert closed_by(folder) == []
    as "no connection was made, so no recording is left without its closing line"
  assert !string.contains(serving_node.output(node), ready_line)
    as "no ready line is printed for a server that was stopped"
}

// Whole server: a SIGTERM before the tree starts ends a real node with status 0 and starts no tree
pub fn a_sigterm_before_the_tree_starts_ends_the_node_with_status_0_and_no_error_in_its_output_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use node, folder <- with_node(StoppedBeforeTree)
  assert serving_node.await_output(node, "waiting for the stop")
    as "the node is before the start of its tree"
  serving_node.terminate(node)
  assert serving_node.await_exit(node) == 0
    as "SIGTERM before the tree started ends the node with status 0"
  assert_no_error_printed(node, "the node")
  assert string.contains(
    serving_node.output(node),
    "the node stopped before the server's tree started",
  )
    as "the node took the stop as the end of its program"
  assert !string.contains(serving_node.output(node), "the tree started")
    as "no tree was started for a node that was stopped"
  assert closed_by(folder) == []
    as "no connection was made, so no recording is left without its closing line"
}

// Whole server: a SIGTERM while the readiness probe waits on a suspended Sessions ends a real node with status 0 and prints no ready line
pub fn sigterm_while_the_probe_is_slow_prints_no_ready_line_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use node, _folder <- with_node(SlowStop)
  assert serving_node.await_output(node, "probing")
    as "the readiness ask asked, with Sessions suspended so the stop takes its time"
  serving_node.terminate(node)
  assert serving_node.await_exit(node) == 0
    as "SIGTERM ends the node with status 0"
  assert_no_crash(node)
  assert !string.contains(serving_node.output(node), ready_line)
    as "the probe answered after the stop had begun and the tree was still ending: no ready line"
}

// Whole server: a tree that ends with shutdown while the node is not stopping ends the real node with status 1, so the host restarts it
pub fn a_tree_that_gives_up_while_the_node_runs_ends_the_node_with_status_1_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use node, _folder <- with_node(GivesUp)
  assert serving_node.await_exit(node) == 1
    as "a tree that ends while the node is not stopping is fatal, though it ends with shutdown, so the host restarts the node"
  assert string.contains(
    serving_node.output(node),
    "the supervision tree ended while the node runs",
  )
    as "the node says why it ended"
}

// Whole server: a node that prints nothing more by the wait limit is killed and what it printed is kept, which only a real node shows
/// A node that neither prints a line nor ends by the age the wait names is killed and what it
/// printed is kept: the wait of a test that reports a hung node (`real_start_test.expect_output`).
pub fn a_node_that_prints_nothing_for_the_wait_limit_is_ended_and_reported_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use node, _folder <- with_node(UnreachableDatabase)
  assert serving_node.await_output(node, "the tree started")
    as "the node printed a line before the wait"
  assert !serving_node.await_output_before(
    node,
    "a line the node never prints",
    age_ms: 1500,
  )
    as "the node printed nothing more by its age limit"
  assert serving_node.await_exit(node) == 137
    as "the wait killed the node: 128 and the signal's number, 9"
  assert string.contains(serving_node.output(node), "the tree started")
    as "what the node printed before it was killed is kept"
}
