//// The five cinematic client messages are a gap the coverage measure prints: the server plays
//// no cinematic and the client's tables hold no scene content. Evidence for the five ids:
//// 0x71D, 0x71E, 0x71F, 0x720 and 0x721 are the cinematic messages the client sends, and the
//// message map lists them unhandled. While the entry stands, no routing row takes one; a
//// change that routes one removes the entry in the same step.

import genesis_prime/data/gap
import genesis_prime/link/routing
import gleam/int
import gleam/list
import gleam/string
import tools/coverage/gaps
import tools/owned_test
import unitest

const cinematic_ids = [0x071D, 0x071E, 0x071F, 0x0720, 0x0721]

/// The registry's entries of the area Cinematics.
fn cinematic_entries() -> List(gap.Entry) {
  list.filter(gaps.registry(), fn(entry) { entry.area == "Cinematics" })
}

/// The one entry, or a failure saying the registry holds none or several.
fn the_entry() -> gap.Entry {
  let assert [entry] = cinematic_entries()
    as "the registry holds one entry of the area Cinematics"
  entry
}

pub fn cinematic_gap_entry_states_the_missing_scene_content_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entry = the_entry()
  list.each(
    [
      "plays no cinematic",
      "five cinematic messages",
      "no handler",
      "no scene content",
      "actors and camera",
    ],
    fn(words) {
      assert string.contains(entry.missing, words)
        as { "the sentence says " <> words <> ": " <> entry.missing }
    },
  )
  assert string.contains(gaps.report(), entry.missing)
    as "the printed section holds the entry's sentence"
}

pub fn cinematic_gap_wording_passes_the_gap_rule_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entry = the_entry()
  assert gaps.breaches(entries: [entry]) == []
    as "the entry is whole and holds no change-log word"
  // A sentence of this gap names no row's id and no number: the five messages are counted in
  // words, and the ids stay in the tests.
  assert !string.contains(entry.missing, "0x")
    as "the sentence holds no message id"
  list.each(string.to_graphemes(entry.missing), fn(character) {
    assert int.parse(character) == Error(Nil)
      as { "the sentence holds the digit " <> character }
  })
  assert !list.contains(
    string.split(string.lowercase(entry.missing), " "),
    "still",
  )
    as "the sentence holds the word still, which the gap wording leaves out"
}

pub fn cinematic_messages_are_not_routed_while_the_gap_stands_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entry = the_entry()
  assert entry.area == "Cinematics"
    as "the entry stands while the ids are unrouted"
  list.each(cinematic_ids, fn(id) {
    list.each([routing.OnItsOwn, routing.InsideWorldMessage], fn(arrival) {
      assert routing.placed(arrival:, message_id: id) == Error(Nil)
        as {
          "message "
          <> string.inspect(id)
          <> " has a routing row, so the cinematic gap entry is removed with it"
        }
    })
  })
}
