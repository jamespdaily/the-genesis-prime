//// No rule builds a register or unregister effect: a unit is a process the map starts, and no
//// group of the connections' registry stands for it, so no type of the server has a variant that
//// joins an address to a connection or removes one (`Register`, `Unregister`).

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/list

/// The variant names no type declares.
const variant_names = ["Register", "Unregister"]

const rule_name =
  "a register or unregister effect: a unit is a process, no group of the registry holds it"

/// Each variant a type of the file declares under one of the names.
pub fn breaches(file file: SourceFile) -> List(Breach) {
  let module = syntax.parse(file)
  list.reverse(module.custom_types)
  |> list.flat_map(fn(definition) {
    list.filter_map(definition.definition.variants, fn(variant) {
      case list.contains(variant_names, variant.name) {
        True -> Ok(breach(file, definition.definition.location))
        False -> Error(Nil)
      }
    })
  })
}

fn breach(file: SourceFile, location: glance.Span) -> Breach {
  Breach(
    path: file.path,
    line: syntax.line_of(text: file.text, byte_offset: location.start),
    rule: rule_name,
  )
}
