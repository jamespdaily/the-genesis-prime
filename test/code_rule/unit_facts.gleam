//// The unit-facts rule: a feature of the character whose `take` takes the
//// picture or the facts of the units, the life or the place of the unit has a row in the routing table
//// that is taken after the unit and names that fact in its `reads`
//// (`genesis_prime/game/routing`). A fact of the unit that no row names is one
//// the connection would not hand the rule, so the rule would be given it from
//// nowhere.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import genesis_prime/game/routing.{
  type Fact, type Owner, CharacterAfterUnit, LifeFact, PictureFact, PlaceFact,
}
import glance
import gleam/list
import gleam/option.{Some}
import gleam/string

/// A breach for each `take` of the file (a public function named `take` or
/// starting with `take_`) with a parameter labelled `picture`, `facts`, `life` or
/// `place` whose fact no row of `rows` names, at the function's line. `rows` are
/// the owner and the `reads` of each routing row the feature's messages have. A
/// feature none of whose rows is the character's reads the unit's own state or
/// the link's, which is no breach.
pub fn breaches(
  file file: SourceFile,
  rows rows: List(#(Owner, List(Fact))),
) -> List(Breach) {
  case list.any(rows, fn(row) { is_the_characters(row.0) }) {
    False -> []
    True -> {
      let named =
        rows
        |> list.filter(fn(row) { row.0 == CharacterAfterUnit })
        |> list.flat_map(fn(row) { row.1 })
      syntax.parse(file).functions
      |> list.filter(fn(definition) {
        let function = definition.definition
        function.publicity == glance.Public && is_a_take(function.name)
      })
      |> list.flat_map(fn(definition) {
        let function = definition.definition
        facts_taken(function)
        |> list.filter(fn(fact) { !list.contains(named, fact.0) })
        |> list.map(fn(fact) {
          Breach(
            path: file.path,
            line: syntax.line_of(
              text: file.text,
              byte_offset: function.location.start,
            ),
            rule: function.name
              <> " reads the "
              <> fact.1
              <> ", and no row taken after the unit names it",
          )
        })
      })
    }
  }
}

fn is_the_characters(owner: Owner) -> Bool {
  case owner {
    routing.Character | CharacterAfterUnit -> True
    routing.Link | routing.Unit -> False
  }
}

fn is_a_take(name: String) -> Bool {
  name == "take" || string.starts_with(name, "take_")
}

/// The facts a function's parameters are labelled for, each with its name.
fn facts_taken(function: glance.Function) -> List(#(Fact, String)) {
  list.filter_map(function.parameters, fn(parameter) {
    case parameter.label {
      Some("picture") -> Ok(#(PictureFact, "picture"))
      Some("facts") -> Ok(#(PictureFact, "facts"))
      Some("life") -> Ok(#(LifeFact, "life"))
      Some("place") -> Ok(#(PlaceFact, "place"))
      _ -> Error(Nil)
    }
  })
}
