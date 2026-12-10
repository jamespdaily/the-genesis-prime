//// Joins each target message the client sent in recorded sittings (0x0185: the
//// body is the unit id the player targets, 0 clears the target) to the Creature2
//// row of the unit it names, and counts the sends by what the row's
//// `uiFlags` says:
////
//// ```
//// gleam run -m tools/target_join -- <folder>...
//// ```
////
//// The client's SetPlayerTarget (0x14055b0e0) returns without storing a target
//// or sending 0x0185 for a unit whose word 0x28, the row's `uiFlags`, has bit
//// 0x4000, so no recording may hold a send at such a unit. A send that does
//// disproves that reading.
////
//// ```
//// folders ─▶ recording_dump.load ─▶ recording_dump.read_connections ─▶ each connection's messages
////         ─▶ the units it was told of (0x0262 creates, 0x0355 destroys) ─▶ each 0x0185 joined to its unit
////         ─▶ the Creature2 row's uiFlags ─▶ counted by class, per folder
//// ```
////
//// - **The join** is per connection: unit ids restart at each world entry and
////   belong to the connection that was told them. The latest create of a unit id
////   is the one a send is joined to, a destroy removes the unit, and a create of
////   another unit leaves the rest as it is.
//// - **A create with a Creature2 id** is a creature, static, door, mailbox, bind
////   point or portal unit (`schema.toml`); a player or a ghost has none.
//// - **The counts** are messages, printed for each folder and, for several
////   folders, for all of them, one line per class that has any.
//// - It exits with 1 when any send is at a flagged unit, 2 when no folder is
////   given, 3 when no recording reads or the client's Creature2 table does not
////   load, and 0 otherwise. A file that does not read, or a connection whose
////   bytes stop reading, is named on standard error.

import argv
import genesis_prime/data/message/server_message.{type ServerMessage}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store
import gleam/dict.{type Dict}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import tools/dev_exit
import tools/recorded_message.{type Opened, ClientToServer, ServerSent}
import tools/recording_dump
import tools/table_folder

/// The message number of the client's target message.
const target_message_id = 0x0185

/// The bit of a Creature2 row's `uiFlags` that SetPlayerTarget refuses a target for.
const untargetable_bit = 0x4000

/// What one target message names.
pub type Class {
  /// The body is 0: the client clears its target.
  Clear
  /// A unit created with a Creature2 id whose row has no 0x4000 in its `uiFlags`.
  NotFlagged
  /// A unit created with a Creature2 id whose row has 0x4000 in its `uiFlags`.
  Flagged
  /// A unit whose create holds no Creature2 id: a player or a ghost.
  NoCreatureId
  /// A unit the connection never created, or created and destroyed.
  NoCreate
  /// A unit created with a Creature2 id the table has no row for.
  NoRow
  /// A body that is not the 4 bytes of a unit id.
  Malformed
}

/// What the run printed and how it ends.
pub type Outcome {
  Outcome(status: Int, lines: List(String), problems: List(String))
}

/// Prints the join over the folders the arguments name.
pub fn main() -> Nil {
  let folder = table_folder.path()
  let tables =
    store.read(
      from: folder,
      entries: [creature2.entry()],
      requirements: [],
      derivations: [],
    )
  let outcome = case tables {
    Ok(tables) -> run(argv.load().arguments, flags: flags_of(tables))
    Error(error) ->
      Outcome(status: 3, lines: [], problems: [
        "the client's Creature2 table did not load from "
        <> folder
        <> ": "
        <> store.describe(error)
        <> "; run python3.13 -I scripts/setup/extract_tables.py",
      ])
  }
  list.each(outcome.problems, io.println_error)
  list.each(outcome.lines, io.println)
  dev_exit.halt(outcome.status)
}

/// The `uiFlags` of a Creature2 id in the tables, `Error(Nil)` for an id with
/// no row.
fn flags_of(tables: store.Tables) -> fn(Int) -> Result(Int, Nil) {
  fn(creature_id) {
    creature2.get(tables:, id: id.Creature2Id(creature_id))
    |> result.map(fn(row) { row.ui_flags })
  }
}

