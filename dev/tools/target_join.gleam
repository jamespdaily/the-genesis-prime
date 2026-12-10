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
//// 0x4000 (`combatant.refused_as_target`), so no recording may hold a send at
//// such a unit. A send that does disproves that reading.
////
//// ```
//// folders ─▶ recording_dump.read_folders, one folder at a time ─▶ each connection's messages
////         ─▶ the units it was told of (0x0262 creates, 0x0355 destroys) ─▶ each 0x0185 joined to its unit
////         ─▶ the Creature2 row ─▶ combatant.refused_as_target ─▶ counted by class, per folder
//// ```
////
//// - **The join** is per connection: unit ids restart at each world entry and
////   belong to the connection that was told them. The latest create of a unit id
////   is the one a send is joined to, a destroy removes the unit, and a create of
////   another unit leaves the rest as it is.
//// - **A create with a Creature2 id** is a creature, static, door, mailbox, bind
////   point or portal unit (`schema.toml`); a player or a ghost has none.
//// - **The counts** are messages, printed for each folder and, for several
////   folders, for all of them: the total, then one line per class that has any.
//// - **Only the units' messages are decoded** (the creates and the destroy);
////   every other message of the server is kept as bytes.
//// - It exits with 1 when any send is at a flagged unit, 2 when no folder is
////   given, 3 when no target message is read or the client's Creature2 table
////   does not load, and 0 otherwise, so a 0 is a read of sends none of which
////   is at a flagged unit. A file that does not read, or a connection whose
////   bytes stop reading, is named on standard error.

import argv
import genesis_prime/data/message/server_message.{type ServerMessage}
import genesis_prime/data/message/unit_create_creature
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/combatant
import gleam/dict.{type Dict}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import tools/dev_exit
import tools/recorded_message.{type Opened, ClientToServer, ServerSent}
import tools/recording_dump
import tools/table_folder

/// The message number of the client's target message.
const target_message_id = 0x0185

/// What one target message names.
pub type Class {
  /// The body is 0: the client clears its target.
  Clear
  /// A unit created with a Creature2 id whose row the client takes as a target.
  NotFlagged
  /// A unit created with a Creature2 id whose row the client refuses as a
  /// target (`combatant.refused_as_target`).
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
  let outcome = case
    store.read_without_digest(folder:, entries: [creature2.entry()])
  {
    Ok(tables) ->
      run(argv.load().arguments, row: fn(creature_id) {
        creature2.get(tables:, id: id.Creature2Id(creature_id))
      })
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

/// The lines, problems and status of the run over the folders the arguments
/// name, with the Creature2 row of an id (`Error(Nil)` for an id with no row).
pub fn run(
  arguments: List(String),
  row row: fn(Int) -> Result(Creature2, Nil),
) -> Outcome {
  case arguments {
    [] ->
      Outcome(status: 2, lines: [], problems: [
        "usage: gleam run -m tools/target_join -- <folder>...",
      ])
    folders -> {
      let read =
        recording_dump.read_folders(
          folders,
          decode_server: tells_of_units,
          summary: fn(opened) { join(opened, row:) },
        )
      let all =
        list.fold(read.folders, dict.new(), fn(all, folder) {
          dict.combine(all, folder.1, int.add)
        })
      let scopes = case read.folders {
        [_] -> read.folders
        _ -> list.append(read.folders, [#("all folders", all)])
      }
      let #(status, problems) = case total(all), dict.has_key(all, Flagged) {
        0, _ -> #(3, [
          "no target message read from " <> string.join(folders, ", "),
          ..read.problems
        ])
        _, True -> #(1, read.problems)
        _, False -> #(0, read.problems)
      }
      Outcome(status:, lines: list.flat_map(scopes, counts), problems:)
    }
  }
}

/// Whether a server message is read: the creates of a unit and its destroy.
fn tells_of_units(message_id: Int) -> Bool {
  message_id == unit_create_creature.message_id
  || message_id == unit_destroyed.message_id
}

/// The number of target messages counted.
fn total(counted: Dict(Class, Int)) -> Int {
  list.fold(dict.values(counted), 0, int.add)
}

/// The printed lines of one scope: its total, then a line for each class that
/// has a send, in print order.
fn counts(scope: #(String, Dict(Class, Int))) -> List(String) {
  let #(name, counted) = scope
  let line = fn(words: String, count: Int) {
    name <> "  " <> words <> "  messages: " <> int.to_string(count)
  }
  let classes =
    dict.to_list(counted)
    |> list.sort(fn(first, second) {
      int.compare(label(first.0).0, label(second.0).0)
    })
    |> list.map(fn(class) { line(label(class.0).1, class.1) })
  [line("total", total(counted)), ..classes]
}

/// Where a class prints among the others, and the words it prints as.
fn label(class: Class) -> #(Int, String) {
  case class {
    Clear -> #(1, "clear")
    NotFlagged -> #(2, "not flagged")
    Flagged -> #(3, "flagged")
    NoCreatureId -> #(4, "no creature_id")
    NoCreate -> #(5, "no create")
    NoRow -> #(6, "no row")
    Malformed -> #(7, "malformed")
  }
}

/// How many target messages of each class there are across the connections,
/// from each connection's messages and the Creature2 row of an id
/// (`Error(Nil)` for an id with no row). Each connection is joined to its own
/// creates.
pub fn join(
  connections: List(List(Opened)),
  row row: fn(Int) -> Result(Creature2, Nil),
) -> Dict(Class, Int) {
  list.fold(connections, dict.new(), fn(all, opened) {
    dict.combine(all, connection_counts(opened, row:), int.add)
  })
}

/// What a connection was told of a unit: its Creature2 id, `None` for a unit
/// with none.
type Units =
  Dict(Int, Option(Int))

fn connection_counts(
  opened: List(Opened),
  row row: fn(Int) -> Result(Creature2, Nil),
) -> Dict(Class, Int) {
  let #(_, counted) =
    list.fold(opened, #(dict.new(), dict.new()), fn(state, opened) {
      let #(units, counted) = state
      case opened.reading, opened.direction, opened.message_id {
        ServerSent(message:), _, _ -> #(told(units, message), counted)
        _, ClientToServer, id if id == target_message_id -> #(
          units,
          dict.upsert(
            counted,
            target_class(opened.body, units:, row:),
            fn(found) { option.unwrap(found, 0) + 1 },
          ),
        )
        _, _, _ -> state
      }
    })
  counted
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

/// The class of a target message's body.
fn target_class(
  body: BitArray,
  units units: Units,
  row row: fn(Int) -> Result(Creature2, Nil),
) -> Class {
  case body {
    <<0:32-little>> -> Clear
    <<unit_id:32-little>> ->
      case dict.get(units, unit_id) {
        Error(Nil) -> NoCreate
        Ok(None) -> NoCreatureId
        Ok(Some(creature_id)) -> row_class(row(creature_id))
      }
    _ -> Malformed
  }
}

/// The class of a unit made from a Creature2 row the table may lack.
fn row_class(found: Result(Creature2, Nil)) -> Class {
  case found {
    Error(Nil) -> NoRow
    Ok(creature) ->
      case combatant.refused_as_target(creature:) {
        True -> Flagged
        False -> NotFlagged
      }
  }
}
