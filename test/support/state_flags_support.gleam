//// A player's own movement state as a test sets it: the word of state flags its client last sent.

import genesis_prime/unit/movement/movement

/// The movement state once the player's client has sent `flags`.
pub fn sent(state state: movement.State, flags flags: Int) -> movement.State {
  let assert Ok(next) =
    movement.moved(
      state:,
      moves: movement.Moves(client_clock: 0x1234, commands: [
        movement.StateFlags(flags:),
      ]),
    )
    as "the word is within the client's 18 bits"
  next
}
