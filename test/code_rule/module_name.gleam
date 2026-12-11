//// The module-name rule: no module is named `rules`, `types` or `utils`.

import code_rule/source.{type Breach}

/// The tracked `.gleam` and `.erl` files whose name is `rules`, `types` or `utils`, one breach
/// each on line 1.
pub fn breaches(tracked_paths: List(String)) -> List(Breach) {
  let _ = tracked_paths
  panic as "the module-name rule is not written yet"
}
