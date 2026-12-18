//// Which of the types 232, 194 and 195 the rule reads, and the picture of what the server
//// leaves undone for them (`prerequisite.is_read`, `prerequisite.gaps`): the coverage measure
//// prints the picture, so it must name the plane the server holds, the scene state it does not
//// hold and the first unit that is not the player.

import genesis_prime/data/gap
import genesis_prime/shared/quest/prerequisite
import gleam/list
import gleam/string
import tools/owned_test
import unitest

pub fn types_232_194_195_are_in_the_read_names_list_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([232, 194, 195], fn(type_id) {
    assert prerequisite.is_read(type_id:)
      as "the server decides the plane and the mount conditions"
  })
  // The glider and spaceship types, which the facts also hold and no row uses, stay unread.
  list.each([197, 198], fn(type_id) {
    assert !prerequisite.is_read(type_id:)
      as "the glider and spaceship conditions are not decided here"
  })
}

pub fn plane_and_mount_gap_is_listed_by_the_coverage_measure_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  let entries =
    list.filter(prerequisite.gaps(), fn(entry) {
      let gap.Entry(missing:, ..) = entry
      string.contains(missing, "types 232, 194 and 195")
    })
  let assert [gap.Entry(area:, missing:)] = entries
    as "one entry names types 232, 194 and 195"
  assert area == "Prerequisites"
  assert missing
    == "the plane and the mount ground a player stands on (types 232, 194 and 195): the server sends no plane message (0x172) and applies no ChangePlane effect, so every player holds plane 1 and none is in the Void (a guess from Spell4Effects 208264, the client's start mask is not read); the server holds no scene state (word 0x398), so it reads it as not set and refuses a mount only where a zone of the chain holds flag 0x10 (586 of 3,436 zones), while the client also refuses one when the scene state is set and no zone of the chain holds flag 0x10 or 0x100 (2,838 zones)"
  list.each(["now", "yet", "no longer", "used to", "so far", "still"], fn(word) {
    assert !list.contains(string.split(string.lowercase(missing), " "), word)
      as "the sentence states the gap with no word of time"
  })
  assert !string.contains(missing, "#") as "the sentence names no issue"
}
