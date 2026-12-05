//// What a bot whose own unit died answers to the server's resurrection offer (0x1b3).
////
//// A rule: the decoded offer and the time already waited in, one answer out; the bot carries
//// it out and decides nothing else. The client's Death window (`UI/Death/death.lua`, fact
//// `death.window`) shows each choice only when its flag is in the offered byte, and enables it
//// only when the death penalty has run out and, for Wake Here, its cooldown too.

import genesis_prime/data/message/resurrection_window.{type ResurrectionWindow}

/// The choice the bot sends in its 0x15a, or the time it waits first, or why it takes none.
pub type Answer {
  /// Send this choice (1 Wake Here, 2 Holocrypt).
  Choose(choice: Int)
  /// Wait this many more milliseconds, then ask again with the time waited.
  Wait(ms: Int)
  /// The offered byte holds neither Wake Here nor Holocrypt.
  Stop(choices: Int)
}

/// The answer to the offer after `waited_ms` since it came.
pub fn answer(
  offer offer: ResurrectionWindow,
  waited_ms waited_ms: Int,
) -> Answer {
  Wait(ms: offer.choices + waited_ms)
}
