//// The processes a running server tree holds, read from its supervisors, and the ones that
//// are no participant of the driven clock (`driven_time`), each named with its reason.

import gleam/erlang/process.{type Pid}
import gleam/list
import gleam/string
import login_support
import supervisor_children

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
  started started: login_support.Started,
) -> List(Outside) {
  let settings = started.settings
  let maps = process.named(settings.world.maps)
  let closer = list.last(supervisor_children.in_start_order(started.tree))
  let is = fn(pid: Result(Pid, Nil)) {
    fn(member: Member) { pid == Ok(member.pid) }
  }
  [
    Outside(
      name: "a supervisor",
      reason: "it starts and ends its children and takes no input of the game",
      matches: fn(member) {
        string.starts_with(member.started_as, "supervisor:")
      },
    ),
    Outside(
      name: "a Ranch process",
      reason: "Ranch's listener, acceptor and connection supervisor take sockets and start the connection shells, which are the participants",
      matches: fn(member) { string.starts_with(member.started_as, "ranch_") },
    ),
    Outside(
      name: "the database pool",
      reason: "pog's pool holds the Postgres connections; a query's time is the database's",
      matches: fn(member) { string.starts_with(member.started_as, "pgo_pool:") },
    ),
    Outside(
      name: "a pg scope",
      reason: "OTP's pg keeps group members for the connection and creature registries and holds no timer",
      matches: fn(member) {
        string.starts_with(member.started_as, "data_publisher:")
      },
    ),
    Outside(
      name: "Maps",
      reason: "the registry actor that finds a map or starts it answers a call and holds no timer",
      matches: is(maps),
    ),
    Outside(
      name: "the closer",
      reason: "it closes the listeners as the tree stops and nothing else",
      matches: is(closer),
    ),
  ]
}
