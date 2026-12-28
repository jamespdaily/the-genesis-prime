//// The client's rows as text files, which let a test of the server's logic run
//// on the client's own rows where no client is installed. The files hold the rows
//// the roots name and every row they reach, of the server's tables and of the
//// content load's own tables (`server_table.content_entries`).
////
//// **A step's new rows go in a topic file of its own**,
//// `test/fixture/client_topics/<topic>.tsv`. Write its roots, then run
////
////     gleam run -m tools/fixture_rows -- <topic>
////
//// which fills the file with the rows those roots need. A new file starts as
//// (the four fields are separated by tabs):
////
////     [roots]
////     table    id    name    used_by
////     Spell4   41276 ...     ...
////
//// - **The base** is `test/fixture/client_tables`, a file for each table. A topic
////   holds only what the base does not, so no step writes the base. Run with no
////   topic, the command makes the base again from its `roots.tsv`, without a
////   table that only a topic holds.
//// - **A line under `[tables]`** (after the line `table`) names a table the topic
////   brings: it holds every row of it that the base's and all the topics' roots
////   reach. Name a table the server newly loads, or the table a new rule of the
////   closure reaches, so one step's file holds the rows the others need.
//// - **A topic's text** depends on its own roots, the client's tables and the
////   base. It depends on another topic only through a table under `[tables]`.
////   Two topics may hold one row: an identical row is read once, and two
////   different rows of one id are refused.
//// - **The comparison** with the client (`joined_differences`) reads the base
////   and the topics as one, so it generates once whatever their number.
//// - **A topic file's sections** are `[roots]`, `[tables]`, `[whole]` (the tables
////   it brings that go in whole), `[stale]` and one of each table it holds rows
////   of. Only the first two are written by hand.
////
//// - **A root** is a row a test names: its table, id, name and what needs it
////   (`used_by`).
//// - **The closure** adds every row a selected row reaches, in a table the
////   server loads:
////   - an id column, by `table_generator/reference` (`spell4IdAttackPrimary00`
////     holds Spell4 ids), in the client's own spelling;
////   - the child rows of a parent (`child_rules`), which the server reads by
////     scanning the child table for the parent's id or group;
////   - the ids the server reads by the kind of the row (`untyped_references`),
////     each with the function that reads it.
//// - **A small table goes in whole**, so a scan or a derivation sees it as the
////   client holds it: every table whose text is under `whole_limit` bytes but
////   those of `root_tables`, and the tables of `whole_tables`.
//// - **The text** of a table: the header is the file's own column names in file order;
////   rows are sorted by id and a line is a row; an integer is decimal; a boolean
////   is `true` or `false`; a 32-bit float is its bits in hex (`0x3dcccccd`), so
////   it reads back exactly; a string is its text with `\`, tab, newline and
////   carriage return escaped (`\\`, `\t`, `\n`, `\r`).

import argv
import genesis_prime/data/message/float32
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/loader/tbl_file
import genesis_prime/root/table_loader/server_table
import genesis_prime/root/table_loader/table
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import simplifile
import tools/dev_exit
import tools/table_folder
import tools/table_generator/naming
import tools/table_generator/reference
import tools/table_rows.{type Cell, type TableRows}

/// The folder the files are kept in.
pub const fixture_folder = "test/fixture/client_tables"

/// The folder of the topic files.
pub const topics_folder = "test/fixture/client_topics"

/// A topic's file: the text of each section, by the name in its `[name]` line.
pub type Topic {
  Topic(path: String, sections: Dict(String, String))
}

/// The client's tables as the generator reads them: their folder, and what each
/// row of the tables the server loads reaches.
pub opaque type Client {
  Client(folder: String, digests: Dict(String, Digest))
}

/// The sections of a topic's file that are not a table's rows.
const roots_section = "roots"

const tables_section = "tables"

/// The first line of a list of roots.
const roots_header = "table\tid\tname\tused_by"

/// The tables smaller than this many bytes of text go in whole.
const whole_limit = 65_536

/// Tables that go in whole whatever their size.
///
/// - GameFormula: the load's requirement and the rating derivation read its rows
///   by number (`level.requirements`, `rating.build`).
/// - CreatureLevel: the loadout derivation checks a row for each level
///   (`loadout.health_rows`).
/// - DailyLoginReward: the rule classifies every login day's row and reads the last day
///   (`daily_login.rewards`).
const whole_tables: List(String) = [
  "GameFormula",
  "CreatureLevel",
  "DailyLoginReward",
]

/// A row a test names.
pub type Root {
  Root(table: String, id: Int, name: String, used_by: String)
}

/// The text of every file.
pub type Fixture {
  Fixture(
    /// Each table's file, by the table's name, for every table the server
    /// loads (`generate_from`), or every one the base holds (`base_of`).
    tables: Dict(String, String),
    /// The references of the rows chosen to an id the client's table has no
    /// row for.
    stale: String,
    /// The names of the tables that go in whole.
    whole: String,
  )
}

/// The name of the file of the references to ids the client has no row for.
pub const stale_file = "stale"

/// The name of the file of the tables that go in whole.
pub const whole_file = "whole"

/// A reference of a row chosen to an id the client's table has no row for, so no
/// closure can reach it: a row of the client that names a row the client lacks.
pub type Stale {
  Stale(table: String, id: Int, target_table: String, target_id: Int)
}

/// Why the rows could not be made.
pub type Refusal {
  /// A root's line is not four tab-separated fields with an id.
  BadRootLine(line: String)
  /// A root names a table the server does not load.
  RootTableNotLoaded(table: String)
  /// A root names an id the client's table has no row for.
  RootRowMissing(table: String, id: Int)
  /// A client file could not be read.
  ClientFile(table: String, reason: String)
  /// A rule names a column a table does not have.
  RuleColumnMissing(table: String, column: String)
  /// A file could not be read or written.
  FileFailed(path: String, reason: String)
  /// The file of the tables that go in whole does not start with its header.
  WholeHeader
  /// A list of roots does not start with its header.
  RootsHeader
  /// A table the server loads that neither the base nor a topic holds.
  NoFileHolds(table: String)
  /// There is no file of the topic the command names.
  TopicMissing(path: String)
  /// A line of a topic's file starts no section the file may have, or stands
  /// before the first.
  BadSection(path: String, line: String)
  /// A topic's file is refused.
  InTopic(path: String, refusal: Refusal)
  /// The text of a table's rows is refused.
  Rows(TextRefusal)
  /// The command takes no argument or one topic's name.
  Usage
}

/// How to say why a refusal happened.
pub fn describe(refusal: Refusal) -> String {
  case refusal {
    BadRootLine(line:) ->
      "a roots line is not `table`, `id`, `name`, `used_by` separated by tabs: "
      <> line
    RootTableNotLoaded(table:) ->
      "the table "
      <> table
      <> " that a root or a line under [tables] names is not one the server loads"
    RootRowMissing(table:, id:) ->
      "the root "
      <> table
      <> " "
      <> int.to_string(id)
      <> " has no row in the client"
    ClientFile(table:, reason:) ->
      "the client's table " <> table <> " could not be read: " <> reason
    FileFailed(path:, reason:) ->
      "the file " <> path <> " could not be used: " <> reason
    RuleColumnMissing(table:, column:) ->
      "a closure rule names the column "
      <> column
      <> " of "
      <> table
      <> ", which has no such column"
    WholeHeader -> "a list of tables does not start with the line `table`"
    RootsHeader ->
      "a list of roots does not start with the line `table`, `id`, `name`, `used_by` separated by tabs"
    NoFileHolds(table:) ->
      "no file holds the table "
      <> table
      <> ": name it under [tables] in the file of the topic that brings it and run `gleam run -m tools/fixture_rows -- <topic>`"
    TopicMissing(path:) ->
      "there is no file "
      <> path
      <> ": write it with the line `[roots]`, the line `table`, `id`, `name`, `used_by` separated by tabs, and a line for each row your tests name"
    BadSection(path:, line:) ->
      path
      <> " has a line that starts no section of its own, or stands before the first: "
      <> line
    InTopic(path:, refusal:) -> "in " <> path <> ": " <> describe(refusal)
    Rows(refusal) -> describe_text(refusal)
    Usage -> "usage: gleam run -m tools/fixture_rows [-- <topic>]"
  }
}

/// The roots of a text: the header line, then a line for each root.
pub fn parse_roots(text: String) -> Result(List(Root), Refusal) {
  case string.split(text, "\n") {
    [header, ..lines] if header == roots_header ->
      lines
      |> list.filter(fn(line) { line != "" })
      |> list.try_map(fn(line) {
        case string.split(line, "\t") {
          [table, id, name, used_by] ->
            case int.parse(id) {
              Ok(id) -> Ok(Root(table:, id:, name:, used_by:))
              Error(Nil) -> Error(BadRootLine(line))
            }
          _ -> Error(BadRootLine(line))
        }
      })
    _ -> Error(RootsHeader)
  }
}

// ---------------------------------------------------------------- the text

/// What a cell's text says, by the type of its column.
type Field {
  /// An integer column's number.
  Number(Int)
  /// A float column's 32 bits.
  Bits(Int)
  /// A boolean column's value.
  Flag(Bool)
  /// A string column's text.
  Words(String)
}

/// The text of one cell.
fn cell_text(value: table_rows.Value) -> String {
  case value {
    table_rows.Integer32(number) | table_rows.Integer64(number) ->
      int.to_string(number)
    table_rows.Float32(bits:, ..) -> table_rows.hex(bits)
    table_rows.Boolean(True) -> "true"
    table_rows.Boolean(False) -> "false"
    table_rows.Text(text) -> table_rows.escaped(text)
  }
}

