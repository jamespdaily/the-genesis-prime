//// The picture of what the server leaves undone for prerequisite types 102, 117 and 123
//// (`prerequisite.gaps`): the coverage measure prints it, so it must name what a reader
//// needs to know about whose effect list type 102 reads and which effects the list holds, and
//// what of the map's public events the checks leave unread for types 117, 118, 119 and 123.

import genesis_prime/data/gap
import genesis_prime/shared/column_reading.{Reads}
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

pub fn the_picture_names_the_117_gap_as_no_public_event_ever_active_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  let entries =
    list.filter(prerequisite.gaps(), fn(entry) {
      let gap.Entry(missing:, ..) = entry
      string.contains(missing, "type 117")
    })
  let assert [gap.Entry(area:, missing:)] = entries
    as "one entry names type 117"
  assert area == "Prerequisites"
  list.each(
    [
      #("public event", "it names what the checks do not read"),
      #("active", "it names the state the condition asks of the event"),
      #("none", "it says no event is ever active"),
      #("comparison 1", "it says comparison 1 fails"),
      #("comparison 2", "it says comparison 2 passes"),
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
  assert !string.contains(missing, "#") as "the sentence names no issue"
}

pub fn type_123_reads_and_its_gap_is_listed_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("gaps")
  assert prerequisite.prerequisite_type_reading(prerequisite_type: 123) == Reads
    as "type 123 is decoded, so it reads and leaves no question open"
  // Types 117, 118, 119 and 123 are one gap: what of the public events the checks leave
  // unread.
  let entries =
    list.filter(prerequisite.gaps(), fn(entry) {
      let gap.Entry(missing:, ..) = entry
      string.contains(missing, "type 123")
    })
  let assert [gap.Entry(area:, missing:)] = entries
    as "one entry names type 123"
  assert area == "Prerequisites"
  list.each(
    [
      #("types 117, 118, 119 and 123", "it names the types that share the gap"),
      #("type 117", "it says what type 117 gives"),
      #("counts 0", "it says every objective counts 0 for type 123"),
      #(
        "the visibility of a creature reads every event goal as inactive",
        "it says what visibility gives type 118",
      ),
      #("leaves type 119 not read", "it says what visibility does with 119"),
      #(
        "the character's checks",
        "it names the checks that are told of no goal",
      ),
      #(
        "another player or a creature",
        "it names the other subjects that hold no goal",
      ),
      #("no bit as counted", "it says what they give type 119"),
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
  assert !string.contains(missing, "#") as "the sentence names no issue"
  let naming_118 =
    list.filter(prerequisite.gaps(), fn(entry) {
      let gap.Entry(missing:, ..) = entry
      string.contains(missing, "type 118")
    })
  assert list.length(naming_118) == 1
    as "no separate entry names type 118: the shared one holds it"
}
