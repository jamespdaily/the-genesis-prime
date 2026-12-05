//// What the health tests do to the handler's callback and to Erlang's logger: calls of the
//// callback with events of every shape, a handler of the test's own that counts only the
//// lines of the test's own domain, the changes one logger test makes to the logger's settings,
//// and a guardian that puts the node's logger settings back.

import genesis_prime/platform/health/health.{type Counters}
import gleam/dynamic.{type Dynamic}
import gleam/erlang/atom.{type Atom}
import gleam/int
import support/recording_support

/// What the callback did with a call: what it returned, or the raise's text.
pub type Outcome {
  Returned(String)
  Raised(String)
}

/// An event the callback cannot read.
pub type Odd {
  NoLevel
  BadLevel
  NoMessage
  NotAMap
}

/// A config the callback cannot count with.
pub type Missing {
  NoCounters
  NoConfig
  CountersNotAReference
}

/// How a known filter is replaced under its own id.
pub type Variant {
  OtherFunction
  AnonymousFunction
  OtherArguments
}

/// A reason the logger gives for a refused handler.
pub type Reason {
  AlreadyExist
  InvalidHandler
  OtherTuple
  AMap
}

/// The logger's settings held by `hold_logger`.
pub type Held

/// The term the logger gives for a refused handler of this id, with the counters where a
/// careless text would print them.
@external(erlang, "health_logger_support_ffi", "boot_reason")
pub fn boot_reason(reason: Reason, id: Atom, counters: Counters) -> Dynamic

/// The callback, given a good event of this level (`debug` to `emergency`).
@external(erlang, "health_logger_support_ffi", "deliver")
pub fn deliver(level: String, counters: Counters) -> Outcome

/// The callback, given an event that lacks what it reads or holds what it cannot use.
@external(erlang, "health_logger_support_ffi", "deliver_odd")
pub fn deliver_odd(odd: Odd, counters: Counters) -> Outcome

/// The callback, given a good event of this level and a config with no usable counters.
@external(erlang, "health_logger_support_ffi", "deliver_without")
pub fn deliver_without(missing: Missing, level: String) -> Outcome

/// A new handler id and the domain that only this test's lines carry.
pub type Names {
  Names(handler: Atom, domain: Atom)
}

pub fn new_names() -> Names {
  let number = int.to_string(recording_support.unique_number())
  Names(
    handler: atom.create("health_test_handler_" <> number),
    domain: atom.create("health_test_domain_" <> number),
  )
}

/// Adds a handler with the health callback and a config that holds no counters, and the test's
/// domain filter.
@external(erlang, "health_logger_support_ffi", "add_handler_without_counters")
pub fn add_handler_without_counters(id: Atom, domain: Atom) -> Nil

/// Adds a handler with this module's `log/2`, these counters and the test's domain filter.
@external(erlang, "health_logger_support_ffi", "add_handler")
pub fn add_handler(
  id: Atom,
  module: Atom,
  counters: Counters,
  domain: Atom,
) -> Nil

/// Adds the test's domain filter to a handler `install` added.
@external(erlang, "health_logger_support_ffi", "add_domain_filter")
pub fn add_domain_filter(id: Atom, domain: Atom) -> Nil

/// Puts these counters in the config of a handler `install` added with others, so that no line
/// logged before the handler's filter stood is in them.
@external(erlang, "health_logger_support_ffi", "give_counters")
pub fn give_counters(id: Atom, counters: Counters) -> Nil

@external(erlang, "health_logger_support_ffi", "remove_handler")
pub fn remove_handler(id: Atom) -> Nil

/// How many times the logger lists the handler id.
@external(erlang, "health_logger_support_ffi", "listed_times")
pub fn listed_times(id: Atom) -> Int

/// The handler's module as text, and whether its config holds these counters.
@external(erlang, "health_logger_support_ffi", "handler_config")
pub fn handler_config(id: Atom, counters: Counters) -> #(String, Bool)

@external(erlang, "health_logger_support_ffi", "set_handler_level")
pub fn set_handler_level(id: Atom, level: String) -> Nil

/// A second handler filter under an id the rule does not know.
@external(erlang, "health_logger_support_ffi", "add_handler_filter")
pub fn add_handler_filter(id: Atom, filter_id: Atom, domain: Atom) -> Nil

/// Removes the second handler filter.
@external(erlang, "health_logger_support_ffi", "remove_handler_filter")
pub fn remove_handler_filter(id: Atom, filter_id: Atom) -> Nil

/// Puts the test's domain filter back under its own id, whatever stands there now.
@external(erlang, "health_logger_support_ffi", "restore_domain_filter")
pub fn restore_domain_filter(id: Atom, domain: Atom) -> Nil

/// The domain filter's id with another function, with an anonymous fun that calls the same
/// function with the same arguments, or with the same function and the arguments of `other`.
@external(erlang, "health_logger_support_ffi", "replace_handler_filter")
pub fn replace_handler_filter(
  id: Atom,
  variant: Variant,
  domain: Atom,
  other: Atom,
) -> Nil

/// A primary filter of the test's own that ignores every event.
@external(erlang, "health_logger_support_ffi", "add_primary_probe")
pub fn add_primary_probe(filter_id: Atom, domain: Atom) -> Nil

/// Removes the probe.
@external(erlang, "health_logger_support_ffi", "remove_primary_filter")
pub fn remove_primary_filter(filter_id: Atom) -> Nil

/// The probe re-added with another function or with the arguments of `other`.
@external(erlang, "health_logger_support_ffi", "replace_primary_filter")
pub fn replace_primary_filter(
  filter_id: Atom,
  variant: Variant,
  other: Atom,
) -> Nil

/// Sets a module level for this module's own name, which no other test logs from.
@external(erlang, "health_logger_support_ffi", "set_module_level")
pub fn set_module_level(module: Atom) -> Nil

/// Takes the module level off again.
@external(erlang, "health_logger_support_ffi", "unset_module_level")
pub fn unset_module_level(module: Atom) -> Nil

/// Logs one line of this level (`debug` to `emergency`) with the test's domain.
@external(erlang, "health_logger_support_ffi", "log_in_domain")
pub fn log_in_domain(level: String, domain: Atom, text: String) -> Nil

/// Holds the logger's settings as they are now and starts a guardian that puts them back if
/// the calling process ends first. A test that uses it is `serial`: it puts back the node's
/// primary level, filters, module levels and handlers, which every test shares.
@external(erlang, "health_logger_support_ffi", "hold_logger")
pub fn hold_logger() -> Held

/// Puts the held settings back and stops the guardian.
@external(erlang, "health_logger_support_ffi", "release_logger")
pub fn release_logger(held: Held) -> Nil

/// Removes the handler once the calling process ends. For a test that is not serial, which may
/// put back nothing else.
@external(erlang, "health_logger_support_ffi", "remove_handler_when_owner_ends")
pub fn remove_handler_when_owner_ends(id: Atom) -> Nil