/// Why the text of a cell is not a value of its column's type.
pub type CellRefusal {
  NotADecimalInteger
  NotEightHexCharacters
  NotHexWithItsPrefix
  NotTrueOrFalse
  BadEscape
  NotAFiniteFloat
}

/// What a cell refusal says.
fn describe_cell(refusal: CellRefusal) -> String {
  case refusal {
    NotADecimalInteger -> "not a decimal integer"
    NotEightHexCharacters -> "not 8 hex characters"
    NotHexWithItsPrefix -> "not `0x` and 8 hex characters"
    NotTrueOrFalse -> "not true or false"
    BadEscape -> "an escape that is not \\\\, \\t, \\n or \\r"
    NotAFiniteFloat -> "the bits are not a finite 32-bit float"
  }
}

/// What the text of a cell in a column of this type says, or why it is not a
/// value of the type.
fn parse_field(
  column_type column_type: tbl_file.ColumnType,
  text text: String,
) -> Result(Field, CellRefusal) {
  case column_type {
    tbl_file.Integer32 | tbl_file.Integer64 ->
      int.parse(text)
      |> result.map(Number)
      |> result.replace_error(NotADecimalInteger)
    tbl_file.Float32 ->
      case text {
        "0x" <> hex ->
          case string.length(hex) {
            8 ->
              int.base_parse(hex, 16)
              |> result.map(Bits)
              |> result.replace_error(NotEightHexCharacters)
            _ -> Error(NotEightHexCharacters)
          }
        _ -> Error(NotHexWithItsPrefix)
      }
    tbl_file.Boolean32 ->
      case text {
        "true" -> Ok(Flag(True))
        "false" -> Ok(Flag(False))
        _ -> Error(NotTrueOrFalse)
      }
    tbl_file.Utf16Text -> unescape(text) |> result.map(Words)
  }
}

/// A text with its escapes (`\\`, `\t`, `\n`, `\r`) read, the inverse of
/// `table_rows.escaped`: split at each backslash, the text before the first
/// is plain and each later piece starts with the escaped letter. A backslash
/// that ends the text or is followed by another letter is refused.
fn unescape(text: String) -> Result(String, CellRefusal) {
  case split_at(text:, on: "\\") {
    [] -> Ok("")
    [plain, ..pieces] -> unescape_pieces(pieces, [plain])
  }
}

/// The pieces after a backslash. An empty piece is a doubled backslash: the
/// backslash is its letter, and the piece after it is plain text.
fn unescape_pieces(
  pieces: List(String),
  done: List(String),
) -> Result(String, CellRefusal) {
  case pieces {
    [] -> Ok(done |> list.reverse |> string.concat)
    ["", plain, ..rest] -> unescape_pieces(rest, [plain, "\\", ..done])
    [piece, ..rest] ->
      case piece {
        "t" <> plain -> unescape_pieces(rest, [plain, "\t", ..done])
        "n" <> plain -> unescape_pieces(rest, [plain, "\n", ..done])
        "r" <> plain -> unescape_pieces(rest, [plain, "\r", ..done])
        _ -> Error(BadEscape)
      }
  }
}

/// Why a table's file text is not rows of its table.
pub type TextRefusal {
  /// The header is not the table's columns, in order: the first column that
  /// differs (counting from 1), and what the file has there (nothing when it
  /// ends early).
  HeaderDiffers(table: String, position: Int, expected: String, found: String)
  /// A row has not as many cells as the table has columns.
  WrongCellCount(table: String, line: Int, expected: Int, found: Int)
  /// A cell is not a value of its column's type.
  BadCell(table: String, line: Int, column: String, reason: CellRefusal)
  /// Two lines of the file hold one id and differ.
  TwoRowsOfOneId(table: String, id: Int)
  /// Two files hold one id and their lines differ.
  TwoFilesDiffer(table: String, id: Int, first: String, second: String)
  /// What the text of one file is refused for.
  InFile(path: String, refusal: TextRefusal)
}

/// What a refusal of a file's text says, with the fix.
pub fn describe_text(refusal: TextRefusal) -> String {
  case refusal {
    HeaderDiffers(table:, position:, expected:, found:) ->
      "the header of "
      <> table
      <> " differs from the table's columns at column "
      <> int.to_string(position)
      <> ": the schema has `"
      <> expected
      <> "` and the file has `"
      <> found
      <> "`; make the file again with `gleam run -m tools/fixture_rows`, with its name for a topic's file"
    WrongCellCount(table:, line:, expected:, found:) ->
      "line "
      <> int.to_string(line)
      <> " of "
      <> table
      <> " has "
      <> int.to_string(found)
      <> " cells and the table has "
      <> int.to_string(expected)
      <> " columns"
    BadCell(table:, line:, column:, reason:) ->
      "line "
      <> int.to_string(line)
      <> " of "
      <> table
      <> ", column "
      <> column
      <> ": "
      <> describe_cell(reason)
    TwoRowsOfOneId(table:, id:) ->
      "the table "
      <> table
      <> " holds two different rows of id "
      <> int.to_string(id)
      <> ": keep the row the client holds, or run `gleam run -m tools/fixture_rows`"
    TwoFilesDiffer(table:, id:, first:, second:) ->
      "the files "
      <> first
      <> " and "
      <> second
      <> " hold two different rows of id "
      <> int.to_string(id)
      <> " of the table "
      <> table
      <> ": keep the row the client holds, by making the topic's file again with `gleam run -m tools/fixture_rows -- <topic>`"
    InFile(path:, refusal:) -> "in " <> path <> ": " <> describe_text(refusal)
  }
}

fn value_of(
  column_type: tbl_file.ColumnType,
  text: String,
) -> Result(table_rows.Value, CellRefusal) {
  use field <- result.try(parse_field(column_type:, text:))
  case column_type, field {
    tbl_file.Integer64, Number(number) -> Ok(table_rows.Integer64(number))
    _, Number(number) -> Ok(table_rows.Integer32(number))
    _, Flag(value) -> Ok(table_rows.Boolean(value))
    _, Words(words) -> Ok(table_rows.Text(words))
    _, Bits(bits) ->
      case float32.bits(number: bits) |> result.try(float32.value) {
        Ok(value) -> Ok(table_rows.Float32(value:, bits:))
        Error(Nil) -> Error(NotAFiniteFloat)
      }
  }
}

/// The option of `binary:split` that splits at every match, not only the first
/// (the atom `global`).
type SplitOption {
  Global
}

/// `text` split at every `on`, by bytes. `string.split` splits by grapheme
/// through `string:split`, which takes 77 ms of the 130 ms it takes to read the
/// committed Spell4 rows against 3 ms for this, and the fixture is read by a
/// test's first call in every fresh node. The writer, `table_rows.escaped`,
/// replaces by bytes too, so a backslash is one unit to both.
@external(erlang, "binary", "split")
fn split_bytes(
  text text: String,
  on on: String,
  options options: List(SplitOption),
) -> List(String)

fn split_at(text text: String, on on: String) -> List(String) {
  split_bytes(text:, on:, options: [Global])
}

