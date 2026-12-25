//// The module-name rule: no module is named `rules`, `types` or `utils`. Such a name says only the
//// kind of what the module holds, and in this project `rule` already means a pure function. A
//// module is a tracked `.gleam` or `.erl` file; only a name that is exactly one of the three is a
//// breach, so `spell4_spell_types` (named for the client's table) and a folder named `rules` stay.

import code_rule/source.{type Breach, Breach}
import filepath
import gleam/list
import gleam/result

const kind_words = ["rules", "types", "utils"]

const module_extensions = ["gleam", "erl"]

/// The tracked `.gleam` and `.erl` files whose name is `rules`, `types` or `utils`, one breach
/// each on line 1.
pub fn breaches(tracked_paths: List(String)) -> List(Breach) {
  list.filter_map(tracked_paths, fn(path) {
    case is_module(path) && list.contains(kind_words, module_name(path)) {
      True ->
        Ok(Breach(
          path:,
          line: 1,
          rule: "is a module named " <> module_name(path),
        ))
      False -> Error(Nil)
    }
  })
}

fn is_module(path: String) -> Bool {
  result.map(filepath.extension(path), list.contains(module_extensions, _))
  |> result.unwrap(False)
}

/// The name of the module a `.gleam` or `.erl` file holds, without its folders.
pub fn module_name(path: String) -> String {
  filepath.base_name(path) |> filepath.strip_extension
}
