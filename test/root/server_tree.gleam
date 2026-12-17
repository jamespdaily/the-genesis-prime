//// The processes a running server tree holds, read from its supervisors, and the ones that
//// are no participant of the driven clock (`driven_time`), each named with its reason.

import gleam/erlang/process.{type Pid}
import gleam/list
import gleam/string
import support/login_support
import support/supervisor_children

/// A process of the tree: its pid, its supervisor's pid, the first call it ran as
/// `module:function` text (every Gleam actor runs the same one), its child id in the
/// supervisor, and its registered name ("" when it has none).
pub type Member {
  Member(
    pid: Pid,
    supervisor: Pid,
    started_as: String,
    child_id: String,
    registered: String,
  )
}

/// The member as one line that names it: its first call, child id and registered name.
pub fn describe(member member: Member) -> String {
  member.started_as
  <> " (child "
  <> member.child_id
  <> ", registered as \""
  <> member.registered
  <> "\")"
}

/// A kind of process that reads no driven clock: what it is, why none of its work waits on
/// the clock, and which members it is.
pub type Outside {
  Outside(name: String, reason: String, matches: fn(Member) -> Bool)
}

@external(erlang, "server_tree_ffi", "processes")
fn walked(root: Pid) -> List(#(Pid, Pid, String, String, String))

@external(erlang, "server_tree_ffi", "pool_processes")
fn walked_pool(pool: Pid) -> List(#(Pid, Pid, String, String, String))

/// Every process under the supervisor `root` (not `root` itself), found by walking each
/// child that is a supervisor.
pub fn members(root root: Pid) -> List(Member) {
  walked(root) |> list.map(member_of)
}

/// Every supervisor the database pool `pool` started, and every process under each. The pool
/// is pog's `pgo_pool`, no supervisor to walk: its supervisors are the processes it started
/// and is linked to, found from its links (their member's child id is empty, and their
/// supervisor is the pool).
pub fn pool_members(pool pool: Pid) -> List(Member) {
  walked_pool(pool) |> list.map(member_of)
}

/// The process registered under `name` on this node, when there is one.
@external(erlang, "server_tree_ffi", "registered_pid")
pub fn registered(name: String) -> Result(Pid, Nil)

fn member_of(row: #(Pid, Pid, String, String, String)) -> Member {
  Member(
    pid: row.0,
    supervisor: row.1,
    started_as: row.2,
    child_id: row.3,
    registered: row.4,
  )
}

/// The kinds of process in the tree `started` that are no participant of the clock. A
/// process of the tree that is neither a participant nor one of these breaks the settled
/// read's promise (`game_wire_support.read_settled`): the barrier would not wait for it.
pub fn outside_the_clock(
  started started: login_support.Started,
) -> List(Outside) {
  let settings = started.settings
  let maps = process.named(settings.world.maps)
  let who_table = process.named(settings.who.table)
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
      reason: "OTP's pg keeps group members for the connection, creature and unit registries and holds no timer",
      matches: fn(member) {
        string.starts_with(member.registered, "connections$")
        || string.starts_with(member.registered, "creatures$")
        || string.starts_with(member.registered, "units$")
      },
    ),
    Outside(
      name: "Maps",
      reason: "the registry actor that finds a map or starts it answers a call and holds no timer; it also takes each map's end (`MapEnded`), so a find right after a map ends can reach the dead map through it, a hop outside the clock that a test must not rely on",
      matches: is(maps),
    ),
    Outside(
      name: "the who table",
      reason: "the actor that owns the who list's ETS table applies the index's changes and answers a read; it holds no timer, and the index that sends it each change is the participant",
      matches: is(who_table),
    ),
    Outside(
      name: "the closer",
      reason: "it closes the listeners as the tree stops and nothing else",
      matches: is(closer),
    ),
  ]
}
