//// The worn-item rule: a store statement that takes an item out of its place keeps its wear.
////
//// A worn item's lost durability is held by the character's process and reaches its row with the
//// next place save, so the row of a worn item can be behind. A statement that copies or moves
//// that row would make an item with less wear than the character holds.
//// ```
//// platform/store/sql/<name>.sql
////   takes an item (deletes its row, or sets its location, bag_index or character_id)?
////     no ─► passes
////     yes ─► names its place, the inventory or the realm bank, where nothing wears ─► passes
////            sets durability_lost ──────────────────────────────────────────────────► passes
////            is in `exits`, with the reason no wear is lost ────────────────────────► passes
////            else ──────────────────────────────────────────────────────────────────► breach
//// a name in `exits` whose statement needs no reason, or is gone ────────────────────► breach
//// ```
////
//// - The rule reads words, not SQL: a `location = 1` or `= 10` anywhere in the file counts as the
////   place of the item it takes, and it does not see an `insert` whose conflict clause moves a row.
//// - What each statement does with the wear is tested on the database
////   (test/platform/store/item_durability_store_test).

import code_rule/source.{type Breach, type SourceFile, Breach}
import gleam/list
import gleam/string

/// The folder of the store's statements.
pub const folder = "src/genesis_prime/platform/store/sql"

/// The statements that take an item from any place without its wear, each with the reason no
/// wear is lost.
pub const exits = [
  #("craft_item", "a craft uses its materials up"),
  #("delete_character_item", "the player destroys the item"),
  #("delete_expired_character_items", "an item whose time ran out is gone"),
  #("merge_character_items", "the stack becomes a count of another stack"),
  #("move_to_satchel", "the material becomes a count of the satchel"),
  #("open_bag", "opening the bag uses it up"),
  #(
    "sell_to_vendor",
    "the buyback entry takes the wear the character holds, not the row's",
  ),
  #("take_market_goods", "the goods become a count of a commodity order"),
]

/// The columns that say where an item is and whose it is.
const place_columns = ["location", "bag_index", "character_id"]

/// The places a statement may name instead of the wear: the inventory (1) and the realm bank
/// (10).
const places_without_wear = ["1", "10"]

/// A breach for each statement that takes an item and neither names its place, nor sets its wear,
/// nor is one of `exits`, and for each of `exits` that is not such a statement.
pub fn breaches(
  files files: List(SourceFile),
  exits exits: List(#(String, String)),
) -> List(Breach) {
  let losing =
    list.filter(files, fn(file) { loses_wear(words: words(sql: file.text)) })
  let unnamed =
    losing
    |> list.filter(fn(file) {
      !list.any(exits, fn(exit) { path(name: exit.0) == file.path })
    })
    |> list.map(fn(file) {
      Breach(
        path: file.path,
        line: 1,
        rule: "takes an item that may be worn without its wear: write the wear the character holds "
          <> "(as move_character_items.sql does), name the inventory as its place, or add it to "
          <> "`exits` of test/code_rule/worn_item_exit.gleam with the reason no wear is lost",
      )
    })
  let stale =
    exits
    |> list.map(fn(exit) { path(name: exit.0) })
    |> list.filter(fn(path) {
      !list.any(losing, fn(file) { file.path == path })
    })
    |> list.map(fn(path) {
      Breach(
        path:,
        line: 1,
        rule: "is in `exits` of test/code_rule/worn_item_exit.gleam and takes no item without its wear: remove it there",
      )
    })
  list.append(unnamed, stale)
}

fn path(name name: String) -> String {
  folder <> "/" <> name <> ".sql"
}

fn loses_wear(words words: List(String)) -> Bool {
  let sets = item_sets(words:, found: [])
  let takes =
    deletes_item(words:)
    || list.any(sets, fn(set) { list.any(place_columns, list.contains(set, _)) })
  let keeps =
    names_place(words:) || list.any(sets, list.contains(_, "durability_lost"))
  takes && !keeps
}

fn deletes_item(words words: List(String)) -> Bool {
  case words {
    [] -> False
    ["delete", "from", "character_item", ..]
    | ["delete", "from", "only", "character_item", ..] -> True
    [_, ..rest] -> deletes_item(words: rest)
  }
}

/// Whether a condition of the statement holds an item to a place where nothing wears.
fn names_place(words words: List(String)) -> Bool {
  case words {
    [] -> False
    [column, "=", place, ..rest] ->
      {
        { column == "location" || string.ends_with(column, ".location") }
        && list.contains(places_without_wear, place)
      }
      || names_place(words: ["=", place, ..rest])
    [_, ..rest] -> names_place(words: rest)
  }
}

/// The words of the `set` clause of each update of character_item.
fn item_sets(
  words words: List(String),
  found found: List(List(String)),
) -> List(List(String)) {
  case words {
    [] -> found
    ["update", "character_item", ..rest]
    | ["update", "only", "character_item", ..rest] -> {
      let clause =
        rest
        |> list.drop_while(fn(word) { word != "set" })
        |> set_clause(depth: 0, clause: [])
      item_sets(words: rest, found: [clause, ..found])
    }
    [_, ..rest] -> item_sets(words: rest, found:)
  }
}

/// The words up to the end of the clause: a `from`, `where` or `returning` outside any bracket, or
/// the bracket that closes the update.
fn set_clause(
  words words: List(String),
  depth depth: Int,
  clause clause: List(String),
) -> List(String) {
  case words, depth {
    [], _
    | [")", ..], 0
    | ["from", ..], 0
    | ["where", ..], 0
    | ["returning", ..], 0
    -> clause
    ["(", ..rest], _ -> set_clause(words: rest, depth: depth + 1, clause:)
    [")", ..rest], _ -> set_clause(words: rest, depth: depth - 1, clause:)
    [word, ..rest], _ ->
      set_clause(words: rest, depth:, clause: [word, ..clause])
  }
}

/// The statement's words in lower case, without its comments, each bracket, comma, semicolon and
/// equals sign a word of its own.
fn words(sql sql: String) -> List(String) {
  sql
  |> string.lowercase
  |> string.split("\n")
  |> list.map(fn(line) {
    case string.split_once(line, "--") {
      Ok(#(code, _)) -> code
      Error(Nil) -> line
    }
  })
  |> string.join(" ")
  |> list.fold(["(", ")", ",", ";", "="], _, fn(text, mark) {
    string.replace(text, mark, " " <> mark <> " ")
  })
  |> string.replace("\t", " ")
  |> string.split(" ")
  |> list.filter(fn(word) { word != "" })
}
