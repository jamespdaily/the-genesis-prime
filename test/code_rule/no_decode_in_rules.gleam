//// The no-decode rule: the rule module of an owner whose switch is on decodes
//// no client message and names no decode error. The bytes become typed values in
//// the link's intent module (`genesis_prime/game/intent/link`), and the rule
//// takes those. A breach is a call or a reference of a `decode` of a message
//// module, a mention of `DecodeError` or of `describe_decode`, in code and not in
//// a comment. The encoding of the frames the rule sends stays.

import code_rule/source.{type Breach, type SourceFile}
import genesis_prime/game/routing.{type Owner}

/// The owners whose rule modules are checked: a part of the split of the
/// connection's rule adds its owner when its modules decode no more.
pub const enforced: List(Owner) = [routing.Link]

/// The paths of the rule modules of an owner, which the rule reads: the
/// features' rules and the connection's glue that carries them.
pub fn modules(owner owner: Owner) -> List(String) {
  todo as "stub"
}

/// A breach for each place the file decodes a client message or names a decode
/// error, when the owner is among the `enforced`, at its line.
pub fn breaches(
  file file: SourceFile,
  owner owner: Owner,
  enforced enforced: List(Owner),
) -> List(Breach) {
  todo as "stub"
}
