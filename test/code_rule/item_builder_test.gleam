//// The one-builder rule for the held item and its stored words in `test` and `dev`. A
//// `store.HeldItem` or `store.ItemWords` written in full has to be edited when its record gains a
//// field; one written over `item_builder.held_item()` or `store.plain_words` does not. So a call
//// of either constructor with no `..` is reported, unless the list below states its file and why.
//// The list is exact: a file on it that no longer writes one fails as well. A pattern is not a
//// call, and the client's `data/message/held_item.HeldItem` is another record.

import code_rule/list_file
import code_rule/planted
import code_rule/repository
import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/string
import tools/owned_test
import unitest

/// A file that writes one of the two records in full, and why.
const full_writers = [
  #("test/support/item_builder.gleam", "the builder"),
  #(
    "test/platform/store/account_store_test.gleam",
    "save and load: each record it saves or reads back names every field",
  ),
  #(
    "test/platform/store/mail_goods_store_test.gleam",
    "save and load: the item read back from its row is named field by field",
  ),
  #(
    "test/support/mail_store_support.gleam",
    "save and load: the record of the row its insert writes",
  ),
]

/// Each call in the file of the store's `HeldItem` or `ItemWords` constructor, in a function or
/// in a constant. A call with `..` is a record update and no call.
fn breaches(file: SourceFile) -> List(Breach) {
  let module = with_constants_walked(syntax.parse(file))
  let constructors =
    syntax.references_to(
      module:,
      from: ["genesis_prime/platform/store/store"],
      named: ["HeldItem", "ItemWords"],
    )
    |> list.map(syntax.location_of)
  let starts =
    syntax.calls(module)
    |> list.filter(fn(call) { list.contains(constructors, call.function) })
    |> list.map(fn(call) { call.function.start })
    |> list.sort(int.compare)
  syntax.lines_of(text: file.text, byte_offsets: starts)
  |> list.map(fn(line) {
    Breach(
      path: file.path,
      line:,
      rule: "a held item or its words written in full",
    )
  })
}

/// The module with each constant's value as the body of a function too, because the walk of
/// `syntax` reads functions only.
fn with_constants_walked(module: glance.Module) -> glance.Module {
  let walked =
    list.map(module.constants, fn(constant) {
      let glance.Definition(attributes:, definition:) = constant
      glance.Definition(
        attributes:,
        definition: glance.Function(
          location: definition.location,
          name: definition.name,
          publicity: definition.publicity,
          parameters: [],
          return: None,
          body: [glance.Expression(definition.value)],
        ),
      )
    })
  glance.Module(..module, functions: list.append(module.functions, walked))
}

pub fn no_test_writes_a_held_item_or_its_words_in_full_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("code_rule")
  let found =
    repository.sources(under: ["test", "dev"])
    // A file that calls either constructor names it, at the call or in its import.
    |> list.filter(fn(file) {
      string.contains(file.text, "HeldItem")
      || string.contains(file.text, "ItemWords")
    })
    |> list.flat_map(breaches)
  assert list_file.against_found(
      found:,
      rows: full_writers,
      matches: fn(row, breach) { row.0 == breach.path },
      unlisted: fn(breach) { breach },
      gone: fn(row) {
        Breach(
          path: row.0,
          line: 1,
          rule: "listed, but writes neither record in full",
        )
      },
    )
    == []
    as "write `..item_builder.held_item()` or `..store.plain_words` and name the fields the test is about, or add the file to the list with its reason; a listed file that writes neither record in full leaves the list"
}

pub fn a_planted_full_item_is_reported_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("code_rule")
  let file =
    planted.file(path: "test/planted_item_test.gleam", lines: [
      "import genesis_prime/platform/store/store.{ItemWords as Words} as kept",
      "const chest = kept.HeldItem(1, Item2Id(1), 1, 0, 1, kept.plain_words)",
      "fn words() {",
      "  Words(",
      "    random_stats: 0,",
      "    charges: 0,",
      "    item_flags: 0,",
      "    expires_at_unix_ms: None,",
      "    refund: None,",
      "  )",
      "}",
      "fn spread(item) {",
      "  kept.HeldItem(..item, stack_count: 2)",
      "}",
      "fn matched(item) {",
      "  case item {",
      "    kept.HeldItem(stack_count: 1, ..) -> True",
      "    _ -> False",
      "  }",
      "}",
    ])
  assert planted.lines(breaches(file)) == [2, 4]
    as "a full item in a constant and full words over several lines are reported; a spread and a pattern are not"
  let message =
    planted.file(path: "test/planted_message_test.gleam", lines: [
      "import genesis_prime/data/message/held_item.{HeldItem}",
      "fn sent(item) {",
      "  HeldItem(item:, reason: 0)",
      "}",
    ])
  assert breaches(message) == [] as "the client's message is another record"
}