/// The lines, problems and status of the run over the folders the arguments
/// name, with the `uiFlags` of a Creature2 id (`Error(Nil)` for an id with no
/// row).
pub fn run(
  arguments: List(String),
  flags flags: fn(Int) -> Result(Int, Nil),
) -> Outcome {
  case arguments {
    [] ->
      Outcome(status: 2, lines: [], problems: [
        "usage: gleam run -m tools/target_join -- <folder>...",
      ])
    folders -> {
      let loaded = list.map(folders, recording_dump.load)
      let unread =
        list.flat_map(loaded, fn(loaded) { loaded.1 })
        |> list.map(recording_dump.describe_unread)
      let joined =
        list.map(list.zip(folders, loaded), fn(folder) {
          let #(name, #(connections, _)) = folder
          let #(opened, problems) = recording_dump.read_connections(connections)
          #(name, join(opened, flags:), problems)
        })
      let problems =
        list.append(unread, list.flat_map(joined, fn(joined) { joined.2 }))
      case list.flat_map(loaded, fn(loaded) { loaded.0 }) {
        [] ->
          Outcome(status: 3, lines: [], problems: [
            "no recording read from " <> string.join(folders, ", "),
            ..problems
          ])
        _ -> {
          let counted = list.map(joined, fn(joined) { #(joined.0, joined.1) })
          let all = list.flat_map(counted, fn(counted) { counted.1 })
          let scopes = case counted {
            [_] -> counted
            _ -> list.append(counted, [#("all folders", all)])
          }
          Outcome(
            status: case list.contains(all, Flagged) {
              True -> 1
              False -> 0
            },
            lines: list.flat_map(scopes, counts),
            problems:,
          )
        }
      }
    }
  }
}

/// The printed lines of one scope: a line for each class that has a send.
fn counts(scope: #(String, List(Class))) -> List(String) {
  let #(name, classes) = scope
  list.filter_map(all_classes, fn(class) {
    case list.count(classes, fn(found) { found == class }) {
      0 -> Error(Nil)
      count ->
        Ok(
          name
          <> "  "
          <> class_text(class)
          <> "  messages: "
          <> int.to_string(count),
        )
    }
  })
}

/// Every class, in the order they print.
const all_classes = [
  Clear,
  NotFlagged,
  Flagged,
  NoCreatureId,
  NoCreate,
  NoRow,
  Malformed,
]

/// The words a class prints as.
pub fn class_text(class: Class) -> String {
  case class {
    Clear -> "clear"
    NotFlagged -> "not flagged"
    Flagged -> "flagged"
    NoCreatureId -> "no creature_id"
    NoCreate -> "no create"
    NoRow -> "no row"
    Malformed -> "malformed"
  }
}

/// The class of each target message across the connections, in order, from
/// each connection's messages and the `uiFlags` of a Creature2 id
/// (`Error(Nil)` for an id with no row). Each connection is joined to its own
/// creates.
pub fn join(
  connections: List(List(Opened)),
  flags flags: fn(Int) -> Result(Int, Nil),
) -> List(Class) {
  list.flat_map(connections, fn(opened) { connection_classes(opened, flags:) })
}

/// What a connection was told of a unit: its Creature2 id, `None` for a unit
/// with none.
type Units =
  Dict(Int, Option(Int))

fn connection_classes(
  opened: List(Opened),
  flags flags: fn(Int) -> Result(Int, Nil),
) -> List(Class) {
  let #(_, classes) =
    list.fold(opened, #(dict.new(), []), fn(state, opened) {
      let #(units, classes) = state
      case opened.reading, opened.direction, opened.message_id {
        ServerSent(message:), _, _ -> #(told(units, message), classes)
        _, ClientToServer, id if id == target_message_id -> #(units, [
          target_class(opened.body, units:, flags:),
          ..classes
        ])
        _, _, _ -> state
      }
    })
  list.reverse(classes)
}

/// The units after the server's message: a create sets its unit, a destroy
/// removes it.
fn told(units: Units, message: ServerMessage) -> Units {
  case message {
    server_message.UnitCreateCreature(message) ->
      dict.insert(units, message.unit_id, Some(message.creature_id))
    server_message.UnitCreateStatic(message) ->
      dict.insert(units, message.unit_id, Some(message.creature_id))
    server_message.UnitCreateDoor(message) ->
      dict.insert(units, message.unit_id, Some(message.creature_id))
    server_message.UnitCreateMailbox(message) ->
      dict.insert(units, message.unit_id, Some(message.creature_id))
    server_message.UnitCreateBindPoint(message) ->
      dict.insert(units, message.unit_id, Some(message.creature_id))
    server_message.UnitCreatePortal(message) ->
      dict.insert(units, message.unit_id, Some(message.creature_id))
    server_message.UnitCreatePlayer(message) ->
      dict.insert(units, message.unit_id, None)
    server_message.UnitCreateGhost(message) ->
      dict.insert(units, message.unit_id, None)
    server_message.UnitDestroyed(message) -> dict.delete(units, message.unit_id)
    _ -> units
  }
}

fn target_class(
  body: BitArray,
  units units: Units,
  flags flags: fn(Int) -> Result(Int, Nil),
) -> Class {
  case body {
    <<0:32-little>> -> Clear
    <<unit_id:32-little>> ->
      case dict.get(units, unit_id) {
        Error(Nil) -> NoCreate
        Ok(None) -> NoCreatureId
        Ok(Some(creature_id)) ->
          case flags(creature_id) {
            Error(Nil) -> NoRow
            Ok(ui_flags) ->
              case int.bitwise_and(ui_flags, untargetable_bit) {
                0 -> NotFlagged
                _ -> Flagged
              }
          }
      }
    _ -> Malformed
  }
}
