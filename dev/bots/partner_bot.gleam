//// The partner bot. Stub.

import bots/login_client.{type Ports}
import bots/sitting_bot

/// Logs in as the seated bot and serves the character `near` until it is told to camp.
pub fn play(
  ports _ports: Ports,
  seat _seat: sitting_bot.Seat,
  near _near: String,
  report _report: fn(String) -> Nil,
) -> Nil {
  panic as "the partner bot is not built"
}
