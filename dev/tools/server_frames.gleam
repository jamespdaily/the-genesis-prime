//// Lists the frames the server wrote in recorded sittings, one line each, for
//// the client's own reader to judge them
//// (`.claude/skills/decoding-the-client/scripts/frame_sweep.py`):
////
//// ```
//// gleam run -m tools/server_frames -- <folder>... > frames.tsv
//// python3 -I .../frame_sweep.py frames.tsv     # under $GENESIS_ORACLE_PYTHON
//// ```
////
//// Each folder is a sitting's (`~/.genesis-prime/sittings/<date>-<topic>`) or a
//// committed session's. Each line is, separated by tabs: the folder as given,
//// the connection's file, the line of the recording whose write held the frame's
//// last byte (from 1, the header being 0), the depth the frame travelled at
//// (tools/recorded_message: 0 as it crossed the wire, 1 inside the server's
//// wrapper), its message number as the log writes it, and its body in lower-case
//// hex. A frame is listed once; the wrapper (0x0076 or 0x03DC) is not a frame of
//// its own, the message inside it is. A frame the client sent is not listed.
////
//// ```
//// folders ─▶ recording_dump.load ─▶ refused_build ─▶ read_connections ─▶ lines
//// ```
////
//// - **The client build.** A folder whose recordings were made for another
////   client build than the one the server is written for
////   (`client_archive.target_build`) is named on standard error and not listed: its
////   bytes are not the bytes of that build's client (the client checks the same
////   number, 0x140037b70). The exe the oracle runs is not checked against it.
//// - A file that does not read, a connection whose bytes stop reading (a frame
////   the frame reader or its wrapper refuses, or bytes left over in a recording
////   that is closed) and a recording with no closing line yet are named on
////   standard error as `recording_dump` names them, and the frames before them
////   are listed. The first two fail the folder, for the frames after them are
////   not listed; a recording with no closing line yet does not, for a sitting
////   in progress is read up to its last whole line.
////
//// Each folder is read and printed before the next loads. It exits with 2 when
//// no folder is given, and with 1 when a folder failed: it was refused for its
//// build, no recording read, a file did not read or a connection stopped.

import argv
import genesis_prime/platform/client_archive
import genesis_prime/platform/recording/wire_recording.{type Recording}
import genesis_prime/platform/socket/frame
import gleam/bit_array
import gleam/int
import gleam/io
import gleam/list
import gleam/pair
import gleam/string
import tools/dev_exit
import tools/recorded_message.{type Opened, ServerToClient}
import tools/recording_dump

/// A recording made for another client build than the one the server is
/// written for.
pub type Refusal {
  ClientBuildDiffers(file: String, recorded: Int, current: Int)
}

/// Lists the frames of the folders the arguments name.
pub fn main() -> Nil {
  case argv.load().arguments {
    [] -> {
      io.println_error("usage: gleam run -m tools/server_frames -- <folder>...")
      dev_exit.halt(2)
    }
    folders -> {
      let sweeps =
        list.map(folders, fn(folder) {
          let swept = swept(folder)
          list.each(swept.messages, io.println_error)
          list.each(swept.lines, io.println)
          swept.ok
        })
      case list.all(sweeps, fn(ok) { ok }) {
        True -> Nil
        False -> dev_exit.halt(1)
      }
    }
  }
}

/// What a folder gave: the printed line of each frame, the sentences for
/// standard error, and whether the folder read and was not refused.
pub type Swept {
  Swept(lines: List(String), messages: List(String), ok: Bool)
}

/// Reads one folder; a folder refused for its client build lists no frame.
pub fn swept(folder: String) -> Swept {
  let #(connections, unread) = recording_dump.load(path: folder)
  let sentences = list.map(unread, recording_dump.describe_unread)
  case connections, refused_build(connections, client_archive.target_build) {
    [], _ -> refused(sentences, "no recording read from " <> folder)
    _, Error(refusal) -> refused(sentences, sentence(folder, refusal))
    _, Ok(Nil) -> {
      let read =
        recording_dump.read_connections(connections, decode_server: fn(_) {
          False
        })
      Swept(
        lines: list.flat_map(read.messages, fn(connection) {
          lines(
            folder:,
            file: pair.first(connection),
            opened: pair.second(connection),
          )
        }),
        messages: list.append(sentences, recording_dump.describe_problems(read)),
        ok: unread == [] && read.stopped == [],
      )
    }
  }
}

/// A folder that lists no frame: its unread files and the reason.
fn refused(unread: List(String), message: String) -> Swept {
  Swept(lines: [], messages: list.append(unread, [message]), ok: False)
}

/// The sentence naming a refusal of `folder`.
fn sentence(folder: String, refusal: Refusal) -> String {
  let ClientBuildDiffers(file:, recorded:, current:) = refusal
  folder
  <> " is refused: "
  <> file
  <> " was recorded for client build "
  <> int.to_string(recorded)
  <> ", the server is written for build "
  <> int.to_string(current)
}

/// The first recording, in the order given, that was made for a client build
/// other than `client_build`.
fn refused_build(
  connections: List(#(String, Recording)),
  client_build: Int,
) -> Result(Nil, Refusal) {
  list.try_each(connections, fn(connection) {
    let #(file, recording) = connection
    let recorded = recording.header.client_build
    case recorded == client_build {
      True -> Ok(Nil)
      False ->
        Error(ClientBuildDiffers(file:, recorded:, current: client_build))
    }
  })
}

/// The printed lines of the frames the server wrote among the messages of a
/// connection, each once, in the order of the recording.
fn lines(
  folder folder: String,
  file file: String,
  opened opened: List(Opened),
) -> List(String) {
  list.filter_map(opened, fn(opened) {
    case opened.direction {
      ServerToClient ->
        Ok(string.join(
          [
            folder,
            file,
            int.to_string(opened.line),
            int.to_string(opened.depth),
            frame.message_text(message_id: opened.message_id),
            string.lowercase(bit_array.base16_encode(opened.body)),
          ],
          "\t",
        ))
      recorded_message.ClientToServer -> Error(Nil)
    }
  })
}
