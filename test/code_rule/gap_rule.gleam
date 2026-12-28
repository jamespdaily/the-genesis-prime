//// The gap rule: what a module states as a gap reaches the coverage measure.
////
//// ```
//// Registry(registry) ──► every `pub fn gaps()` of the files is called by the registry
//// TestTag            ──► every test that reads a gap registry is tagged `gaps`
//// ```
////
//// - `Registry`: a module in `src` that declares `pub fn gaps() -> List(gap.Entry)` is
////   listed in the registry (`dev/tools/coverage/gaps.gleam`): the registry imports
////   it and calls `<alias>.gaps()`. An import alone is a breach, since the entries would
////   never be printed.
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
import gleam/option.{None, Some}
import gleam/set.{type Set}
import gleam/string

/// One row of the rule's table: what it reads the files for.
pub type Rule {
  /// A module that declares `gaps()` the registry file does not call.
  Registry(registry: SourceFile)
  /// A test that reads a gap registry and carries no `gaps` tag.
  TestTag
  /// A `pub fn gaps()` that does not give `List(gap.Entry)`.
  EntryType
}

/// The breaches of the files under one row of the table.
pub fn breaches(
  rule rule: Rule,
  files files: List(SourceFile),
) -> List(Breach) {
  case rule {
    Registry(registry:) -> registry_breaches(files:, registry:)
    TestTag -> list.flat_map(files, test_tag_breaches)
    EntryType -> []
  }
}

/// The breach text of a module with gaps the registry does not call.
pub const registry_rule_name = "a module with gaps the registry does not call"

/// The breach text of a `gaps` function the registry cannot print.
pub const entry_type_rule_name =
  "a `gaps` function that does not give `List(gap.Entry)`"

/// The name of the function a module lists its gaps in.
const function_name = "gaps"

/// Each file that declares `pub fn gaps()` with no parameters and that the registry does
/// not call as `<alias>.gaps()`, at the line of the declaration. A module the registry
/// imports as `as _` is named no way, so it is not called.
fn registry_breaches(
  files files: List(SourceFile),
  registry registry: SourceFile,
) -> List(Breach) {
  let registry_module = syntax.parse(registry)
  let called = called_modules(registry_module)
  list.flat_map(files, fn(file) {
    case declaration(file) {
      None -> []
      Some(offset) ->
        case list.contains(called, syntax.module_name(file.path)) {
          True -> []
          False -> [
            Breach(
              path: file.path,
              line: syntax.line_of(file.text, offset),
              rule: registry_rule_name,
            ),
          ]
        }
    }
  })
}

/// The start of the file's `pub fn gaps()`, when it declares one.
fn declaration(file: SourceFile) -> option.Option(Int) {
  let module = syntax.parse(file)
  let found =
    list.find(module.functions, fn(definition) {
      let function = definition.definition
      function.name == function_name
      && function.publicity == glance.Public
      && function.parameters == []
    })
  case found {
    Ok(definition) -> Some(definition.definition.location.start)
    Error(Nil) -> None
  }
}

/// The modules the registry calls `gaps()` of, by their full names: an import whose name
/// in the registry (its alias, or the last segment of its path) is the qualifier of a
/// call of `gaps` with no arguments.
fn called_modules(registry: glance.Module) -> List(String) {
  let qualifiers = called_qualifiers(registry)
  list.filter_map(registry.imports, fn(definition) {
    case syntax.import_name(definition.definition) {
      Some(name) ->
        case list.contains(qualifiers, name) {
          True -> Ok(definition.definition.module)
          False -> Error(Nil)
        }
      None -> Error(Nil)
    }
  })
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
        if label == function_name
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
