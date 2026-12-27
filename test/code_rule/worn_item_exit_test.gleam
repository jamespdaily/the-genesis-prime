//// The worn-item rule. A worn item's row can be behind the wear its character holds, so a store
//// statement that takes an item from its place writes the wear, names a place where nothing
//// wears, or is one of the rule's exits. The planted statements are made up here; the last test
//// runs the rule over the store's own.

import code_rule/planted
import code_rule/rule_report
import code_rule/source.{SourceFile}
import code_rule/worn_item_exit
import gleam/list
import gleam/string
import simplifile
import tools/owned_test
import unitest

fn statement(lines lines: List(String)) -> List(source.SourceFile) {
  [planted.file(path: worn_item_exit.folder <> "/planted.sql", lines:)]
}

pub fn a_statement_that_takes_an_item_without_its_wear_is_a_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let taking = [
    #("a copy of the row to another table", [
      "with gone as (",
      "  delete from character_item as held",
      "  where held.item_guid = $1",
      "  returning held.item_guid, held.durability_lost",
      ")",
      "insert into guild_bank_item select * from gone;",
    ]),
    #("a delete with no alias, in capitals", [
      "DELETE FROM character_item WHERE item_guid = $1;",
    ]),
    #("a move to another place", [
      "update character_item as held",
      "set location = $2, bag_index = $3",
      "where held.item_guid = $1;",
    ]),
    #("a move written as a row", [
      "update character_item",
      "set (location, bag_index) = ($2, $3) where item_guid = $1;",
    ]),
    #("a gift to another character", [
      "update character_item set character_id = $2 where item_guid = $1;",
    ]),
    #("the wear and the place named in a comment alone", [
      "-- durability_lost = $4, location = 1",
      "update character_item set bag_index = $2 where item_guid = $1;",
    ]),
    #("the wear read and not written", [
      "update character_item set location = $2 where durability_lost = 0;",
    ]),
    #("the worn place named", [
      "delete from character_item where item_guid = $1 and location = 0;",
    ]),
  ]
  list.each(taking, fn(row) {
    let #(what, lines) = row
    assert planted.lines(
        worn_item_exit.breaches(files: statement(lines:), exits: []),
      )
      == [1]
      as what
  })
}

pub fn a_statement_that_keeps_the_wear_or_takes_no_item_is_no_breach_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let keeping = [
    #("a move that writes the wear", [
      "update character_item as held",
      "set location = $2, durability_lost = $3",
      "where held.item_guid = $1;",
    ]),
    #("an item of the inventory", [
      "delete from character_item as held",
      "where held.item_guid = $1 and held.location = 1;",
    ]),
    #("an item of the realm bank", [
      "delete from character_item where character_id = $1 and location=10;",
    ]),
    #("a change of the count, with the place in its condition", [
      "update character_item as held set stack_count = $2",
      "where held.location = $3 and held.character_id = $1;",
    ]),
    #("another table whose name starts the same", [
      "delete from character_item_lock where character_id = $1;",
    ]),
  ]
  list.each(keeping, fn(row) {
    let #(what, lines) = row
    assert worn_item_exit.breaches(files: statement(lines:), exits: []) == []
      as what
  })
}

pub fn an_exit_passes_its_statement_and_is_a_breach_once_it_is_not_needed_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let exits = [#("planted", "the item ends here")]
  let ends =
    statement(lines: ["delete from character_item where item_guid = $1;"])
  assert worn_item_exit.breaches(files: ends, exits:) == []
    as "a named exit is no breach"
  let harmless = statement(lines: ["select 1;"])
  assert planted.lines(worn_item_exit.breaches(files: harmless, exits:)) == [1]
    as "an exit whose statement takes no item is stale"
  assert planted.lines(worn_item_exit.breaches(files: [], exits:)) == [1]
    as "an exit whose statement is gone is stale"
}

pub fn every_store_statement_keeps_the_wear_of_the_item_it_takes_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("code_rule")
  let assert Ok(names) = simplifile.read_directory(worn_item_exit.folder)
    as "the store's statements are listed"
  let files =
    names
    |> list.filter(string.ends_with(_, ".sql"))
    |> list.sort(string.compare)
    |> list.map(fn(name) {
      let path = worn_item_exit.folder <> "/" <> name
      SourceFile(path:, text: source.read(path))
    })
  rule_report.check_breaches(
    rule: "worn_item_exit",
    breaches: worn_item_exit.breaches(files:, exits: worn_item_exit.exits),
  )
}
