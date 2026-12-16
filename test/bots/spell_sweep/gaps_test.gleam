//// The gap the sweep states reaches the coverage measure: the bot cancels the open cast of a
//// refused release, and `spell_sweep.gaps()` says that whether the client does this is not
//// read, in the registry the section prints (`tools/coverage/gaps`).

import gleam/list
import gleam/string
import simplifile
import tools/coverage/gaps
import tools/owned_test
import unitest

pub fn the_registry_lists_the_cancel_after_a_refused_release_as_a_spell_sweep_gap_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries =
    list.filter(gaps.registry(), fn(entry) { entry.area == "Spell sweep" })
  let assert [entry] =
    list.filter(entries, fn(entry) { string.contains(entry.missing, "0x801") })
    as "one entry of the area Spell sweep is about the cancel"
  list.each(["0x801", "refuses the release", "not read"], fn(words) {
    assert string.contains(entry.missing, words)
      as { "the sentence names " <> words <> ": " <> entry.missing }
  })
  assert gaps.breaches(entries: [entry]) == []
    as "the sentence holds no change-log word and the entry is whole"
}

/// The doc comment above the first line of `file` that starts with `definition`.
fn doc_above(file file: String, definition definition: String) -> String {
  let assert Ok(text) = simplifile.read(file) as { file <> " is read" }
  let assert Ok(#(before, _)) = string.split_once(text, "\n" <> definition)
    as { file <> " defines " <> definition }
  string.split(before, "\n")
  |> list.reverse
  |> list.take_while(fn(line) { string.starts_with(string.trim(line), "///") })
  |> list.reverse
  |> string.join("\n")
}

/// The sweep presses an ability with 0x9a, and the client's default (hold-to-continue) key
/// sends 0x4db for it (opcode.0x4db): the registry says so in an entry of the area Spell sweep,
/// and the docs of the bot's press and release no longer say the press is what the client's
/// action bar sends.
pub fn the_gap_states_the_sweep_presses_0x9a_where_the_client_sends_0x4db_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entries =
    list.filter(gaps.registry(), fn(entry) { entry.area == "Spell sweep" })
  let assert [entry] =
    list.filter(entries, fn(entry) { string.contains(entry.missing, "0x4db") })
    as "one entry of the area Spell sweep is about the key's message"
  list.each(["0x9a", "0x4db", "default", "not"], fn(words) {
    assert string.contains(entry.missing, words)
      as { "the sentence names " <> words <> ": " <> entry.missing }
  })
  assert gaps.breaches(entries: [entry]) == []
    as "the sentence holds no change-log word and the entry is whole"
  let docs = [
    #("dev/bots/game_client.gleam", "pub fn press_ability("),
    #("dev/bots/spell_sweep.gleam", "fn released("),
  ]
  list.each(docs, fn(of) {
    let doc = doc_above(file: of.0, definition: of.1)
    assert doc != "" as { of.1 <> " has a doc comment" }
    assert !string.contains(doc, "as the client's action bar does")
      && !string.contains(doc, "as the client's action bar sends it")
      as {
        of.1 <> " does not say the press is the client's action bar's: " <> doc
      }
  })
}
