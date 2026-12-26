//// Ranks the messages the client sent in recorded sittings that the server
//// does not handle, most frequent first, to choose what to build next:
////
//// ```
//// gleam run -m tools/unhandled_ranking -- <folder>...
//// ```
////
//// Each folder is a sitting's (`~/.genesis-prime/sittings/<date>-<topic>`) or a
//// committed session's. Each line is: how many times the client sent the
//// message across the folders, its opcode, its system's group, and its name in
//// the schema or `no decoder`.
////
//// ```
//// folders ─▶ recording_dump.read_folders (load, read_connections) ─▶ the client's messages
////         ─▶ those whose id no rule names (coverage/engine.handled_client_message_ids)
////         ─▶ counted by id ─▶ lines, most first
//// ```
////
//// - **Unhandled** is the coverage measure's reading: an id no rule names, which
////   the server logs as unhandled wherever it arrives. A carrier is handled, and
////   the message inside it is counted on its own.
//// - **The group** is the system of the roadmap the message belongs to
////   (`groups`), for a message whose sender the client's code names; any
////   other prints `no group`.
//// - A file that does not read, or a connection whose bytes stop reading, is
////   named on standard error, and the messages read before it are counted.
//// - A recording still being written (no closing line yet, its last line
////   perhaps cut) is read up to its last whole line, counted, and named on
////   standard error as having no closing line yet.
////
//// Each folder is read and counted before the next loads, and the counts of the
//// folders are added. A server message is not decoded: only the client's are
//// counted.
////
//// It exits with 2 when no folder is given and 1 when no recording reads.

import argv
import genesis_prime/data/message/client_message
import genesis_prime/platform/socket/frame
import gleam/dict.{type Dict}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/set
import gleam/string
import tools/coverage/engine
import tools/dev_exit
import tools/recorded_message.{type Opened, ClientToServer}
import tools/recording_dump

/// One message the server does not handle: its number, how many times the
/// client sent it, and its name in the schema when it has one.
type Unhandled {
  Unhandled(message_id: Int, count: Int, name: Option(String))
}

/// What `rank` makes of some folders.
pub type Ranking {
  Ranking(lines: List(String), problems: List(String), read: Bool)
}

/// Prints the ranking of the folders the arguments name.
pub fn main() -> Nil {
  case argv.load().arguments {
    [] -> {
      io.println_error(
        "usage: gleam run -m tools/unhandled_ranking -- <folder>...",
      )
      dev_exit.halt(2)
    }
    folders -> {
      let ranking = rank(folders)
      list.each(ranking.problems, io.println_error)
      case ranking.read {
        False -> dev_exit.halt(1)
        True -> list.each(ranking.lines, io.println)
      }
    }
  }
}

/// No server message is decoded: the ranking counts the client's.
fn no_server(_message_id: Int) -> Bool {
  False
}

/// The ranking of the folders: the printed lines of the client's messages no
/// rule names, most frequent first and by opcode among equals, the counts of
/// the folders added; the sentences for each file that did not read, each
/// connection whose bytes stopped reading and each connection that has no
/// closing line yet; and whether any connection read.
pub fn rank(folders: List(String)) -> Ranking {
  let read =
    recording_dump.read_folders(
      folders,
      decode_server: no_server,
      summary: counted,
    )
  Ranking(
    lines: list.map(read.folders, fn(folder) { folder.1 })
      |> list.fold(dict.new(), merged)
      |> ranked,
    problems: read.problems,
    read: read.read,
  )
}

/// The messages of a folder's connections that no rule names, counted by id.
fn counted(opened: List(List(Opened))) -> Dict(Int, Unhandled) {
  let handled = set.from_list(engine.handled_client_message_ids())
  list.flatten(opened)
  |> list.filter(fn(opened) {
    opened.direction == ClientToServer
    && !set.contains(handled, opened.message_id)
  })
  |> list.fold(dict.new(), count)
}

/// The counts of two folders added.
fn merged(
  first: Dict(Int, Unhandled),
  second: Dict(Int, Unhandled),
) -> Dict(Int, Unhandled) {
  dict.combine(first, second, fn(first, second) {
    Unhandled(..first, count: first.count + second.count)
  })
}

/// The printed lines of the counts, most frequent first and by opcode among
/// equals.
fn ranked(counted: Dict(Int, Unhandled)) -> List(String) {
  dict.values(counted)
  |> list.sort(fn(first, second) {
    int.compare(second.count, first.count)
    |> order.break_tie(int.compare(first.message_id, second.message_id))
  })
  |> list.map(line)
}

fn count(
  counted: Dict(Int, Unhandled),
  opened: Opened,
) -> Dict(Int, Unhandled) {
  let name = case opened.reading {
    recorded_message.ClientSent(message:) -> Some(client_message.name(message))
    recorded_message.ServerSent(..)
    | recorded_message.Undecoded
    | recorded_message.WithoutDecoder
    | recorded_message.Malformed(..) -> None
  }
  dict.upsert(counted, opened.message_id, fn(found) {
    case found {
      Some(found) -> Unhandled(..found, count: found.count + 1)
      None -> Unhandled(message_id: opened.message_id, count: 1, name:)
    }
  })
}

/// The printed line of a ranked message.
fn line(unhandled: Unhandled) -> String {
  string.join(
    [
      string.pad_start(int.to_string(unhandled.count), 7, " "),
      frame.message_text(message_id: unhandled.message_id),
      option.unwrap(group_of(unhandled.message_id), "no group"),
      option.unwrap(unhandled.name, "no decoder"),
    ],
    "  ",
  )
}

/// The system of the roadmap a client message belongs to.
fn group_of(message_id: Int) -> Option(String) {
  list.key_find(groups, message_id) |> option.from_result
}

/// Each message id whose sender the client's code names, with its system's
/// group: the roadmap's systems by number and name, or the client's feature
/// for a message no system holds.
const groups = [
  // The answer to 0x0636, which hands the player its unit on entering the
  // world (opcode.0x635).
  #(0x0635, "1 log in, enter world, move"),
  // Sent by the cast of a creature's activate spell (0x14039c430).
  #(0x0097, "7 quests, zones, prerequisites"),
  // Sent by the store's code with the computer's time zone (0x140450970).
  #(0x0825, "the store: no roadmap system"),
]
