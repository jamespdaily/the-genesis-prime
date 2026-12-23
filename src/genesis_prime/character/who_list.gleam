//// What a character in the world does with the who list: it tells the who index the row the
//// list shows of it.

import genesis_prime/platform/who_index
import genesis_prime/shared/chat/who.{type WhoPlayer}

/// What the host carries out for the who list.
pub type ShellEffect {
  /// Tell the who index.
  TellIndex(message: who_index.Message(WhoPlayer))
}