/// The rows of a table's file text, read against the schema's columns. A line that
/// stands twice is one row, since a join of two branches that each added it keeps
/// both (`.gitattributes`); two different lines of one id are refused. The rows
/// may be in any order.
pub fn parse_table(
  schema schema: tbl_file.Schema,
  text text: String,
) -> Result(List(List(Cell)), TextRefusal) {
  parse_files(schema:, files: [#("", text)])
}

/// The rows of one table from the texts of its files, each with its path, as
/// one table: a row that two files hold is one row, and two different rows of
/// one id are refused, as within one text (`parse_table`).
pub fn parse_files(
  schema schema: tbl_file.Schema,
  files files: List(#(String, String)),
) -> Result(List(List(Cell)), TextRefusal) {
  list.try_fold(files, #(dict.new(), []), fn(read, file) {
    add_file(schema:, read:, path: file.0, text: file.1)
  })
  |> result.map(fn(read) { list.reverse(read.1) })
}

/// The lines read so far by their row's id, each with its file, and their rows,
/// the last first.
type Read =
  #(Dict(Int, #(String, String)), List(List(Cell)))

/// The rows read so far with the rows of one more file.
fn add_file(
  schema schema: tbl_file.Schema,
  read read: Read,
  path path: String,
  text text: String,
) -> Result(Read, TextRefusal) {
  let in_file = fn(refusal) {
    case path {
      "" -> refusal
      _ -> InFile(path:, refusal:)
    }
  }
  case split_at(text:, on: "\n") {
    [] -> Ok(read)
    [header, ..lines] -> {
      use _ <- result.try(
        check_columns(
          table: schema.table,
          position: 1,
          expected: list.map(schema.columns, fn(column) { column.name }),
          found: split_at(text: header, on: "\t"),
        )
        |> result.map_error(in_file),
      )
      lines
      |> list.filter(fn(line) { line != "" })
      |> list.index_map(fn(line, index) { #(line, index + 2) })
      |> list.try_fold(read, fn(read, numbered) {
        let #(held, rows) = read
        let #(line, number) = numbered
        use row <- result.try(
          parse_line(schema:, line:, number:) |> result.map_error(in_file),
        )
        let id = id_of(row)
        case dict.get(held, id) {
          Error(Nil) ->
            Ok(#(dict.insert(held, id, #(line, path)), [row, ..rows]))
          Ok(#(same, _)) if same == line -> Ok(read)
          Ok(#(_, first)) if first == path ->
            Error(in_file(TwoRowsOfOneId(table: schema.table, id:)))
          Ok(#(_, first)) ->
            Error(TwoFilesDiffer(table: schema.table, id:, first:, second: path))
        }
      })
    }
  }
}

/// The cells of a line of a table's file, which is line `number` of it.
fn parse_line(
  schema schema: tbl_file.Schema,
  line line: String,
  number number: Int,
) -> Result(List(Cell), TextRefusal) {
  let texts = split_at(text: line, on: "\t")
  let expected = list.length(schema.columns)
  use <- bool.guard(
    when: list.length(texts) != expected,
    return: Error(WrongCellCount(
      table: schema.table,
      line: number,
      expected:,
      found: list.length(texts),
    )),
  )
  list.zip(schema.columns, texts)
  |> list.try_map(fn(pair) {
    let #(column, text) = pair
    value_of(column.column_type, text)
    |> result.map(table_rows.Cell(column.name, _))
    |> result.map_error(fn(reason) {
      BadCell(table: schema.table, line: number, column: column.name, reason:)
    })
  })
}

fn check_columns(
  table table: String,
  position position: Int,
  expected expected: List(String),
  found found: List(String),
) -> Result(Nil, TextRefusal) {
  case expected, found {
    [], [] -> Ok(Nil)
    [name, ..more_expected], [same, ..more_found] if name == same ->
      check_columns(
        table:,
        position: position + 1,
        expected: more_expected,
        found: more_found,
      )
    [name, ..], [other, ..] ->
      Error(HeaderDiffers(table:, position:, expected: name, found: other))
    [name, ..], [] ->
      Error(HeaderDiffers(table:, position:, expected: name, found: ""))
    [], [other, ..] ->
      Error(HeaderDiffers(table:, position:, expected: "", found: other))
  }
}

// ------------------------------------------------------------ the closure

/// A column that holds the id of another table the server loads.
type Link {
  Link(position: Int, table: String)
}

/// Rows of `child` whose `column` holds the value of `parent_column` in a
/// selected row of `parent`, which the server finds by scanning the child
/// table. An `ID` column is the table's first.
type ChildRule {
  ChildRule(
    child: String,
    column: String,
    parent: String,
    parent_column: String,
    reader: String,
  )
}

/// The child rows the server reads, each with the function that reads it.
const child_rules = [
  ChildRule(
    "Spline2Node",
    "splineId",
    "Spline2",
    "ID",
    "creature_route_book.build (Spline2Node.splineId)",
  ),
  ChildRule(
    "Spell4Effects",
    "spellId",
    "Spell4",
    "ID",
    "spell_plan.effects_by_spell (Spell4Effects.spellId)",
  ),
  ChildRule(
    "SpellPhase",
    "spell4IdOwner",
    "Spell4",
    "ID",
    "spell_plan.phases_by_owner (SpellPhase.spell4IdOwner)",
  ),
  ChildRule(
    "Spell4Telegraph",
    "spell4Id",
    "Spell4",
    "ID",
    "spell_area.telegraph_links_by_spell (Spell4Telegraph.spell4Id)",
  ),
  ChildRule(
    "Spell4Thresholds",
    "spell4IdParent",
    "Spell4",
    "ID",
    "spell_plan.thresholds_by_parent (Spell4Thresholds.spell4IdParent)",
  ),
  ChildRule(
    "Creature2DisplayGroupEntry",
    "creature2DisplayGroupId",
    "Creature2",
    "creature2DisplayGroupId",
    "spawn.catalog (Creature2DisplayGroupEntry.creature2DisplayGroupId)",
  ),
  ChildRule(
    "Creature2OutfitGroupEntry",
    "creature2OutfitGroupId",
    "Creature2",
    "creature2OutfitGroupId",
    "spawn.catalog (Creature2OutfitGroupEntry.creature2OutfitGroupId)",
  ),
  ChildRule(
    "Creature2OverrideProperties",
    "creature2Id",
    "Creature2",
    "ID",
    "spawn.catalog (Creature2OverrideProperties.creature2Id)",
  ),
  // The server picks one row of the item's source by type and power level
  // (`worn_visual.of_item`); every row of the source comes in, so the pick is
  // the server's.
  ChildRule(
    "ItemDisplaySourceEntry",
    "itemSourceId",
    "Item2",
    "itemSourceId",
    "worn_visual.display_of (ItemDisplaySourceEntry.itemSourceId)",
  ),
  ChildRule(
    "Quest2Reward",
    "quest2Id",
    "Quest2",
    "ID",
    "quest_turn_in (Quest2Reward.quest2Id)",
  ),
  ChildRule(
    "AchievementChecklist",
    "achievementId",
    "Achievement",
    "ID",
    "achievement_earn.derivation (AchievementChecklist.achievementId)",
  ),
]

/// The rows the server reads by the kind of a row, where no column's name says
/// which table the number is an id of: for a row of `table` whose `kinds`
/// columns all hold their value and whose `kept` columns are all not 0, the
/// `column` holds an id of `target`.
type UntypedReference {
  UntypedReference(
    table: String,
    kinds: List(#(String, Int)),
    kept: List(String),
    column: String,
    target: String,
    reader: String,
  )
}

const untyped_references = [
  UntypedReference(
    "Challenge",
    [#("challengeTypeEnum", 0)],
    ["target"],
    "target",
    "TargetGroup",
    "challenge.requirements (a type 0 Challenge row's target, when not 0, is the TargetGroup that holds the units a kill counts for)",
  ),
  UntypedReference(
    "DailyLoginReward",
    [#("dailyLoginRewardTypeEnum", 0)],
    [],
    "rewardObjectValue",
    "AccountItem",
    "daily_login.rewards (a type 0 reward's rewardObjectValue is the AccountItem it gives)",
  ),
  UntypedReference(
    "Quest2Reward",
    [#("quest2RewardTypeId", 1)],
    [],
    "objectId",
    "Item2",
    "quest_turn_in.take (a type 1 reward's objectId is the Item2 it gives)",
  ),
  UntypedReference(
    "Quest2",
    [],
    ["objective0"],
    "objective0",
    "QuestObjective",
    "quest_log.from_rows (a saved quest's objective slots: the progress it may hold and the placeholder it may name)",
  ),
  UntypedReference(
    "Quest2",
    [],
    ["objective01"],
    "objective01",
    "QuestObjective",
    "quest_log.from_rows (a saved quest's objective slots: the progress it may hold and the placeholder it may name)",
  ),
  UntypedReference(
    "Quest2",
    [],
    ["objective02"],
    "objective02",
    "QuestObjective",
    "quest_log.from_rows (a saved quest's objective slots: the progress it may hold and the placeholder it may name)",
  ),
  UntypedReference(
    "Quest2",
    [],
    ["objective03"],
    "objective03",
    "QuestObjective",
    "quest_log.from_rows (a saved quest's objective slots: the progress it may hold and the placeholder it may name)",
  ),
  UntypedReference(
    "Quest2",
    [],
    ["objective04"],
    "objective04",
    "QuestObjective",
    "quest_log.from_rows (a saved quest's objective slots: the progress it may hold and the placeholder it may name)",
  ),
  UntypedReference(
    "Quest2",
    [],
    ["objective05"],
    "objective05",
    "QuestObjective",
    "quest_log.from_rows (a saved quest's objective slots: the progress it may hold and the placeholder it may name)",
  ),
  UntypedReference(
    "PublicEventObjective",
    [#("publicEventObjectiveTypeEnum", 0)],
    [],
    "objectId",
    "TargetGroup",
    "public_event.of_world (a type 0 objective's objectId is the TargetGroup whose kills it counts)",
  ),
  UntypedReference(
    "QuestObjective",
    [#("type", 8)],
    [],
    "data",
    "TargetGroup",
    "objective.advance (a type 8 kill objective's data is a TargetGroup the kill is tested against)",
  ),
  UntypedReference(
    "QuestObjective",
    [#("type", 16)],
    [],
    "data",
    "TargetGroup",
    "objective.advance (a type 16 kill objective's data is a TargetGroup the kill is tested against)",
  ),
  UntypedReference(
    "QuestObjective",
    [#("type", 33)],
    [],
    "data",
    "TradeskillSchematic2",
    "objective.settle (a type 33 objective's data is the TradeskillSchematic2 whose output item it counts)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 36)],
    ["dataBits00"],
    "dataBits00",
    "Creature2",
    "ride_step.boarded (a SummonMount row's dataBits00 is the mount's Creature2, whose health and display the mount is made with)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 125)],
    ["dataBits00"],
    "dataBits00",
    "Spell4",
    "shortcut_spell (an UnlockMount row's dataBits00 is the mount spell the item's use teaches)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 137)],
    ["dataBits00"],
    "dataBits00",
    "Creature2",
    "summoned_unit.pet_of (a SummonVanityPet row's dataBits00 is the pet's Creature2, whose health and display the pet is made with)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 136)],
    ["dataBits00"],
    "dataBits00",
    "Spell4",
    "shortcut_spell (an UnlockVanityPet row's dataBits00 is the pet spell the item's use teaches)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 10)],
    ["data0"],
    "data0",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 10 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 10)],
    ["data1"],
    "data1",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 10 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 10)],
    ["data2"],
    "data2",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 10 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 10)],
    ["data3"],
    "data3",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 10 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 10)],
    ["data4"],
    "data4",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 10 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 10)],
    ["data5"],
    "data5",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 10 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 10)],
    ["data6"],
    "data6",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 10 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 11)],
    ["data0"],
    "data0",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 11 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 11)],
    ["data1"],
    "data1",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 11 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 11)],
    ["data2"],
    "data2",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 11 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 11)],
    ["data3"],
    "data3",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 11 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 11)],
    ["data4"],
    "data4",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 11 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 11)],
    ["data5"],
    "data5",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 11 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "TargetGroup",
    [#("type", 11)],
    ["data6"],
    "data6",
    "TargetGroup",
    "target_group.contains (a TargetGroup of type 11 names its sub-groups in its data words)",
  ),
  UntypedReference(
    "Prerequisite",
    [#("prerequisiteTypeId0", 11)],
    [],
    "objectId0",
    "Prerequisite",
    "prerequisite.nested_loaded of the conditions prerequisite.kept_conditions keeps (those before the first of type 0): a type 11 condition names a row, and a missing row fails it",
  ),
  UntypedReference(
    "Prerequisite",
    [#("prerequisiteTypeId1", 11)],
    ["prerequisiteTypeId0"],
    "objectId1",
    "Prerequisite",
    "prerequisite.nested_loaded of the conditions prerequisite.kept_conditions keeps (those before the first of type 0): a type 11 condition names a row, and a missing row fails it",
  ),
  UntypedReference(
    "Prerequisite",
    [#("prerequisiteTypeId2", 11)],
    ["prerequisiteTypeId0", "prerequisiteTypeId1"],
    "objectId2",
    "Prerequisite",
    "prerequisite.nested_loaded of the conditions prerequisite.kept_conditions keeps (those before the first of type 0): a type 11 condition names a row, and a missing row fails it",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 26), #("dataBits08", 0)],
    [],
    "dataBits00",
    "Spell4",
    "spell_plan.proxy_of (Proxy effect type 26 with dataBits08 0: dataBits00 names a Spell4)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 26), #("dataBits08", 1)],
    [],
    "dataBits00",
    "Spell4Base",
    "spell_plan.proxy_named (Proxy effect type 26 with dataBits08 1: dataBits00 names a Spell4Base; its tier-1 Spell4 is a root)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 26), #("dataBits08", 0), #("dataBits00", 0)],
    ["dataBits01"],
    "dataBits01",
    "Spell4",
    "spell_plan.proxy_named (Proxy effect type 26 with dataBits00 0: dataBits01 names the spell)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 26)],
    [],
    "dataBits06",
    "Prerequisite",
    "spell_plan.caster_gates_of and proxy_condition_of (Proxy effect type 26: dataBits06 names a gate)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 14)],
    [],
    "dataBits01",
    "Spell4",
    "spell_plan.procs_of (Proc effect type 14)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 14)],
    ["dataBits06"],
    "dataBits06",
    "Prerequisite",
    "spell_plan.proc_reading (Proc effect type 14: dataBits06 names the event gate)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 14)],
    ["dataBits09"],
    "dataBits09",
    "Prerequisite",
    "spell_plan.proc_reading (Proc effect type 14: dataBits09 names the holder gate)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 14), #("dataBits07", 1)],
    [],
    "dataBits08",
    "Spell4",
    "spell_plan.proc_reading (Proc effect type 14, filter kind 1: dataBits08 is the Spell4 it names)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 14), #("dataBits07", 0)],
    [],
    "dataBits08",
    "Spell4Base",
    "spell_plan.proc_reading (Proc effect type 14, filter kind 0: dataBits08 is the Spell4Base it names)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 80), #("dataBits00", 2)],
    [],
    "dataBits01",
    "Spell4",
    "spell_plan.selector_of (SpellForceRemove effect type 80, selector 2: a spell)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 80), #("dataBits00", 3)],
    [],
    "dataBits01",
    "Spell4Base",
    "spell_plan.selector_of (SpellForceRemove effect type 80, selector 3: a base)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 112)],
    [],
    "dataBits01",
    "ItemDisplay",
    "spell_plan.disguise_of (DisguiseOutfit effect type 112)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 112)],
    [],
    "dataBits02",
    "ItemDisplay",
    "spell_plan.disguise_of (DisguiseOutfit effect type 112)",
  ),
  UntypedReference(
    "Spell4Effects",
    [#("effectType", 4)],
    ["dataBits07"],
    "dataBits07",
    "CCStateAdditionalData",
    "spell_plan.helper_move_of (a CCStateSet effect's dataBits07 is the CCStateAdditionalData row of its Knockback, Pushback or Pull state)",
  ),
  // The server reads the row a state names by its id and never checks the row's
  // ccStatesId, so the rows of states 16, 17 and 18 and the one named row of state 0
  // (CCStateAdditionalData 182, which Spell4Effects 149005 names) are followed.
  UntypedReference(
    "CCStateAdditionalData",
    [#("ccStatesId", 16)],
    [],
    "dataInt00",
    "Spell4",
    "spell_plan.helper_move_of (a Knockback row's dataInt00 is its helper Spell4)",
  ),
  UntypedReference(
    "CCStateAdditionalData",
    [#("ccStatesId", 17)],
    [],
    "dataInt00",
    "Spell4",
    "spell_plan.helper_move_of (a Pushback row's dataInt00 is its helper Spell4)",
  ),
  UntypedReference(
    "CCStateAdditionalData",
    [#("ccStatesId", 18)],
    [],
    "dataInt00",
    "Spell4",
    "spell_plan.helper_move_of (a Pull row's dataInt00 is its helper Spell4)",
  ),
  UntypedReference(
    "CCStateAdditionalData",
    [#("ccStatesId", 0)],
    [],
    "dataInt00",
    "Spell4",
    "spell_plan.helper_move_of (CCStateAdditionalData 182, ccStatesId 0, is named by a state and holds its helper Spell4)",
  ),
]

/// A column the server reads as an id of a table whose name the column's own
/// does not say.
type ColumnReference {
  ColumnReference(
    table: String,
    columns: List(String),
    target: String,
    reader: String,
  )
}

const column_references = [
  ColumnReference(
    "CharacterCreation",
    [
      "itemId0", "itemId01", "itemId02", "itemId03", "itemId04", "itemId05",
      "itemId06", "itemId07", "itemId08", "itemId09", "itemId010", "itemId011",
      "itemId012", "itemId013", "itemId014", "itemId015",
    ],
    "Item2",
    "loadout.items_of (CharacterCreation.itemId0 to itemId015)",
  ),
  ColumnReference(
    "WorldZone",
    ["parentZoneId"],
    "WorldZone",
    "top_zone.derivation (WorldZone.parentZoneId, walked up to the zone with no parent)",
  ),
]

/// The rows of a table the server's load reads by what their columns hold, kept
/// instead of the whole table, which would bring in every row they reach.
type LoadRule {
  LoadRule(table: String, columns: List(#(String, Int)), reader: String)
}

const load_rules = [
  LoadRule(
    "SpellLevel",
    [#("characterLevel", 1), #("prerequisiteId", 0)],
    "loadout.is_class_ability: a class's abilities with no prerequisite, read by loadout and spell_plan; the fixture keeps those of level 1 and, as roots, the later rows a test names",
  ),
]

/// What the closure keeps of one table once its rows are let go, so only one
/// table's rows are in memory at a time.
type Digest {
  Digest(
    /// Every row's id.
    ids: Set(Int),
    /// The ids of the rows the load reads (`load_rules`).
    wanted: List(Int),
    /// Whether the table goes in whole.
    whole: Bool,
    /// The rows a row reaches by an id column or by its kind, by the row's id.
    reaches: Dict(Int, List(#(String, Int))),
    /// For each child rule whose parent is this table, the key of each row.
    keys: Dict(Int, List(#(Int, Int))),
    /// For each child rule whose child is this table, the ids of its rows by
    /// the value of the rule's column.
    children: Dict(Int, Dict(Int, List(Int))),
  )
}

/// Where each rule reads a table's cells, found once from the file's columns.
type Plan {
  Plan(
    links: List(Link),
    load: List(List(#(Int, Int))),
    untyped: List(#(UntypedReference, List(#(Int, Int)), List(Int), Int)),
    parent_rules: List(#(Int, Int)),
    child_rules: List(#(Int, Int)),
  )
}

type Selection =
  Dict(String, Set(Int))

fn column_position(header: List(String), column: String) -> Result(Int, Nil) {
  case column {
    "ID" -> Ok(0)
    _ ->
      list.index_map(header, fn(name, index) { #(name, index) })
      |> list.key_find(column)
  }
}

/// The reading plan of one table, or the column a rule needs that the table
/// does not have.
fn plan_of(
  table table: String,
  schema schema: tbl_file.Schema,
  known known: Dict(String, reference.Table),
  loaded loaded: List(String),
) -> Result(Plan, Refusal) {
  let header = list.map(schema.columns, fn(column) { column.name })
  let position = fn(column) {
    column_position(header, column)
    |> result.replace_error(RuleColumnMissing(table:, column:))
  }
  let links =
    schema.columns
    |> list.index_map(fn(column, position) { #(column, position) })
    |> list.filter_map(fn(pair) {
      let #(column, position) = pair
      use <- bool.guard(when: position == 0, return: Error(Nil))
      use <- bool.guard(
        when: column.column_type != tbl_file.Integer32,
        return: Error(Nil),
      )
      use snake <- result.try(
        naming.field_name(column.name) |> result.replace_error(Nil),
      )
      use target <- result.try(reference.referenced_table(
        column: snake,
        tables: known,
      ))
      case list.contains(loaded, target.type_name) {
        True -> Ok(Link(position:, table: target.type_name))
        False -> Error(Nil)
      }
    })
  use named <- result.try(
    column_references
    |> list.filter(fn(rule) { rule.table == table })
    |> list.try_map(fn(rule) {
      list.try_map(rule.columns, fn(column) {
        position(column) |> result.map(Link(position: _, table: rule.target))
      })
    })
    |> result.map(list.flatten),
  )
  use untyped <- result.try(
    untyped_references
    |> list.filter(fn(rule) { rule.table == table })
    |> list.try_map(fn(rule) {
      use kinds <- result.try(
        list.try_map(rule.kinds, fn(kind) {
          position(kind.0) |> result.map(fn(cell) { #(cell, kind.1) })
        }),
      )
      use kept <- result.try(list.try_map(rule.kept, position))
      use cell <- result.map(position(rule.column))
      #(rule, kinds, kept, cell)
    }),
  )
  use parents <- result.try(
    list.index_map(child_rules, fn(rule, index) { #(index, rule) })
    |> list.filter(fn(pair) { { pair.1 }.parent == table })
    |> list.try_map(fn(pair) {
      use cell <- result.map(position({ pair.1 }.parent_column))
      #(pair.0, cell)
    }),
  )
  use children <- result.try(
    list.index_map(child_rules, fn(rule, index) { #(index, rule) })
    |> list.filter(fn(pair) { { pair.1 }.child == table })
    |> list.try_map(fn(pair) {
      use cell <- result.map(position({ pair.1 }.column))
      #(pair.0, cell)
    }),
  )
  use load <- result.map(
    load_rules
    |> list.filter(fn(rule) { rule.table == table })
    |> list.try_map(fn(rule) {
      list.try_map(rule.columns, fn(entry) {
        position(entry.0) |> result.map(fn(cell) { #(cell, entry.1) })
      })
    }),
  )
  Plan(
    links: list.append(links, named),
    load:,
    untyped:,
    parent_rules: parents,
    child_rules: children,
  )
}

fn id_of(row: List(Cell)) -> Int {
  case row {
    [table_rows.Cell(value: table_rows.Integer32(id), ..), ..] -> id
    _ -> panic as "a table's first column is a 32-bit id"
  }
}

fn number_at(row: List(Cell), position: Int) -> Int {
  case list.drop(row, position) {
    [table_rows.Cell(value: table_rows.Integer32(number), ..), ..]
    | [table_rows.Cell(value: table_rows.Integer64(number), ..), ..] -> number
    _ -> panic as "a rule's column holds an integer"
  }
}

/// The size of the table's text, counted only up to `whole_limit`.
fn text_size(rows: List(List(Cell))) -> Int {
  list.fold_until(rows, 0, fn(size, row) {
    let size = size + string.length(row_line(row)) + 1
    case size < whole_limit {
      True -> list.Continue(size)
      False -> list.Stop(size)
    }
  })
}

/// Small tables that give only the rows the roots reach: each row names a row of a large table,
/// or a chain of rows that ends in one, so the whole table would bring in every one of them with
/// what it reaches, and tests that count the fixture's rows of those tables would count them.
/// ItemRuneInstance, ItemSet and ItemSetBonus come by the runes and items of the fixture's Item2
/// rows: whole, they would bring in the spells of every set.
const root_tables = [
  "ItemRuneInstance", "ItemSet", "ItemSetBonus", "TradeskillAchievementReward",
]

/// Whether the client's table goes in whole: a table the load reads by what
/// its columns hold never does, nor one of `root_tables`.
fn goes_whole(
  table table: String,
  rows rows: List(List(Cell)),
  plan plan: Plan,
) -> Bool {
  plan.load == []
  && !list.contains(root_tables, table)
  && { list.contains(whole_tables, table) || text_size(rows) < whole_limit }
}

/// What the closure keeps of a table whose rows are read.
fn digest_of(
  rows rows: List(List(Cell)),
  plan plan: Plan,
  whole whole: Bool,
) -> Digest {
  let wanted =
    list.filter_map(rows, fn(row) {
      case
        list.any(plan.load, fn(rule) {
          list.all(rule, fn(entry) { number_at(row, entry.0) == entry.1 })
        })
      {
        True -> Ok(id_of(row))
        False -> Error(Nil)
      }
    })
  let #(reaches, keys, children) =
    list.fold(rows, #(dict.new(), dict.new(), dict.new()), fn(state, row) {
      let #(reaches, keys, children) = state
      let id = id_of(row)
      let typed =
        list.filter_map(plan.links, fn(link) {
          case number_at(row, link.position) {
            0 -> Error(Nil)
            value -> Ok(#(link.table, value))
          }
        })
      let untyped =
        list.filter_map(plan.untyped, fn(entry) {
          let #(rule, kinds, kept, cell) = entry
          case
            list.all(kinds, fn(kind) { number_at(row, kind.0) == kind.1 })
            && list.all(kept, fn(slot) { number_at(row, slot) != 0 })
          {
            True -> Ok(#(rule.target, number_at(row, cell)))
            False -> Error(Nil)
          }
        })
      let reaches = case list.append(typed, untyped) {
        [] -> reaches
        reached -> dict.insert(reaches, id, reached)
      }
      let keys = case
        list.filter_map(plan.parent_rules, fn(entry) {
          case number_at(row, entry.1) {
            0 -> Error(Nil)
            key -> Ok(#(entry.0, key))
          }
        })
      {
        [] -> keys
        held -> dict.insert(keys, id, held)
      }
      let children =
        list.fold(plan.child_rules, children, fn(children, entry) {
          let value = number_at(row, entry.1)
          dict.upsert(children, entry.0, fn(by_value) {
            dict.upsert(option.unwrap(by_value, dict.new()), value, fn(ids) {
              [id, ..option.unwrap(ids, [])]
            })
          })
        })
      #(reaches, keys, children)
    })
  Digest(
    ids: set.from_list(list.map(rows, id_of)),
    wanted:,
    whole:,
    reaches:,
    keys:,
    children:,
  )
}

/// The rows the roots reach, the rows of the tables that go in whole and the
/// rows the server's load reads, and every row those reach, by table.
fn closure(
  digests digests: Dict(String, Digest),
  roots roots: List(#(String, Int)),
) -> Result(Selection, Refusal) {
  let whole =
    dict.fold(digests, [], fn(found, name, digest) {
      let kept = case digest.whole {
        True -> set.to_list(digest.ids)
        False -> digest.wanted
      }
      list.append(list.map(kept, fn(id) { #(name, id) }), found)
    })
  walk(queue: list.append(roots, whole), selected: dict.new(), digests:)
}

fn walk(
  queue queue: List(#(String, Int)),
  selected selected: Selection,
  digests digests: Dict(String, Digest),
) -> Result(Selection, Refusal) {
  case queue {
    [] -> Ok(selected)
    [#(table, id), ..rest] -> {
      let already =
        dict.get(selected, table)
        |> result.map(set.contains(_, id))
        |> result.unwrap(False)
      // `bool.guard` computes its `return` before it tests, so a guard whose
      // return is the recursive call would walk the rest of the queue twice.
      case already {
        True -> walk(queue: rest, selected:, digests:)
        False -> visit(table:, id:, rest:, selected:, digests:)
      }
    }
  }
}

/// Selects a row not yet selected, then walks what it reaches before the rest
/// of the queue.
fn visit(
  table table: String,
  id id: Int,
  rest rest: List(#(String, Int)),
  selected selected: Selection,
  digests digests: Dict(String, Digest),
) -> Result(Selection, Refusal) {
  use digest <- result.try(
    dict.get(digests, table)
    |> result.replace_error(RootTableNotLoaded(table)),
  )
  use <- bool.guard(
    when: !set.contains(digest.ids, id),
    return: Error(RootRowMissing(table:, id:)),
  )
  let selected =
    dict.upsert(selected, table, fn(ids) {
      set.insert(option.unwrap(ids, set.new()), id)
    })
  let reached =
    dict.get(digest.reaches, id)
    |> result.unwrap([])
    |> list.filter(fn(target) { exists(digests, target) })
  walk(
    queue: list.append(
      list.append(reached, children_of(digest:, id:, digests:)),
      rest,
    ),
    selected:,
    digests:,
  )
}

/// The child rows of a row, by each child rule whose parent is the row's table.
fn children_of(
  digest digest: Digest,
  id id: Int,
  digests digests: Dict(String, Digest),
) -> List(#(String, Int)) {
  dict.get(digest.keys, id)
  |> result.unwrap([])
  |> list.flat_map(fn(entry) {
    let #(index, key) = entry
    let assert Ok(rule) = list.drop(child_rules, index) |> list.first
      as "the index was made from child_rules"
    let assert Ok(child) = dict.get(digests, rule.child)
      as "each child rule names a table the server loads"
    dict.get(child.children, index)
    |> result.try(dict.get(_, key))
    |> result.unwrap([])
    |> list.map(fn(child_id) { #(rule.child, child_id) })
  })
}

/// Whether the reached row is one the client holds: an id no row holds, such as
/// a stale reference, reaches nothing.
fn exists(digests: Dict(String, Digest), target: #(String, Int)) -> Bool {
  case dict.get(digests, target.0) {
    Ok(digest) -> set.contains(digest.ids, target.1)
    Error(Nil) -> False
  }
}

/// What a set of rows of the server's tables reaches: each table's ids, the
/// rows each row names and the child rows of each row.
pub opaque type Reach {
  Reach(digests: Dict(String, Digest), plans: Dict(String, Plan))
}

/// The reach of these rows, by the name of their table; a table not given has
/// no rows. The tables named in `whole` go in whole.
pub fn reach_of(
  rows rows: Dict(String, List(List(Cell))),
  whole whole: List(String),
) -> Result(Reach, Refusal) {
  let #(entries, loaded, known) = context()
  use plans <- result.map(
    list.try_map(entries, fn(entry) {
      let schema = store.schema(entry)
      plan_of(table: schema.table, schema:, known:, loaded:)
      |> result.map(fn(plan) { #(schema.table, plan) })
    })
    |> result.map(dict.from_list),
  )
  Reach(
    digests: dict.map_values(plans, fn(table, plan) {
      digest_of(
        rows: result.unwrap(dict.get(rows, table), []),
        plan:,
        whole: list.contains(whole, table),
      )
    }),
    plans:,
  )
}

/// The reach with the rows of one table replaced by these.
pub fn with_rows(
  reach reach: Reach,
  table table: String,
  rows rows: List(List(Cell)),
) -> Reach {
  let assert Ok(plan) = dict.get(reach.plans, table)
    as "a reach holds every table the server loads"
  let assert Ok(held) = dict.get(reach.digests, table)
    as "a reach holds every table the server loads"
  Reach(
    ..reach,
    digests: dict.insert(
      reach.digests,
      table,
      digest_of(rows:, plan:, whole: held.whole),
    ),
  )
}

/// The rows the roots reach, and every row those reach, with the rows of the
/// tables that go in whole, by table. A root no row holds is refused.
pub fn reached(
  reach reach: Reach,
  roots roots: List(#(String, Int)),
) -> Result(Dict(String, Set(Int)), Refusal) {
  use selected <- result.map(walk(
    queue: roots,
    selected: dict.new(),
    digests: reach.digests,
  ))
  dict.fold(reach.digests, selected, fn(selected, table, digest) {
    case digest.whole {
      True -> dict.insert(selected, table, digest.ids)
      False -> selected
    }
  })
}

/// The rows the roots reach, with the tables that go in whole and the rows the
/// server's load reads, and every row those reach.
pub fn closure_of(
  reach reach: Reach,
  roots roots: List(#(String, Int)),
) -> Result(Dict(String, Set(Int)), Refusal) {
  closure(digests: reach.digests, roots:)
}

// --------------------------------------------------------------- the rows

fn row_line(cells: List(Cell)) -> String {
  cells
  |> list.map(fn(cell) { cell_text(cell.value) })
  |> string.join("\t")
}

/// A table's file read from the client's folder.
fn read_table(
  entry: store.Entry,
  folder: String,
) -> Result(#(tbl_file.Schema, TableRows), Refusal) {
  let schema = store.schema(entry)
  let path = folder <> "/" <> schema.file <> ".tbl"
  use bytes <- result.try(
    simplifile.read_bits(path)
    |> result.map_error(fn(error) {
      ClientFile(table: schema.table, reason: simplifile.describe_error(error))
    }),
  )
  table_rows.read(bytes:, table: schema.file)
  |> result.map(fn(read) { #(schema, read) })
  |> result.map_error(fn(error) {
    ClientFile(table: schema.table, reason: table_rows.describe(error))
  })
}

/// The text of one table's file: the header, and the selected rows by id.
fn table_text(read: TableRows, ids: Set(Int)) -> String {
  let header = list.map(read.description.columns, fn(column) { column.name })
  let lines =
    list.filter_map(read.rows, fn(row) {
      let cells = table_rows.cells(row)
      case set.contains(ids, id_of(cells)) {
        True -> Ok(row_line(cells))
        False -> Error(Nil)
      }
    })
  string.join([string.join(header, "\t"), ..lines], "\n") <> "\n"
}

/// What the closure reads in every table: the entries, the names of the tables
/// the server loads, and the tables of the client by name.
fn context() -> #(
  List(store.Entry),
  List(String),
  Dict(String, reference.Table),
) {
  let entries =
    list.append(server_table.entries(), server_table.content_entries())
  let loaded = list.map(entries, fn(entry) { store.schema(entry).table })
  let known =
    list.filter_map(table.entries(), fn(entry) {
      let name = store.schema(entry).table
      use snake <- result.map(naming.module_name(name))
      reference.Table(snake:, type_name: name)
    })
    |> reference.index
  #(entries, loaded, known)
}

/// The references of the selected rows to ids the digests hold no row for,
/// sorted.
fn stale_of(digests: Dict(String, Digest), selected: Selection) -> List(Stale) {
  dict.fold(selected, [], fn(found, table, ids) {
    let assert Ok(digest) = dict.get(digests, table)
      as "selected holds only tables of the digests"
    set.fold(ids, found, fn(found, id) {
      dict.get(digest.reaches, id)
      |> result.unwrap([])
      |> list.filter(fn(target) { target.1 != 0 && !exists(digests, target) })
      |> list.fold(found, fn(found, target) {
        [
          Stale(table:, id:, target_table: target.0, target_id: target.1),
          ..found
        ]
      })
    })
  })
  |> list.sort(fn(a, b) {
    order.break_tie(
      string.compare(a.table, b.table),
      order.break_tie(
        int.compare(a.id, b.id),
        order.break_tie(
          string.compare(a.target_table, b.target_table),
          int.compare(a.target_id, b.target_id),
        ),
      ),
    )
  })
}

/// The line of one reference in the file of these references.
fn stale_line(entry: Stale) -> String {
  string.join(
    [
      entry.table,
      int.to_string(entry.id),
      entry.target_table,
      int.to_string(entry.target_id),
    ],
    "\t",
  )
}

/// The text of the file of these references.
pub fn stale_text(stale: List(Stale)) -> String {
  let lines = list.map(stale, stale_line)
  string.join(["table\tid\ttarget_table\ttarget_id", ..lines], "\n") <> "\n"
}

/// The references of the rows held to an id no row of the table holds. The closure
/// keeps every row a reference reaches, so these are the references the client's
/// own rows make to rows the client lacks.
pub fn stale_in(
  rows: Dict(String, List(List(Cell))),
) -> Result(List(Stale), Refusal) {
  use reach <- result.map(reach_of(rows:, whole: []))
  stale_of(
    reach.digests,
    dict.map_values(reach.digests, fn(_, digest) { digest.ids }),
  )
}

/// The client's tables in `folder`, each read once for what its rows reach.
pub fn client(folder: String) -> Result(Client, Refusal) {
  let #(entries, loaded, known) = context()
  use digests <- result.map(
    list.try_map(entries, fn(entry) {
      use #(schema, read) <- result.try(read_table(entry, folder))
      use plan <- result.map(plan_of(
        table: schema.table,
        schema:,
        known:,
        loaded:,
      ))
      let rows = list.map(read.rows, table_rows.cells)
      #(
        schema.table,
        digest_of(
          rows:,
          plan:,
          whole: goes_whole(table: schema.table, rows:, plan:),
        ),
      )
    })
    |> result.map(dict.from_list),
  )
  Client(folder:, digests:)
}

/// Refuses a table the server does not load.
fn check_loaded(tables: List(String)) -> Result(Nil, Refusal) {
  let #(_, loaded, _) = context()
  list.try_each(tables, fn(table) {
    case list.contains(loaded, table) {
      True -> Ok(Nil)
      False -> Error(RootTableNotLoaded(table))
    }
  })
}

fn pairs(roots: List(Root)) -> List(#(String, Int)) {
  list.map(roots, fn(root) { #(root.table, root.id) })
}

/// The text of every file for these roots, from the client's tables in
/// `folder`. Each table is read twice, once for what it reaches and once for
/// the text of the rows chosen, so only one is in memory at a time.
pub fn generate(
  roots roots: List(Root),
  folder folder: String,
) -> Result(Fixture, Refusal) {
  use _ <- result.try(check_loaded(list.map(roots, fn(root) { root.table })))
  use client <- result.try(client(folder))
  generate_from(client:, roots:)
}

/// `generate` on a client already read.
pub fn generate_from(
  client client: Client,
  roots roots: List(Root),
) -> Result(Fixture, Refusal) {
  use _ <- result.try(check_loaded(list.map(roots, fn(root) { root.table })))
  let #(entries, _, _) = context()
  let Client(folder:, digests:) = client
  use selected <- result.try(closure(digests:, roots: pairs(roots)))
  use tables <- result.map(
    list.try_map(entries, fn(entry) {
      use #(schema, read) <- result.map(read_table(entry, folder))
      #(
        schema.table,
        table_text(
          read,
          result.unwrap(dict.get(selected, schema.table), set.new()),
        ),
      )
    })
    |> result.map(dict.from_list),
  )
  Fixture(
    tables:,
    stale: stale_text(stale_of(digests, selected)),
    whole: whole_text(
      dict.fold(digests, [], fn(found, table, digest) {
        case digest.whole {
          True -> [table, ..found]
          False -> found
        }
      }),
    ),
  )
}

/// The text of the file of the tables that go in whole, by name.
fn whole_text(tables: List(String)) -> String {
  string.join(["table", ..list.sort(tables, string.compare)], "\n") <> "\n"
}

/// The names of the tables a file of the tables that go in whole holds.
pub fn parse_whole(text: String) -> Result(List(String), Refusal) {
  case string.split(string.trim_end(text), "\n") {
    ["table", ..tables] -> Ok(tables)
    _ -> Error(WholeHeader)
  }
}

// ------------------------------------------------------------ topics

/// The text of a file.
fn read_file(path: String) -> Result(String, Refusal) {
  simplifile.read(path)
  |> result.map_error(fn(error) {
    FileFailed(path:, reason: simplifile.describe_error(error))
  })
}

/// The text of a file, or nothing when there is no such file.
fn read_if_present(path: String) -> Result(Option(String), Refusal) {
  case simplifile.read(path) {
    Ok(text) -> Ok(Some(text))
    Error(simplifile.Enoent) -> Ok(None)
    Error(error) ->
      Error(FileFailed(path:, reason: simplifile.describe_error(error)))
  }
}

/// A topic's file read into its sections. Blank lines are dropped.
fn parse_topic(path: String, text: String) -> Result(Topic, Refusal) {
  let names = [
    roots_section,
    tables_section,
    whole_file,
    stale_file,
    ..list.map(files(), fn(pair) { pair.0 })
  ]
  split_at(text:, on: "\n")
  |> list.filter(fn(line) { line != "" })
  |> list.try_fold(#(None, dict.new()), fn(state, line) {
    let #(current, sections) = state
    case line, current {
      "[" <> named, _ -> {
        let name = string.drop_end(named, 1)
        case
          string.ends_with(named, "]")
          && list.contains(names, name)
          && !dict.has_key(sections, name)
        {
          True -> Ok(#(Some(name), dict.insert(sections, name, [])))
          False -> Error(BadSection(path:, line:))
        }
      }
      _, Some(name) ->
        Ok(#(
          current,
          dict.upsert(sections, name, fn(lines) {
            [line, ..option.unwrap(lines, [])]
          }),
        ))
      _, None -> Error(BadSection(path:, line:))
    }
  })
  |> result.map(fn(state) {
    Topic(
      path:,
      sections: dict.map_values(state.1, fn(_, lines) {
        string.join(list.reverse(lines), "\n") <> "\n"
      }),
    )
  })
}

/// Every topic file of the folder, by name. A folder that does not exist holds
/// none, since git keeps no empty folder.
pub fn read_topics(folder: String) -> Result(List(Topic), Refusal) {
  case simplifile.read_directory(folder) {
    Error(simplifile.Enoent) -> Ok([])
    Error(error) ->
      Error(FileFailed(path: folder, reason: simplifile.describe_error(error)))
    Ok(names) ->
      names
      |> list.filter(string.ends_with(_, ".tsv"))
      |> list.sort(string.compare)
      |> list.try_map(fn(name) {
        let path = folder <> "/" <> name
        use text <- result.try(read_file(path))
        parse_topic(path, text)
      })
  }
}

/// A section of a topic read by `parse`, or nothing where the file lacks it.
fn section(
  topic: Topic,
  name: String,
  parse: fn(String) -> Result(List(a), Refusal),
) -> Result(List(a), Refusal) {
  case dict.get(topic.sections, name) {
    Error(Nil) -> Ok([])
    Ok(text) -> parse(text) |> result.map_error(InTopic(topic.path, _))
  }
}

/// The roots a topic names.
pub fn topic_roots(topic: Topic) -> Result(List(Root), Refusal) {
  section(topic, roots_section, parse_roots)
}

/// The tables a topic brings that go in whole.
pub fn topic_whole(topic: Topic) -> Result(List(String), Refusal) {
  section(topic, whole_file, parse_whole)
}

/// The files that hold the rows of the base's file `file`, each with its text:
/// the base's, if it has one, and each topic's section `name`.
fn held_files(
  base base: String,
  file file: String,
  topics topics: List(Topic),
  section name: String,
) -> Result(List(#(String, String)), Refusal) {
  let path = base <> "/" <> file <> ".tsv"
  use held <- result.map(read_if_present(path))
  let sections =
    list.filter_map(topics, fn(topic) {
      dict.get(topic.sections, name)
      |> result.map(fn(text) { #(topic.path, text) })
    })
  case held {
    Some(text) -> [#(path, text), ..sections]
    None -> sections
  }
}

/// The files that hold rows of a table, as `held_files` gives them.
pub fn table_files(
  schema schema: tbl_file.Schema,
  base base: String,
  topics topics: List(Topic),
) -> Result(List(#(String, String)), Refusal) {
  held_files(base:, file: schema.file, topics:, section: schema.table)
}

/// The lines of the base's file of this name, its header among them.
fn base_lines(base: String, file: String) -> Result(Set(String), Refusal) {
  use text <- result.map(read_if_present(base <> "/" <> file <> ".tsv"))
  set.from_list(split_at(text: option.unwrap(text, ""), on: "\n"))
}

/// The roots of the base's `roots.tsv`, then each topic's.
pub fn roots_of(
  base base: String,
  topics topics: List(Topic),
) -> Result(List(Root), Refusal) {
  use held <- result.try(
    read_file(base <> "/roots.tsv") |> result.try(parse_roots),
  )
  use more <- result.map(list.try_map(topics, topic_roots))
  list.append(held, list.flatten(more))
}

/// The text of the file of the topic `name` in the folder `topics`: its roots
/// and `[tables]` as they are, then the client's rows those need that the base
/// does not hold.
pub fn make_topic(
  client client: Client,
  base base: String,
  topics topics: String,
  name name: String,
) -> Result(String, Refusal) {
  let path = topics <> "/" <> name <> ".tsv"
  use every <- result.try(read_topics(topics))
  use topic <- result.try(
    list.find(every, fn(topic) { topic.path == path })
    |> result.replace_error(TopicMissing(path)),
  )
  let Client(folder:, digests:) = client
  let #(entries, _, _) = context()
  use roots <- result.try(topic_roots(topic))
  use named <- result.try(section(topic, tables_section, parse_whole))
  use _ <- result.try(
    check_loaded(list.append(list.map(roots, fn(root) { root.table }), named)),
  )
  // A named table's rows are those every root reaches, the base's and each
  // topic's, so no other file has to change.
  use closed <- result.try(case named {
    [] -> Ok(dict.new())
    _ -> {
      use all <- result.try(roots_of(base:, topics: every))
      closure(digests:, roots: pairs(all))
    }
  })
  let brought =
    list.flat_map(named, fn(table) {
      set.to_list(result.unwrap(dict.get(closed, table), set.new()))
      |> list.map(fn(id) { #(table, id) })
    })
  use selected <- result.try(walk(
    queue: list.append(pairs(roots), brought),
    selected: dict.new(),
    digests:,
  ))
  use made <- result.try(
    list.try_map(entries, fn(entry) {
      let schema = store.schema(entry)
      use held <- result.try(table_files(schema:, base:, topics: []))
      use rows <- result.try(
        parse_files(schema:, files: held) |> result.map_error(Rows),
      )
      let ids =
        set.difference(
          result.unwrap(dict.get(selected, schema.table), set.new()),
          set.from_list(list.map(rows, id_of)),
        )
      let empty_but_named = held == [] && list.contains(named, schema.table)
      case !set.is_empty(ids) || empty_but_named {
        True -> {
          use #(_, read) <- result.map(read_table(entry, folder))
          Some(#(schema.table, table_text(read, ids)))
        }
        // A table with no base file is another topic's to hold, or no file's.
        False ->
          case
            held == []
            && !list.any(every, fn(other) {
              other.path != path && dict.has_key(other.sections, schema.table)
            })
          {
            True -> Error(NoFileHolds(schema.table))
            False -> Ok(None)
          }
      }
    }),
  )
  use base_whole <- result.try(base_lines(base, whole_file))
  use base_stale <- result.map(base_lines(base, stale_file))
  let whole =
    set.to_list(set.from_list(named))
    |> list.filter(fn(table) {
      !set.contains(base_whole, table)
      && result.map(dict.get(digests, table), fn(digest) { digest.whole })
      == Ok(True)
    })
  let stale =
    stale_of(digests, selected)
    |> list.filter(fn(entry) { !set.contains(base_stale, stale_line(entry)) })
  let written = fn(name) {
    case dict.get(topic.sections, name) {
      Ok(text) -> [#(name, text)]
      Error(Nil) -> []
    }
  }
  list.flatten([
    written(roots_section),
    written(tables_section),
    case whole {
      [] -> []
      _ -> [#(whole_file, whole_text(whole))]
    },
    case stale {
      [] -> []
      _ -> [#(stale_file, stale_text(stale))]
    },
    option.values(made),
  ])
  |> list.map(fn(pair) { "[" <> pair.0 <> "]\n" <> pair.1 })
  |> string.concat
}

/// Writes a topic's file into the folder, and the folder's notice.
pub fn store_topic(
  topics topics: String,
  name name: String,
  text text: String,
) -> Result(Nil, Refusal) {
  use _ <- result.try(write_file(topics <> "/" <> name <> ".tsv", text))
  write_file(
    topics <> "/NOTICE",
    notice("gleam run -m tools/fixture_rows -- <topic>"),
  )
}

// ------------------------------------------------------------ differences

/// How a made text differs from the kept one in a row.
pub type Change {
  /// The made text holds a row the kept one lacks.
  Added
  /// The kept text holds a row the made one lacks.
  Removed
  /// Both hold the row, with different cells.
  Changed
}

/// A row that differs between the kept and the made text of a file.
/// The header is named `header`.
pub type Difference {
  Difference(file: String, row: String, change: Change)
}

/// What a difference says, with the fix.
pub fn describe_difference(difference: Difference) -> String {
  let change = case difference.change {
    Added -> "added"
    Removed -> "removed"
    Changed -> "changed"
  }
  difference.file
  <> " "
  <> difference.row
  <> " would be "
  <> change
  <> " by the generator; "
  <> fix(difference)
  <> ", and commit"
}

/// What makes a difference go. A row a file holds is named with that file: a
/// topic's section as `path [name]`, the base's by its path. A row to add is
/// named by its table, `stale` or `whole`.
fn fix(difference: Difference) -> String {
  let Difference(file:, row:, change:) = difference
  case change, string.split_once(file, " [") {
    Added, _ -> {
      // A line of `stale` or `whole` starts with the table that brings it.
      let table = case file == stale_file || file == whole_file {
        True -> result.unwrap(list.first(string.split(row, " ")), row)
        False -> file
      }
      "name "
      <> table
      <> " under [tables] in your topic's file, unless its roots reach the row, and run `gleam run -m tools/fixture_rows -- <topic>`"
    }
    _, Ok(#(path, _)) -> {
      let name =
        string.split(path, "/")
        |> list.last
        |> result.unwrap(path)
        |> string.replace(".tsv", "")
      "run `gleam run -m tools/fixture_rows -- " <> name <> "`"
    }
    _, Error(Nil) ->
      "make the base again with `gleam run -m tools/fixture_rows`"
  }
}

/// The header of a file's text and its lines by their first cells.
type Keyed =
  #(String, Dict(String, String))

fn keyed(text: String, key_columns: Int) -> Keyed {
  case string.split(text, "\n") |> list.filter(fn(line) { line != "" }) {
    [header, ..lines] -> #(
      header,
      list.map(lines, fn(line) {
        #(
          string.split(line, "\t")
            |> list.take(key_columns)
            |> string.join(" "),
          line,
        )
      })
        |> dict.from_list,
    )
    [] -> #("", dict.new())
  }
}

/// The rows that differ between the kept text of a file and the text made from the
/// client's tables, by the first `key_columns` cells of a row.
pub fn differences(
  file file: String,
  committed committed: String,
  regenerated regenerated: String,
  key_columns key_columns: Int,
) -> List(Difference) {
  compare(file, keyed(committed, key_columns), keyed(regenerated, key_columns))
}

fn compare(
  file: String,
  committed: Keyed,
  regenerated: Keyed,
) -> List(Difference) {
  let #(old_header, old) = committed
  let #(new_header, new) = regenerated
  let header = case old_header == new_header {
    True -> []
    False -> [Difference(file:, row: "header", change: Changed)]
  }
  let rows =
    list.unique(list.append(dict.keys(old), dict.keys(new)))
    |> list.sort(string.compare)
    |> list.filter_map(fn(row) {
      case dict.get(old, row), dict.get(new, row) {
        Ok(a), Ok(b) if a == b -> Error(Nil)
        Ok(_), Ok(_) -> Ok(Difference(file:, row:, change: Changed))
        Ok(_), Error(Nil) -> Ok(Difference(file:, row:, change: Removed))
        Error(Nil), _ -> Ok(Difference(file:, row:, change: Added))
      }
    })
  list.append(header, rows)
}

/// The rows that differ between the files that hold `file` (`held_files`), read
/// as one, and the text made of it. Each file is compared by its own rows, so
/// the made text is read once however many files there are.
fn held_differences(
  base base: String,
  file file: String,
  topics topics: List(Topic),
  section name: String,
  made made: String,
  key_columns key_columns: Int,
) -> Result(List(Difference), Refusal) {
  use held <- result.map(held_files(base:, file:, topics:, section: name))
  let #(header, rows) = keyed(made, key_columns)
  let files =
    list.map(held, fn(pair) {
      let #(path, text) = pair
      let label = case path == base <> "/" <> file <> ".tsv" {
        True -> path
        False -> path <> " [" <> name <> "]"
      }
      #(label, keyed(text, key_columns))
    })
  let kept =
    list.flat_map(files, fn(pair) {
      let #(label, committed) = pair
      compare(label, committed, #(
        header,
        dict.take(rows, dict.keys(committed.1)),
      ))
    })
  let unheld =
    list.fold(files, rows, fn(unheld, pair) {
      dict.drop(unheld, dict.keys(pair.1.1))
    })
  let added =
    dict.keys(unheld)
    |> list.sort(string.compare)
    |> list.map(Difference(file: name, row: _, change: Added))
  case files {
    [] -> [Difference(file: name, row: "header", change: Added), ..added]
    _ -> list.append(kept, added)
  }
}

/// The rows that differ between what the base and the topics hold together, as a
/// reader joins them, and what the generator makes for all their roots. A row in
/// one topic that only another topic's roots reach is not a difference.
pub fn joined_differences(
  client client: Client,
  base base: String,
  topics topics: String,
) -> Result(List(Difference), Refusal) {
  use topics <- result.try(read_topics(topics))
  use roots <- result.try(roots_of(base:, topics:))
  use fixture <- result.try(generate_from(client:, roots:))
  list.map(made_tables(fixture), fn(made) {
    let #(table, file, text) = made
    #(file, table, text, 1)
  })
  |> list.append([
    #(stale_file, stale_file, fixture.stale, 4),
    #(whole_file, whole_file, fixture.whole, 1),
  ])
  |> list.try_map(fn(entry) {
    let #(file, name, made, key_columns) = entry
    held_differences(base:, file:, topics:, section: name, made:, key_columns:)
  })
  |> result.map(list.flatten)
}

/// The names of the tables the server loads, in the order of its entries, with
/// the file name each is kept under, without its extension.
pub fn files() -> List(#(String, String)) {
  list.append(server_table.entries(), server_table.content_entries())
  |> list.map(fn(entry) {
    let schema = store.schema(entry)
    #(schema.table, schema.file)
  })
}

/// The text that says what the files of a folder are.
fn notice(command: String) -> String {
  "These files are rows copied unchanged from the WildStar client's game tables.
Run `" <> command <> "` to make them again.
"
}

/// The name, file name and made text of each table the fixture holds, in the
/// order of `files()`.
fn made_tables(fixture: Fixture) -> List(#(String, String, String)) {
  list.filter_map(files(), fn(pair) {
    let #(table, file) = pair
    dict.get(fixture.tables, table)
    |> result.map(fn(text) { #(table, file, text) })
  })
}

/// The base made from its own roots, without the tables it has no file of and a
/// topic holds, and without their lines of the stale references and of the
/// tables that go in whole.
pub fn base_of(
  client client: Client,
  base base: String,
  topics topics: String,
) -> Result(Fixture, Refusal) {
  use topics <- result.try(read_topics(topics))
  use roots <- result.try(roots_of(base:, topics: []))
  use fixture <- result.try(generate_from(client:, roots:))
  use brought <- result.map(
    list.try_map(files(), fn(pair) {
      let #(table, file) = pair
      let held =
        list.any(topics, fn(topic) { dict.has_key(topic.sections, table) })
      use kept <- result.map(read_if_present(base <> "/" <> file <> ".tsv"))
      case kept, held {
        None, True -> Ok(table)
        None, False | Some(_), _ -> Error(Nil)
      }
    })
    |> result.map(result.values),
  )
  let without = fn(text) {
    string.split(text, "\n")
    |> list.filter(fn(line) {
      let table = string.split(line, "\t") |> list.first |> result.unwrap("")
      !list.contains(brought, table)
    })
    |> string.join("\n")
  }
  Fixture(
    tables: dict.drop(fixture.tables, brought),
    stale: without(fixture.stale),
    whole: without(fixture.whole),
  )
}

/// Writes one file of the fixture.
fn write_file(path: String, text: String) -> Result(Nil, Refusal) {
  simplifile.write(path, text)
  |> result.map_error(fn(error) {
    FileFailed(path:, reason: simplifile.describe_error(error))
  })
}

/// Writes the fixture's files into the folder.
pub fn write(fixture: Fixture, folder: String) -> Result(Nil, Refusal) {
  use _ <- result.try(
    simplifile.create_directory_all(folder)
    |> result.map_error(fn(error) {
      FileFailed(path: folder, reason: simplifile.describe_error(error))
    }),
  )
  use _ <- result.try(
    list.try_each(made_tables(fixture), fn(made) {
      let #(_, file, text) = made
      write_file(folder <> "/" <> file <> ".tsv", text)
    }),
  )
  use _ <- result.try(write_file(
    folder <> "/" <> stale_file <> ".tsv",
    fixture.stale,
  ))
  use _ <- result.try(write_file(
    folder <> "/" <> whole_file <> ".tsv",
    fixture.whole,
  ))
  write_file(folder <> "/NOTICE", notice("gleam run -m tools/fixture_rows"))
}

/// Makes the base's files again from its roots and the client's tables.
fn make_base() -> Result(Nil, Refusal) {
  use client <- result.try(client(table_folder.path()))
  use fixture <- result.try(base_of(
    client:,
    base: fixture_folder,
    topics: topics_folder,
  ))
  use _ <- result.map(write(fixture, fixture_folder))
  list.each(made_tables(fixture), fn(made) {
    let #(_, file, text) = made
    io.println(
      file
      <> ".tsv "
      <> int.to_string(list.length(string.split(text, "\n")) - 2)
      <> " rows, "
      <> int.to_string(string.length(text))
      <> " bytes",
    )
  })
}

/// Fills the file of the topic `name` with the rows its roots need.
fn write_topic(name: String) -> Result(Nil, Refusal) {
  use client <- result.try(client(table_folder.path()))
  use text <- result.try(make_topic(
    client:,
    base: fixture_folder,
    topics: topics_folder,
    name:,
  ))
  use _ <- result.map(store_topic(topics: topics_folder, name:, text:))
  io.println(
    topics_folder
    <> "/"
    <> name
    <> ".tsv "
    <> int.to_string(string.length(text))
    <> " bytes",
  )
}

/// With no argument makes the base again; with a topic's name makes that
/// topic's file.
pub fn main() -> Nil {
  let outcome = case argv.load().arguments {
    [] -> make_base()
    [name] -> write_topic(name)
    _ -> Error(Usage)
  }
  case outcome {
    Ok(Nil) -> Nil
    Error(refusal) -> {
      io.println_error(describe(refusal))
      dev_exit.halt(1)
    }
  }
}
