//// The gaps the sweep states reach the coverage measure: `vendor_sweep.gaps()` says what the
//// sweep does not read, in the registry the section prints (`tools/coverage/gaps`).

import gleam/list
import gleam/string
import tools/coverage/gaps
import tools/owned_test
import unitest

pub fn the_registry_lists_what_the_vendor_sweep_does_not_read_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries =
    list.filter(gaps.registry(), fn(entry) { entry.area == "Vendor sweep" })
  assert entries != [] as "the registry holds entries of the area Vendor sweep"
  let text = string.join(list.map(entries, fn(entry) { entry.missing }), "\n")
  list.each(
    [
      "60", "61", "prerequisite", "15", "Item_Unique", "30", "sold out", "13",
      "0x167", "cash", "not read", "22 start-zone items", "window length",
      "the client holds none", "worked out by hand", "fairly sure",
    ],
    fn(words) {
      assert string.contains(text, words)
        as { "the entries name " <> words <> ": " <> text }
    },
  )
  assert !string.contains(text, "44 stock rows")
    as "every row is held to the client's prices now, so no entry says only 44 rows are"
  assert gaps.breaches(entries:) == []
    as "no sentence holds a change-log word and every entry is whole"
}
