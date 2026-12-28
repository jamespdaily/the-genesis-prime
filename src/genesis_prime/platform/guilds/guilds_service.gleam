//// What the guilds service's shell is started with. Its rule asks the store, so its settings
//// stand apart from those of the services in `root/server` that ask nothing.

import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/service/service.{type Reach, type Sent}
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import gleam/option.{None}

pub type Settings =
  service_shell.Settings(
    guilds_rule.Settings,
    guilds_rule.State,
    store.Request,
    guilds_rule.Message,
    store.Answer,
    guilds_rule.Addressed,
  )

/// The guilds rule with the waits `limits`, and `directory` to carry its store asks.
pub fn settings(
  limits limits: guilds_rule.Settings,
  reach reach: Reach(guilds_rule.Addressed),
  directory directory: fn(store.Request, Deadline, fn(store.Answer) -> Nil) ->
    Result(Sent, Nil),
  shutdown_ms shutdown_ms: Int,
  time time: service_shell.ServiceTime,
) -> Settings {
  service_shell.Settings(
    rule: step.Rule(
      ..guilds_rule.rule(influence: limits.influence),
      settings: limits,
    ),
    reach:,
    directory:,
    shutdown_ms:,
    found_at: None,
    time:,
  )
}
