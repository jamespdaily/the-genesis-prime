//// The health handler's callback (`genesis_prime_health_ffi:log/2`) and the text that says why
//// it was not added. The callback is called directly with events of each shape, and through the
//// real logger for the handler a bad config must not remove. No client or server rule is
//// involved: OTP's logger levels and handler rules are the evidence, read in OTP's
//// `logger_backend.erl`.

import genesis_prime/platform/health/health
import genesis_prime/platform/health/report.{Counts}
import gleam/erlang/atom
import gleam/erlang/process
import gleam/list
import gleam/string
import support/health_logger_support.{
  AMap, AlreadyExist, BadLevel, CountersNotAReference, InvalidHandler, NoConfig,
  NoCounters, NoLevel, NoMessage, NotAMap, OtherTuple, Returned,
}
import support/health_support
import tools/owned_test

/// Source: OTP's logger levels in order (`logger:level()`: emergency, alert, critical, error,
/// warning, notice, info, debug) and `dev/load/load_sample_ffi.erl:82-86`, which counts the
/// same three groups.
pub fn the_handler_adds_one_to_the_slot_of_each_level_from_warning_up_and_nothing_below_test() -> Nil {
  use <- owned_test.run(30_000)
  let rows = [
    #("warning", Counts(warning: 1, error: 0, critical_or_worse: 0)),
    #("error", Counts(warning: 0, error: 1, critical_or_worse: 0)),
    #("critical", Counts(warning: 0, error: 0, critical_or_worse: 1)),
    #("alert", Counts(warning: 0, error: 0, critical_or_worse: 1)),
    #("emergency", Counts(warning: 0, error: 0, critical_or_worse: 1)),
    #("notice", Counts(warning: 0, error: 0, critical_or_worse: 0)),
    #("info", Counts(warning: 0, error: 0, critical_or_worse: 0)),
    #("debug", Counts(warning: 0, error: 0, critical_or_worse: 0)),
  ]
  list.each(rows, fn(row) {
    let #(level, expected) = row
    let counters = health.new_counters()
    assert health_logger_support.deliver(level, counters) == Returned("ok")
      as { "the callback returns ok for a " <> level <> " event" }
    assert health.counts(counters) == expected
      as { "the slots after one " <> level <> " event" }
  })
}

/// Source: OTP `logger_backend.erl:33-64` removes a handler whose callback raises, so a callback
/// that raised on a line it cannot read would lose every later count and the handler.
pub fn the_handler_given_an_event_it_cannot_read_returns_ok_and_the_logger_keeps_it_listed_test() -> Nil {
  use <- owned_test.run(30_000)
  let counters = health.new_counters()
  // The control: a good event is counted, so the rows below cannot pass by a callback that does
  // nothing.
  assert health_logger_support.deliver("warning", counters) == Returned("ok")
  assert health.counts(counters)
    == Counts(warning: 1, error: 0, critical_or_worse: 0)
    as "a good warning event is counted"

  let odd = [
    #("an event with no level", NoLevel),
    #("an event with a level that is not one", BadLevel),
    #("an event that is not a map", NotAMap),
  ]
  list.each(odd, fn(row) {
    let #(name, event) = row
    let fresh = health.new_counters()
    assert health_logger_support.deliver_odd(event, fresh) == Returned("ok")
      as { name <> " returns ok" }
    assert health.counts(fresh)
      == Counts(warning: 0, error: 0, critical_or_worse: 0)
      as { name <> " is counted nowhere" }
  })
  assert health_logger_support.deliver_odd(NoMessage, health.new_counters())
    == Returned("ok")
    as "an event with a level and no message returns ok"

  let missing = [
    #("a config with no counters", NoCounters),
    #("a config with no config key", NoConfig),
    #(
      "a config whose counters are not a counters reference",
      CountersNotAReference,
    ),
  ]
  list.each(missing, fn(row) {
    let #(name, config) = row
    assert health_logger_support.deliver_without(config, "warning")
      == Returned("ok")
      as { name <> " returns ok" }
  })

  // Through the real logger: a handler whose config has no counters, with the test's domain
  // filter. A raise would have the logger remove the handler (`logger_backend` calls
  // `logger:remove_handler` in the logging process, so the removal is done when the logging call returns),
  // and `set_handler_level` then fails, as the support's `ok =` match refuses a missing handler.
  let names = health_logger_support.new_names()
  health_logger_support.add_handler_without_counters(
    names.handler,
    names.domain,
  )
  health_logger_support.remove_handler_when_owner_ends(names.handler)
  health_logger_support.log_in_domain("warning", names.domain, "a line")
  health_logger_support.set_handler_level(names.handler, "all")
  assert health_logger_support.listed_times(names.handler) == 1
    as "the handler with no counters in its config is still listed after a warning through the logger"
}

