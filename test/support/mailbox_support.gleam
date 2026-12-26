//// Reads how many messages wait in a process's mailbox and which processes it
//// monitors, for the tests that show a process left none behind, that a call
//// is waiting in one, or that a process holds no monitor it should have
//// dropped.

import gleam/erlang/atom.{type Atom}
import gleam/erlang/process.{type Monitor, type Name, type Pid}
import gleam/list
import support/event_wait
import tools/open_wait

/// The process, once it has taken every message that was in its mailbox when
/// this was called, or has ended. A read of its monitors or its mailbox after
/// this does not depend on timing: what the process was sent before is taken
/// (`sys:suspend` is answered in the order of its mailbox), so a test that
/// asserts on it fails at once when the process did not do what it should. A
/// process that does not answer system messages (one made with
/// `process.spawn`) cannot be settled. The wait has no limit of its own
/// (`open_wait`).
pub fn settled(pid: Pid) -> Pid {
  open_wait.named("a process to take its mailbox", fn() { taken_or_ended(pid) })
  pid
}

/// `sys:suspend` and `sys:resume` of the process, which wait until the process
/// answers or ends; the call monitors the process, so one that ends gives its
/// exit at once and leaves no crash report. The ones in `gleam/otp/system` have
/// no way to lift their five seconds, and `get_state` copies the process's whole
/// state.
@external(erlang, "mailbox_support_ffi", "taken_or_ended")
fn taken_or_ended(pid: Pid) -> Nil

/// The number of messages waiting in the process's mailbox.
@external(erlang, "mailbox_support_ffi", "queued")
pub fn queued(pid: Pid) -> Int

/// Whether the process keeps its mailbox outside its heap, so that a collection of
/// the process does not copy the messages waiting for it.
@external(erlang, "mailbox_support_ffi", "kept_off_heap")
pub fn kept_off_heap(pid: Pid) -> Bool

/// Whether a `gen_server` call made by `caller` is in the process's mailbox: a
/// call made to a process that takes none, because it is suspended or stopping
/// its children, stays there. It is the call's own message that is looked for,
/// so no other message makes it true, and a process that has ended has none.
/// Tests wait on it with `event_wait.until`.
@external(erlang, "mailbox_support_ffi", "call_waiting_from")
pub fn call_waiting_from(pid pid: Pid, caller caller: Pid) -> Bool

/// Whether the process has stopped in a `receive` for a message that has not come,
/// whatever it waits on (a call to a held server, a reply from a process that does not
/// answer). A process blocked in a native call is not: it runs. A process that has
/// ended is not. Tests wait on it with `event_wait.until`, beside a check that the
/// process has ended.
@external(erlang, "mailbox_support_ffi", "in_a_receive")
pub fn in_a_receive(pid: Pid) -> Bool

/// How many messages waiting in the process's mailbox are tuples whose first
/// element is the atom `tag`. A mailbox's length is no measure of what a
/// process has taken: one that writes to a socket holds the port's reply to its
/// write until it next runs (`{inet_reply, Port, ok, Ref}`), possibly after the
/// peer has read the bytes.
@external(erlang, "mailbox_support_ffi", "tagged")
pub fn tagged(pid: Pid, tag: Atom) -> Int

/// How many messages waiting in the process's mailbox were sent by a send to the `name`
/// (`service.send_by_name`), which tags its message with the name's atom.
@external(erlang, "mailbox_support_ffi", "tagged")
pub fn sent_by_name(pid: Pid, name: Name(message)) -> Int

/// How many messages waiting in the process's mailbox reached it by a subject:
/// tuples whose first element is a reference, the subject's own tag.
@external(erlang, "mailbox_support_ffi", "tagged_by_reference")
pub fn tagged_by_reference(pid: Pid) -> Int

/// Sends the process a message that came through no subject, as any process
/// may send one to a pid it knows.
pub fn send_raw(to pid: Pid, message message: message) -> Nil {
  let _sent = send_term(pid, message)
  Nil
}

@external(erlang, "erlang", "send")
fn send_term(to: Pid, message: message) -> message

/// The messages waiting in the process's mailbox, as Erlang prints them.
@external(erlang, "mailbox_support_ffi", "waiting")
pub fn waiting(pid: Pid) -> String

/// The processes the process is linked to. A link ends when the process takes the
/// exit signal of the other, so a link that is gone means the signal has arrived.
@external(erlang, "mailbox_support_ffi", "linked")
pub fn linked(pid: Pid) -> List(Pid)

/// The processes the process holds a monitor on, one entry for each monitor. Empty when the
/// process has ended.
@external(erlang, "mailbox_support_ffi", "monitored")
pub fn monitored(pid: Pid) -> List(Pid)

/// The processes that hold a monitor on the process, one entry for each monitor. Empty when
/// the process has ended.
@external(erlang, "mailbox_support_ffi", "monitored_by")
pub fn monitored_by(pid: Pid) -> List(Pid)

/// Monitors the process from the caller and waits until the process lists the caller among
/// those that monitor it. A monitor signal and an exit signal sent by other processes have no
/// order between them, so a monitor set after the process was asked to end may find it gone
/// (`noproc`) or running. Set while the process is idle, and waited for here, it is in place
/// before anything is sent that ends the process.
pub fn monitor_in_place(pid: Pid) -> Monitor {
  let monitor = process.monitor(pid)
  let caller = process.self()
  event_wait.until("the process lists the caller as a monitor of it", fn() {
    list.contains(monitored_by(pid), caller)
  })
  monitor
}

/// Kills the process and waits until the news of its end is in the mailbox of every process
/// that monitored it. The kill is a signal the caller does not wait for, so without this a
/// read that follows may settle before the process has ended. A monitor goes when its
/// holder takes the end's signal, so one that is gone means the news has arrived.
pub fn kill_known_to_watchers(pid: Pid) -> Nil {
  let watchers = monitored_by(pid)
  assert watchers != [] as "a process monitors the one to be killed"
  process.kill(pid)
  event_wait.until("the killed process's end reaches its watchers", fn() {
    !list.any(watchers, fn(watcher) { list.contains(monitored(watcher), pid) })
  })
}

/// The processes whose `Rows` call of a who table waits in the mailbox of `pid`, the table's.
@external(erlang, "mailbox_support_ffi", "rows_callers")
pub fn rows_callers(pid: Pid) -> List(Pid)
