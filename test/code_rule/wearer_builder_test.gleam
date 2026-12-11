//// The one-builder rule for the player the equip checks read. The connection's equip check, the
//// quest turn-in's reward choice and the session's equip comparison each read an
//// `equip_requirement.Wearer`, and each must be the one `wearer.of` builds: the equip verdict
//// compares the client with the server's rule only when that rule is the connection's. So a file
//// of `src` or `dev` that writes `Wearer(` is a second builder, unless the list below states it.
//// The list is exact: a file on it that no longer builds a wearer fails as well.

import code_rule/source
import gleam/list
import gleam/string
import tools/owned_test
import unitest

/// A file that writes `Wearer(`, and why.
const builders = [
  #(
    "src/genesis_prime/character/item/equip_requirement.gleam",
    "the type's own module",
  ),
  #("src/genesis_prime/character/item/wearer.gleam", "the shared builder"),
  #(
    "dev/bots/quest_plan.gleam",
    "gap: a bot has no character row, items, loadout or place for `wearer.of`, so it builds its own wearer with an empty checker (no items, no achievements) to predict the reward choices the server offers",
  ),
]

pub fn one_builder_makes_every_wearer_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  let found =
    list.append(source.files(under: "src"), source.files(under: "dev"))
    |> list.filter(fn(file) { string.contains(file.text, "Wearer(") })
    |> list.map(fn(file) { file.path })
    |> list.sort(string.compare)
  assert found
    == list.sort(list.map(builders, fn(row) { row.0 }), string.compare)
    as "only the files this list states write `Wearer(`; any other builds a wearer the connection does not, and a file that no longer does is removed from the list"
}