/// Source: OTP `logger_server` error shapes, measured: `{already_exist, Id}` for an id held and
/// `{invalid_handler, {function_not_exported, ..}}` for a module without `log/2`. Review 2
/// finding 4 on issue 1805: the text of a refusal must not print the handler's config.
pub fn a_boot_error_is_described_by_the_handler_id_and_the_reason_and_holds_no_config_value_test() -> Nil {
  use <- owned_test.run(30_000)
  let id = atom.create("health_boot_error_handler")
  let counters = health.new_counters()
  let rows = [
    #("an id that is held", AlreadyExist, "already_exist"),
    #("a module that is not a handler", InvalidHandler, "invalid_handler"),
    #("any other tuple", OtherTuple, "something_else"),
  ]
  list.each(rows, fn(row) {
    let #(name, reason, tag) = row
    let text =
      health.boot_error_text(
        id,
        health_logger_support.boot_reason(reason, id, counters),
      )
    assert string.contains(text, "health_boot_error_handler")
      as { name <> ": the text names the handler id" }
    assert string.contains(text, tag)
      as { name <> ": the text names the reason" }
    assert !string.contains(text, "#Ref")
      as { name <> ": no reference in the text" }
    assert !string.contains(text, "counters")
      as { name <> ": no config value in the text" }
  })
  // A reason that is not a tuple at all: the id is named, and the map's content is not.
  let text =
    health.boot_error_text(
      id,
      health_logger_support.boot_reason(AMap, id, counters),
    )
  assert string.contains(text, "health_boot_error_handler")
    as "a reason that is a map: the text names the handler id"
  assert !string.contains(text, "#Ref")
    as "a reason that is a map: no reference"
  assert !string.contains(text, "counters")
    as "a reason that is a map: no config value"
}

/// Source: the CI run of pull request 1838, job `gleam-test 1/3`: `a_killed_sampler_leaves_..._test`
/// read `{counts,0,1,0}` in its report of attempt 1, an error line another test logged after
/// `health.install` added the handler and before the test added its domain filter. OTP
/// `logger_backend.erl:46-54` reads a handler's config once and runs its filters and callback in
/// the logging process, so a handler without its filter counts every line of the node until the
/// filter is added. A process that logs an error line of another domain without pause stands for
/// that other test; the domain keeps the line off the console (the default handler stops it).
pub fn a_rig_handler_counts_nothing_logged_before_its_filter_stood_test() -> Nil {
  use <- owned_test.run(30_000)
  let flood_domain = atom.create("health_handler_test_flood")
  let flood = process.spawn(fn() { flood(flood_domain) })
  list.each(list.repeat(Nil, 30), fn(_) {
    let rig =
      health_support.rig(folder: "no file is written")
      |> health_support.with_handler
    assert health.counts(rig.counters)
      == Counts(warning: 0, error: 0, critical_or_worse: 0)
      as "the counts of a rig's handler right after it stood"
  })
  process.kill(flood)
}

fn flood(domain: atom.Atom) -> Nil {
  health_logger_support.log_in_domain("error", domain, "a line of another test")
  flood(domain)
}
