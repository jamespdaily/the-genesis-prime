//// What the channels service's shell is started with. Its rule asks the store, so its settings
//// stand apart from those of the services in `root/server` that ask nothing.

import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/service/service.{type Reach, type Sent}
import genesis_prime/platform/service/shell as service_shell
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import gleam/option.{None}

pub type Settings =
  service_shell.Settings(
    channels_rule.Settings,
    channels_rule.State,
    store.Request,
    channels_rule.Message,
    store.Answer,
    channels_rule.Addressed,
  )

/// The channels rule with the waits `limits`, and `directory` to carry its store asks.
pub fn settings(
  limits limits: channels_rule.Settings,
  reach reach: Reach(channels_rule.Addressed),
  directory directory: fn(store.Request, Deadline, fn(store.Answer) -> Nil) ->
    Result(Sent, Nil),
  shutdown_ms shutdown_ms: Int,
  time time: service_shell.ServiceTime,
) -> Settings {
  service_shell.Settings(
    rule: step.Rule(..channels_rule.rule(), settings: limits),
    reach:,
    directory:,
    shutdown_ms:,
    found_at: None,
    time:,
  )
}
