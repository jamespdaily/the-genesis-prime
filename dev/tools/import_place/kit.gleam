//// The auto-attacks and specials of a place's creatures that the server runs.

import genesis_prime/shared/creature/boss_ability
import tools/import_place/facts.{type Facts}
import tools/import_place/place_file.{type Encounter}

pub type Refused {
  Refused(encounter: String, spell4_id: Int, reason: String)
}

/// How many of the file's entries are taken.
pub type Count {
  Count(taken: Int, read: Int)
}

pub type Kit {
  Kit(
    rows: List(boss_ability.Row),
    refused: List(Refused),
    autos: Count,
    specials: Count,
  )
}

pub fn kit(
  encounters _encounters: List(Encounter),
  facts _facts: Facts,
) -> Kit {
  todo
}
