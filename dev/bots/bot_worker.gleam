//// A worker that plays and the collector that waits for it with a wall limit, for the tools
//// that run a bot and must report what it did though it crashed or ran past its time.
////
//// ```
//// worker ── events ... its own last word ─▶ exits          collector (caller)
//// (unlinked, monitored in the call                          ├ step(state, event)
////  that starts it)                        down ───────────▶ │   -> #(state, stop?, verdict?)
////                                          kill ◀────────── └ carries it out
//// ```
////
//// - A typed socket failure of the worker is a value its caller reports (`guarded`); any
////   other exception, a bug in the bot, is raised again as it came, so the worker exits
////   abnormally and its monitor keeps the reason.
//// - The deadline is the collector's own receive bound, the time left and never below 0;
////   there is no timer process. At or past it the bound is 0, so an event already in the
////   mailbox is taken before the timeout.
//// - Once the worker is stopped (`process.kill`, which it cannot trap) the receive has no
////   bound: the worker's end comes.

import bots/socket_failure
import exception.{type Exception}
import gleam/dynamic.{type Dynamic}
import gleam/erlang/atom.{type Atom}
import gleam/erlang/process.{type Pid, type Selector}
import gleam/int
import gleam/option.{type Option, None, Some}

/// What the collector's rule gives for one event: its state, whether the worker is to be
/// ended now, and the verdict once there is one.
pub type Step(state, verdict) {
  Step(state: state, stop_worker: Bool, verdict: Option(verdict))
}

/// The worker and what the collector reads from outside: the monotonic clock in milliseconds,
/// the time on it at which the limit ends, and a receive bounded by that many milliseconds, or
/// unbounded for none.
pub type Collector(event) {
  Collector(
    worker: Pid,
    deadline: Int,
    now_ms: fn() -> Int,
    receive: fn(Option(Int)) -> Result(event, Nil),
  )
}

/// Starts `run` in a process of its own that no process is linked to and monitors it in the
/// same call, so a worker that ends at once still gives the monitor its reason and not
/// `noproc`.
pub fn spawn_monitored(run: fn() -> Nil) -> #(Pid, process.Monitor) {
  spawn_opt(run, [atom.create("monitor")])
}

/// `proc_lib:spawn_opt/2`, which with the `monitor` option returns the pid and the monitor.
@external(erlang, "proc_lib", "spawn_opt")
fn spawn_opt(run: fn() -> Nil, options: List(Atom)) -> #(Pid, process.Monitor)

/// The result of `work` in the worker, or the typed socket failure it raised. Any other
/// exception is raised again.
pub fn guarded(work: fn() -> a) -> Result(a, socket_failure.Failure) {
  case exception.rescue(work) {
    Ok(value) -> Ok(value)
    Error(raised) ->
      case socket_failure.caught(raised) {
        Ok(failure) -> Error(failure)
        Error(Nil) -> raise_again(raised)
      }
  }
}

/// Raises the exception as it was caught: the `exception` package can catch but not throw
/// again, and the reason of a bug in the bot must reach the caller's monitor.
fn raise_again(raised: Exception) -> a {
  case raised {
    exception.Errored(term) -> raise_error(term)
    exception.Thrown(term) -> raise_throw(term)
    exception.Exited(term) -> raise_exit(term)
  }
}

@external(erlang, "erlang", "error")
fn raise_error(term: Dynamic) -> a

@external(erlang, "erlang", "throw")
fn raise_throw(term: Dynamic) -> a

@external(erlang, "erlang", "exit")
fn raise_exit(term: Dynamic) -> a

/// The next event of the selector: waits that many milliseconds for it, or with none for as
/// long as it takes.
pub fn received(
  selector selector: Selector(event),
  wait wait: Option(Int),
) -> Result(event, Nil) {
  case wait {
    Some(ms) -> process.selector_receive(from: selector, within: ms)
    None -> Ok(process.selector_receive_forever(from: selector))
  }
}

/// Takes one event after another, hands each to `step` (`Error(Nil)` for the passed
/// deadline) and ends the worker when it says so, until it gives the verdict.
pub fn collect(
  collector collector: Collector(event),
  state state: state,
  step step: fn(state, Result(event, Nil)) -> Step(state, verdict),
) -> verdict {
  collecting(collector:, state:, step:, stopped: False)
}

fn collecting(
  collector collector: Collector(event),
  state state: state,
  step step: fn(state, Result(event, Nil)) -> Step(state, verdict),
  stopped stopped: Bool,
) -> verdict {
  let wait = case stopped {
    True -> None
    False -> Some(int.max(0, collector.deadline - collector.now_ms()))
  }
  let Step(state:, stop_worker:, verdict:) =
    step(state, collector.receive(wait))
  case stop_worker {
    True -> process.kill(collector.worker)
    False -> Nil
  }
  case verdict {
    Some(verdict) -> verdict
    None ->
      collecting(collector:, state:, step:, stopped: stopped || stop_worker)
  }
}
