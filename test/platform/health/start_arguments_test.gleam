//// What the server's start gives the health report: nothing when `GENESIS_RECORD_DIR` is unset
//// or empty, and the folder's one file with the sampler's guessed period and shutdown allowance
//// when it is set. The lookup is planted here, since the environment is shared by every test.
//// The dashboard is a development tool, so the client has no say: the evidence is
//// `sitting.record_folder` (which reads the variable) and the design on issue 1805 ("Start
//// arguments", "Publication").

import genesis_prime
import genesis_prime/platform/health/health
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/driven_time
import support/login_support
import tools/owned_test

/// Source: `src/genesis_prime/root/sitting.gleam` `record_folder` (unset and empty are no folder);
/// the design's "Start arguments" (the file is `health.rec`, the period 5 s and the shutdown 1 s
/// are the design's marked guesses; the file's name does not end in `.jsonl`, since it holds one
/// framed record and not lines of a log).
pub fn the_health_setting_is_none_when_the_record_directory_is_unset_or_empty_and_the_folders_one_file_with_a_5_second_period_and_the_production_shutdown_allowance_when_set_test() -> Nil {
  use <- owned_test.run(5000)
  let settings = login_support.servers_settings_on(time: driven_time.new())

  assert genesis_prime.with_health(settings:, read: list.key_find([], _))
    == settings
    as "no GENESIS_RECORD_DIR, no health report"
  assert genesis_prime.with_health(settings:, read: list.key_find(
      [#("GENESIS_RECORD_DIR", "")],
      _,
    ))
    == settings
    as "an empty GENESIS_RECORD_DIR is no folder"

  let set =
    genesis_prime.with_health(settings:, read: list.key_find(
      [#("GENESIS_RECORD_DIR", "/sittings/one")],
      _,
    ))
  let assert Some(health.Settings(
    file:,
    period_ms:,
    shutdown_ms:,
    sample:,
    schedule:,
    ..,
  )) = set.health
    as "a folder gives the health report's settings"
  assert file == "/sittings/one/health.rec"
    as "the one file is health.rec in the folder"
  assert !string.ends_with(file, ".jsonl")
    as "the file holds one framed record, not lines of a log"
  assert period_ms == 5000 as "the period is 5 seconds"
  assert shutdown_ms == 1000 as "the production shutdown allowance is 1 second"
  assert sample == health.production_sample
    as "the production sample is the runtime's"
  assert schedule == health.production_schedule
    as "the production schedule is the timer's"
  assert genesis_prime.with_health(settings:, read: list.key_find([], _)).health
    == None
    as "the server's own settings carry no health report"
}
