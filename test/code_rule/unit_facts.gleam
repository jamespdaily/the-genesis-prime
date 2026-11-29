//// The unit-facts rule: a feature of the character whose `take` takes the
//// picture, the life or the place of the unit has a row in the routing table
//// that is taken after the unit and names that fact in its `reads`
//// (`genesis_prime/game/routing`). A fact of the unit that no row names is one
//// the connection would not hand the rule, so the rule would be given it from
//// nowhere.

import code_rule/source.{type Breach, type SourceFile}
import genesis_prime/game/routing

/// A breach for each `take` of the file (a public function named `take` or
/// starting with `take_`) with a parameter labelled `picture`, `life` or
/// `place` whose fact no row of `rows` names, at the function's line. `rows` are
/// the owner and the `reads` of each routing row the feature's messages have. A
/// feature none of whose rows is the character's reads the unit's own state or
/// the link's, which is no breach.
pub fn breaches(
  file file: SourceFile,
  rows rows: List(#(routing.Owner, List(routing.Fact))),
) -> List(Breach) {
  todo as "stub"
}
