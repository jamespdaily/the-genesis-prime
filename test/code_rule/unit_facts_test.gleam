//// The unit-facts rule (`code_rule/unit_facts`): the planted cases show what a
//// breach is, and the feature modules of the character are read against the
//// routing table. The table is the source of the rows; the signatures are the
//// source of the facts a rule takes.

import code_rule/planted
import code_rule/source.{SourceFile}
import code_rule/unit_facts
import genesis_prime/game/routing.{
  CharacterAfterUnit, LifeFact, Link, PictureFact, PlaceFact, Unit,
}
import gleam/int
import gleam/list
import gleam/result
import owned_test
import unitest

const path = "src/genesis_prime/game/planted.gleam"

pub fn a_feature_whose_rule_takes_a_picture_a_life_or_a_place_has_a_unit_first_row_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  list.each(
    [
      #(
        [
          "pub fn take(body body: BitArray, life life: Life) -> Int {",
          "  1",
          "}",
        ],
        [#(routing.Character, [])],
        [#(1, "take reads the life, and no row taken after the unit names it")],
        "a take with a life and a row that reads nothing is found",
      ),
      #(
        [
          "pub fn take(body body: BitArray, life life: Life) -> Int {",
          "  1",
          "}",
        ],
        [#(CharacterAfterUnit, [LifeFact])],
        [],
        "a take with a life and a row after the unit that reads it passes",
      ),
      #(
        [
          "pub fn take(",
          "  picture picture: Picture,",
          "  place place: Place,",
          ") -> Int {",
          "  1",
          "}",
        ],
        [#(CharacterAfterUnit, [PictureFact])],
        [#(1, "take reads the place, and no row taken after the unit names it")],
        "a fact that no row names is found though another is named",
      ),
      #(
        ["pub fn take(facts facts: Facts) -> Int {", "  facts.life", "}"],
        [#(CharacterAfterUnit, [PictureFact])],
        [
          #(
            1,
            "take reads the life of the facts, and no row taken after the unit names it",
          ),
        ],
        "a take that reads the life of the facts, and a row that names only the picture, is found (review of 7a0: the label `facts` named the picture only)",
      ),
      #(
        ["pub fn take(facts facts: Facts) -> Int {", "  facts.place", "}"],
        [#(CharacterAfterUnit, [PictureFact, PlaceFact])],
        [],
        "a take that reads the place of the facts and a row that names it passes",
      ),
      #(
        ["pub fn take(facts facts: Facts) -> Int {", "  1", "}"],
        [#(routing.Character, [LifeFact])],
        [#(1, "take reads the facts, and no row taken after the unit names it")],
        "a take of the facts of the units and a row that reads only the life is found",
      ),
      #(
        ["pub fn take(facts facts: Facts) -> Int {", "  1", "}"],
        [#(CharacterAfterUnit, [PictureFact])],
        [],
        "a take of the facts of the units and a row after the unit that reads the picture passes",
      ),
      #(
        ["pub fn take_back(picture picture: Picture) -> Int {", "  1", "}"],
        [#(CharacterAfterUnit, [LifeFact])],
        [
          #(
            1,
            "take_back reads the picture, and no row taken after the unit names it",
          ),
        ],
        "a take_ function is a take",
      ),
      #(
        [
          "pub fn take(life life: Life) -> Int {",
          "  1",
          "}",
          "",
          "pub fn other(life life: Life) -> Int {",
          "  1",
          "}",
          "",
          "fn take_inner(life life: Life) -> Int {",
          "  1",
          "}",
        ],
        [#(Unit, [])],
        [],
        "a feature none of whose rows is the character's reads the unit's own state",
      ),
      #(
        [
          "pub fn take(life life: Life) -> Int {",
          "  1",
          "}",
          "",
          "pub fn other(life life: Life) -> Int {",
          "  1",
          "}",
        ],
        [#(Link, []), #(CharacterAfterUnit, [])],
        [#(1, "take reads the life, and no row taken after the unit names it")],
        "only a take is read, and a row of the link beside the character's exempts nothing",
      ),
    ],
    fn(row) {
      let #(lines, rows, expected, reason) = row
      let found =
        unit_facts.breaches(file: planted.file(path, lines), rows:)
        |> list.map(fn(breach) { #(breach.line, breach.rule) })
      assert found == expected as reason
    },
  )
}

/// The feature modules that decide a message of the unit or the character, and the
/// ids of the messages each takes (`genesis_prime/game/routing`'s rows).
const features = [
  #("movement", [0x0637, 0x063A, 0x00D5, 0x063B, 0x00F2, 0x00FB, 0x00FC, 0x0635]),
  #("camp", [0x00BF, 0x00C0]),
  #("cast", [0x009A, 0x04DB, 0x0801, 0x0805, 0x0097, 0x009D, 0x00B3, 0x0943]),
  #("player_life", [0x015A]),
  #("dash", [0x015C, 0x00DE]),
  #("innate_choice", [0x016F]),
  #("chat", [0x01C3, 0x01D4]),
  #("level_up", [0x07A5]),
  #("quest", [0x035B, 0x0365, 0x035A, 0x0360, 0x0364, 0x035E]),
  #("quest_turn_in", [0x035D]),
  #("interaction", [0x07EA, 0x0356]),
  #("inventory", [0x0182, 0x017D, 0x0149]),
  #("vendor_purchase", [0x00BE, 0x00BB]),
  #("vendor_sale", [0x0166, 0x0167]),
  #("limited_action_set", [0x00B1]),
]

pub fn the_features_of_the_unit_and_the_character_take_the_unit_facts_their_rows_name_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let rows_of = fn(ids: List(Int)) {
    list.map(ids, fn(message_id) {
      let routed = placed(message_id:)
      #(routed.owner, routed.reads)
    })
  }
  list.each(features, fn(feature) {
    let #(name, ids) = feature
    let file_path = "src/genesis_prime/game/" <> name <> ".gleam"
    let file = SourceFile(path: file_path, text: source.read(file_path))
    let breaches = unit_facts.breaches(file:, rows: rows_of(ids))
    assert breaches == []
      as {
        name
        <> " takes a unit fact its rows do not name: "
        <> int.to_string(list.length(breaches))
      }
  })
  // The modules cover the table's rows that are not the link's.
  let listed =
    list.flat_map(features, fn(feature) { feature.1 }) |> list.sort(int.compare)
  let owned_by_the_rest =
    [routing.OnItsOwn, routing.InsideWorldMessage]
    |> list.flat_map(fn(arrival) {
      list.filter(routing.message_ids(arrival:), fn(message_id) {
        result.map(routing.placed(arrival:, message_id:), fn(routed) {
          routed.owner != Link
        })
        == Ok(True)
      })
    })
    |> list.sort(int.compare)
  assert listed == owned_by_the_rest
    as "the feature modules take every message of the unit and the character, and only those"
}

fn placed(message_id message_id: Int) -> routing.Routed {
  let assert Ok(routed) =
    routing.placed(arrival: routing.InsideWorldMessage, message_id:)
    as "a message inside 0x038C has a row"
  routed
}
