//// What a unit leaves for the next stay of the connection (the Design of #1483, 4.2 and 4.7):
//// the counters a creature and a save compare across stays, and whether the client's moves had
//// the player moving. A unit that ends gives it in its last message
//// (genesis_prime/character/message `UnitEnded`), so the host needs no unit state to start the
//// next stay. Types only.

import gleam/set.{type Set}

/// The counters of the connection's life the next unit goes on from (`UnitStart`): the move
/// sequence number, the number of the last report and the movement kinds already logged as not
/// relayed, the move speed setting the client last chose, which is the connection's and not a
/// stay's (`sprint.starting`), and whether the player was moving when the stay ended, which a
/// join from inside the world keeps (`movement.started_moving`).
pub type Carried {
  Carried(
    move_seq: Int,
    report_seq: Int,
    unrelayed_logged: Set(Int),
    sprint_setting: Int,
    moving: Bool,
  )
}
