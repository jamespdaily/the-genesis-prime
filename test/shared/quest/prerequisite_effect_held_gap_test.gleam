//// The picture of what the server leaves undone for prerequisite type 102
//// (`prerequisite.gaps`): the coverage measure prints it, so it must name what a reader
//// needs to know about whose effect list the type reads and which effects the list holds.

import genesis_prime/data/gap
import genesis_prime/shared/quest/prerequisite
import gleam/list
import gleam/string
import tools/owned_test
import unitest

pub fn the_picture_names_the_102_gap_and_the_unit_it_is_read_on_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  let entries =
    list.filter(prerequisite.gaps(), fn(entry) {
      let gap.Entry(missing:, ..) = entry
      string.contains(missing, "type 102")
    })
  let assert [gap.Entry(area:, missing:)] = entries
    as "one entry names type 102"
  assert area == "Prerequisites"
  list.each(
    [
      #("the caster's own unit", "the unit it is read on"),
      #("a struck unit", "a unit the caster struck is not read"),
      #("heal", "a heal applied at once is not held"),
      #("restriction", "an ability restriction is not held"),
      #("another caster", "another caster's effects on a unit are not held"),
    ],
    fn(word) {
      let #(text, why) = word
      assert string.contains(missing, text) as why
    },
  )
  list.each(["now", "yet", "no longer", "used to", "so far", "still"], fn(word) {
    assert !list.contains(string.split(string.lowercase(missing), " "), word)
      as "the sentence states the gap with no word of time"
  })
}
