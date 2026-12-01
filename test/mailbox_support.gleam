//// Reads how many messages wait in a process's mailbox and which processes it
//// monitors, for the tests that show a process left none behind, that a call
//// is waiting in one, or that a process holds no monitor it should have
//// dropped.

import gleam/erlang/atom.{type Atom}
import gleam/erlang/process.{type Pid, type Subject}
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

/// Every message waiting in the subject, in the order they came, taken out of
/// it. A message a process sent before a signal it sent afterwards, such as
/// its end, is waiting once that signal has come: Erlang orders signals per
/// sender.
pub fn drain(messages: Subject(message)) -> List(message) {
  case process.receive(messages, 0) {
    Ok(message) -> [message, ..drain(messages)]
    Error(Nil) -> []
  }
}

/// Whether a `gen_server` call made by `caller` is in the process's mailbox: a
/// call made to a process that takes none, because it is suspended or stopping
/// its children, stays there. It is the call's own message that is looked for,
/// so no other message makes it true, and a process that has ended has none.
/// Tests wait on it with `event_wait.until`.
@external(erlang, "mailbox_support_ffi", "call_waiting_from")
pub fn call_waiting_from(pid pid: Pid, caller caller: Pid) -> Bool

/// How many messages waiting in the process's mailbox are tuples whose first
/// element is the atom `tag`. A mailbox's length is no measure of what a
/// process has taken: one that writes to a socket holds the port's reply to its
/// write until it next runs (`{inet_reply, Port, ok, Ref}`), possibly after the
/// peer has read the bytes.
@external(erlang, "mailbox_support_ffi", "tagged")
pub fn tagged(pid: Pid, tag: Atom) -> Int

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

/// The processes the process holds a monitor on, one entry for each monitor.
@external(erlang, "mailbox_support_ffi", "monitored")
pub fn monitored(pid: Pid) -> List(Pid)
