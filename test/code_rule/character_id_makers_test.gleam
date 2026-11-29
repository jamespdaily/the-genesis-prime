//// The character id rule. `CharacterId` is opaque so that no module builds one from a
//// bare Int by naming its constructor, but Gleam cannot limit a public function to
//// chosen modules, so this rule does: a reference to `store.character_id` in a file of
//// `src` or `dev` outside the list below is a breach, reported at its line. Tests are
//// not read. The rule is shown on a planted file, then read over the real ones.

import code_rule/planted
import code_rule/source.{type SourceFile}
import code_rule/syntax
import gleam/int
import gleam/list
import owned_test
import unitest

const store_module = "genesis_prime/store"

/// The files that may make an id, each with its reason.
const makers = [
  #("src/genesis_prime/store.gleam", "defines the type and the maker"),
  #("src/genesis_prime/store/worker.gleam", "reads the character table's rows"),
  #(
    "src/genesis_prime/game/character_select.gleam",
    "the client's pick and a delete, rename or play names a character by its number on the wire",
  ),
  #(
    "src/genesis_prime/game/world_entry.gleam",
    "the client's play request names the character by its number on the wire",
  ),
  #(
    "dev/genesis_prime/load_walk.gleam",
    "a load run's character has a number it picked itself",
  ),
  #(
    "dev/genesis_prime/load_fight.gleam",
    "a load run's character has a number it picked itself",
  ),
]

/// The lines of the file that make a character id.
fn makes(file file: SourceFile) -> List(Int) {
  syntax.references_to(module: syntax.parse(file), from: [store_module], named: [
    "character_id",
  ])
  |> list.map(fn(reference) {
    syntax.line_of(
      text: file.text,
      byte_offset: syntax.location_of(reference).start,
    )
  })
  |> list.sort(int.compare)
}

pub fn a_character_id_is_made_only_where_the_list_allows_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let planted_file =
    planted.file(path: "src/genesis_prime/game/movement.gleam", lines: [
      "import genesis_prime/store",
      "import genesis_prime/store as account_store",
      "import genesis_prime/store.{character_id as make_id}",
      "",
      "fn qualified() {",
      "  store.character_id(1)",
      "}",
      "",
      "fn aliased() {",
      "  account_store.character_id(2)",
      "}",
      "",
      "fn unqualified() {",
      "  make_id(3)",
      "}",
      "",
      "fn reading(id) {",
      "  store.character_id_number(id)",
      "}",
    ])
  assert makes(file: planted_file) == [6, 10, 14]
    as "a call through the module, through its alias and through an unqualified import is found, and a read is not"
  assert list.flat_map(
      list.append(source.files(under: "src"), source.files(under: "dev")),
      fn(file) {
        case list.key_find(makers, file.path) {
          Ok(_) -> []
          Error(Nil) ->
            list.map(makes(file:), fn(line) {
              file.path <> ":" <> int.to_string(line)
            })
        }
      },
    )
    == []
    as "a character id is made only in the files the list names"
}
