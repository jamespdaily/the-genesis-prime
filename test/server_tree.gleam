//// The processes a running server tree holds, read from its supervisors, and the ones that
//// are no participant of the driven clock (`driven_time`), each named with its reason.

import gleam/erlang/process.{type Pid}
import gleam/list
import login_support

/// A process of the tree: its pid, its supervisor's pid, and the first call it ran
/// as `module:function` text.
pub type Member {
  Member(pid: Pid, supervisor: Pid, started_as: String)
}

/// A kind of process that reads no driven clock: what it is, why none of its work waits on
/// the clock, and which members it is.
pub type Outside {
  Outside(name: String, reason: String, matches: fn(Member) -> Bool)
}

@external(erlang, "server_tree_ffi", "processes")
fn walked(root: Pid) -> List(#(Pid, Pid, String))

/// Every process under the supervisor `root` (not `root` itself), found by walking each
/// child that is a supervisor.
pub fn members(root root: Pid) -> List(Member) {
  walked(root)
  |> list.map(fn(row) {
    Member(pid: row.0, supervisor: row.1, started_as: row.2)
  })
}

/// The kinds of process in the tree `started` that are no participant of the clock. A
/// process of the tree that is neither a participant nor one of these breaks the settled
/// read's promise (`game_wire_support.read_settled`): the barrier would not wait for it.
pub fn outside_the_clock(
  started _started: login_support.Started,
) -> List(Outside) {
  panic as "the kinds of process outside the clock are not named yet"
}
