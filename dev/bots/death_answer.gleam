//// What a bot whose own unit died answers to the server's resurrection offer (0x1b3).
////
//// A rule: the decoded offer and the time already waited in, one answer out; the bot carries
//// it out and decides nothing else. The client's Death window (`UI/Death/death.lua` 354 to
//// 425, fact `death.window`) shows each choice only when its flag is in the offered byte, sends
//// the choice with the flag's own number in its 0x15a (`opcode.0x15a`), and enables it only
//// when the death penalty has run out and, for Wake Here, its cooldown too; Holocrypt has no
//// cooldown. The forced-release countdown is a display, never a gate.
////
//// The bot's order is its own choice, not the game's: Wake Here when it is offered, Holocrypt
//// only when it is not. Wake Here with a cost above 0 counts as not offered: the client enables
//// it only when the player's credits cover the cost, and no currency is sent to the client, so
//// the button stays disabled and a choice for it is one the client would not send
//// (`death.window`). The server offers it with no cost (`death.server_choices`).

import genesis_prime/data/message/resurrection_window.{type ResurrectionWindow}
import gleam/int

/// The choice the bot sends in its 0x15a, or the time it waits first, or why it takes none.
pub type Answer {
  /// Send this choice (1 Wake Here, 2 Holocrypt).
  Choose(choice: Int)
  /// Wait this many more milliseconds, then ask again with the time waited.
  Wait(ms: Int)
  /// The offered byte holds neither Wake Here nor Holocrypt.
  Stop(choices: Int)
}

/// The flag and choice number of Wake Here.
const wake_here = 1

/// The flag and choice number of Holocrypt.
const holocrypt = 2

/// The answer to the offer after `waited_ms` since it came.
pub fn answer(
  offer offer: ResurrectionWindow,
  waited_ms waited_ms: Int,
) -> Answer {
  let in_the_byte = fn(flag) { int.bitwise_and(offer.choices, flag) != 0 }
  let wake_here_enabled = in_the_byte(wake_here) && offer.wake_here_cost == 0
  let gated_by = case wake_here_enabled, in_the_byte(holocrypt) {
    True, _ ->
      Ok(#(
        wake_here,
        int.max(offer.death_penalty_ms, offer.wake_here_cooldown_ms),
      ))
    False, True -> Ok(#(holocrypt, offer.death_penalty_ms))
    False, False -> Error(Nil)
  }
  case gated_by {
    Error(Nil) -> Stop(choices: offer.choices)
    Ok(#(choice, countdown_ms)) ->
      case countdown_ms - waited_ms {
        left if left > 0 -> Wait(ms: left)
        _ -> Choose(choice:)
      }
  }
}
