//// The spells a creature's special is cast through.

import genesis_prime/data/gap
import genesis_prime/shared/creature/creature_attack

/// The parent a listed child is cast through.
pub fn parent_of(_spell4_id: Int) -> Result(Int, Nil) {
  Error(Nil)
}

/// How an ordinary creature's special of this spell is read.
pub fn reading_of(_spell4_id: Int) -> creature_attack.Reading {
  creature_attack.Ordinary
}

/// What the parents leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
