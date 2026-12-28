//// The gap rule: what a module states as a gap reaches the coverage measure.
////
//// ```
//// EntryType  ──► every `gaps` of the files is a `pub fn gaps() -> List(gap.Entry)`
//// TestTag    ──► every test that reads a gap registry is tagged `gaps`
//// ```
////
//// - `EntryType`: the registry (`dev/tools/coverage/gaps.gleam`) finds every module that
////   declares `pub fn gaps()` and calls it, so no compiler checks what it gives back. A
////   declaration is read by the registry's own reader (`gaps.declaration`). Its return
////   annotation is `List` of `Entry` from `genesis_prime/data/gap`, by whatever name the
////   module imports it; a missing annotation is a breach, since it states no type. So is a
////   `gaps` the reader does not find: a private one, one with parameters, a constant.
//// - `TestTag`: `./check fast` runs the tests tagged `gaps`, so a test that reads a gap
////   registry carries the tag. A test reads one when it calls `<module>.gaps()` or
////   `gaps.registry()`, itself or through a function of its own file (followed to any depth).
////   A helper in another file is not followed, nor is the registry module imported under
////   another name than `gaps`, a `gaps` function imported unqualified, or one passed as a
////   value without a call; none occurs in `test/`.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}
import gleam/string
import tools/coverage/gaps

/// One row of the rule's table: what it reads the files for.
pub type Rule {
  /// A `gaps` that is no `pub fn gaps() -> List(gap.Entry)`.
  EntryType
  /// A test that reads a gap registry and carries no `gaps` tag.
  TestTag
}

/// The breaches of the files under one row of the table.
pub fn breaches(
  rule rule: Rule,
  files files: List(SourceFile),
) -> List(Breach) {
  case rule {
    EntryType -> list.flat_map(files, entry_type_breaches)
    TestTag -> list.flat_map(files, test_tag_breaches)
  }
}

/// The breach text of a `gaps` function the registry cannot print.
pub const entry_type_rule_name =
  "a `gaps` that is no `pub fn gaps() -> List(gap.Entry)`, so the registry does not print it"

/// Each function or constant of the file named `gaps` that the registry does not find or
/// that does not give the entries, at the line of its declaration.
fn entry_type_breaches(file: SourceFile) -> List(Breach) {
  let module = syntax.parse(file)
  let printed = case gaps.declaration(module) {
    Some(function) -> gives_entries(module:, annotation: function.return)
    None -> False
  }
  let functions =
    list.filter_map(module.functions, fn(definition) {
      let function = definition.definition
      case function.name == gaps.function_name && !printed {
        True -> Ok(function.location)
        False -> Error(Nil)
      }
    })
  let constants =
    list.filter_map(module.constants, fn(definition) {
      let constant = definition.definition
      case constant.name == gaps.function_name {
        True -> Ok(constant.location)
        False -> Error(Nil)
      }
    })
  list.map(list.append(functions, constants), fn(location) {
    Breach(
      path: file.path,
      line: syntax.line_of(file.text, location.start),
      rule: entry_type_rule_name,
    )
  })
}

/// Whether the annotation is a list of `genesis_prime/data/gap`'s `Entry`, by the
/// module's name for the module or for the type.
fn gives_entries(
  module module: glance.Module,
  annotation annotation: Option(glance.Type),
) -> Bool {
  case annotation {
    Some(glance.NamedType(
      name: "List",
      module: None,
      parameters: [
        glance.NamedType(name:, module: qualifier, parameters: [], ..),
      ],
      ..,
    )) ->
      list.any(module.imports, fn(definition) {
        let import_ = definition.definition
        import_.module == "genesis_prime/data/gap"
        && case qualifier {
          Some(through) ->
            name == "Entry" && syntax.import_name(import_) == Some(through)
          None ->
            list.any(import_.unqualified_types, fn(imported) {
              imported.name == "Entry"
              && option.unwrap(imported.alias, imported.name) == name
            })
        }
      })
    Some(_) | None -> False
  }
}

/// The variable of every call `variable.gaps()` in the module's functions: a call
/// of a function named `gaps` through a variable, with no arguments, as `pub fn gaps()`
/// takes none. A call with arguments, or through a field of a field, is another
/// function.
pub fn called_qualifiers(module: glance.Module) -> List(String) {
  list.filter_map(syntax.calls(module), fn(call) {
    case call {
      syntax.Call(
        called: syntax.CalledThroughVariable(variable:, label:),
        arguments: [],
        ..,
      )
        if label == gaps.function_name
      -> Ok(variable)
      syntax.Call(..) -> Error(Nil)
    }
  })
}

/// The tag `./check fast` runs.
const tag = "gaps"

/// The breach text of a test that reads a gap registry and is not tagged `gaps`.
pub const test_tag_rule_name =
  "a test that reads a gap registry and is not tagged `gaps`"

/// Each public test function of the file that reads a gap registry and carries no
/// `gaps` tag, at the line of its definition.
fn test_tag_breaches(file: SourceFile) -> List(Breach) {
  let module = syntax.parse(file)
  let readers = reader_names(module)
  module.functions
  |> list.sort(fn(first, second) {
    int.compare(
      first.definition.location.start,
      second.definition.location.start,
    )
  })
  |> list.filter(fn(definition) {
    let function = definition.definition
    is_test(function)
    && reads_gaps(module:, definition:, readers:)
    && !list.contains(list.flat_map(function.body, syntax.tags_of), tag)
  })
  |> list.map(fn(definition) {
    Breach(
      path: file.path,
      line: syntax.line_of(file.text, definition.definition.location.start),
      rule: test_tag_rule_name,
    )
  })
}

fn is_test(function: glance.Function) -> Bool {
  function.publicity == glance.Public
  && string.ends_with(function.name, "_test")
}

/// The names of the functions of the module that are not tests and read a gap
/// registry, directly or through another such function.
fn reader_names(module: glance.Module) -> Set(String) {
  let helpers =
    list.filter(module.functions, fn(definition) {
      !is_test(definition.definition)
    })
  grow(module:, helpers:, found: set.new())
}

fn grow(
  module module: glance.Module,
  helpers helpers: List(glance.Definition(glance.Function)),
  found found: Set(String),
) -> Set(String) {
  let next =
    helpers
    |> list.filter(fn(definition) {
      reads_gaps(module:, definition:, readers: found)
    })
    |> list.map(fn(definition) { definition.definition.name })
    |> set.from_list
  case set.size(next) == set.size(found) {
    True -> found
    False -> grow(module:, helpers:, found: next)
  }
}

/// Whether the function calls a gap registry or a function in `readers`. A registry is
/// read by a call of a module's `gaps()` (see `called_qualifiers`) or of
/// `gaps.registry()`, both with no arguments.
fn reads_gaps(
  module module: glance.Module,
  definition definition: glance.Definition(glance.Function),
  readers readers: Set(String),
) -> Bool {
  let function_module = glance.Module(..module, functions: [definition])
  called_qualifiers(function_module) != []
  || list.any(syntax.calls(function_module), fn(call) {
    case call {
      syntax.Call(
        called: syntax.CalledThroughVariable(
          variable: "gaps",
          label: "registry",
        ),
        arguments: [],
        ..,
      ) -> True
      syntax.Call(called: syntax.CalledByName(name:), ..) ->
        set.contains(readers, name)
      syntax.Call(..) -> False
    }
  })
}
