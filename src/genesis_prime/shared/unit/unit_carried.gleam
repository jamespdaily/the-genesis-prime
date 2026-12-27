//// What a unit leaves for the next stay of the connection:
//// the counters a creature and a save compare across stays, and whether the client's moves had
//// the player moving. A unit that ends gives it in its last message
//// (genesis_prime/character/message `UnitEnded`), so the host needs no unit state to start the
//// next stay. Types only.

import genesis_prime/shared/combat/ability_charges.{type Book}
import gleam/set.{type Set}

/// The counters of the connection's life the next unit goes on from (`UnitStart`): the move
/// sequence number, the number of the last report and the movement kinds already logged as not
/// relayed, the move speed setting the client last chose, which is the connection's and not a
/// stay's (`sprint.starting`), and whether the player was moving when the stay ended, which a
/// join from inside the world keeps (`movement.started_moving`), and the charges the player
/// holds of its abilities, which the client keeps across a map change (`ability_charges.settled`), and whether a camp is
/// running, whose countdown the client keeps across a map change too (`camp.entering`).
pub type Carried {
  Carried(
    move_seq: Int,
    report_seq: Int,
    unrelayed_logged: Set(Int),
    sprint_setting: Int,
    moving: Bool,
    charges: Book,
    camping: Bool,
  )
}
