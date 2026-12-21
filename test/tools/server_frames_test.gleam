//// The frame lister reads the frames the server wrote out of recordings, and
//// the frame sweep (`.claude/skills/decoding-the-client/scripts/frame_sweep.py`)
//// has the client's own reader judge them. Expected values come from these
//// places.
//// - The routing: the server's wrapper 0x03DC holds the frame the client reads
////   (depth 1), a frame outside it is bare (depth 0), and the client's carrier
////   0x038C holds frames the client sent (`tools/recorded_message`).
//// - The client build: 16042, the build the server is written for
////   (`client_archive.target_build`).
//// - The committed session's frames and the verdicts come from the real
////   oracle, run on the client's exe (`client_oracle.py`); the 0x00F1 body cut
////   by one byte is refused, as the facts' vector for 0xF1 says.
//// - The folders are planted sessions written into a folder of their own and
////   read back, as `unhandled_ranking_test`'s are.

import envoy
import genesis_prime/connection/connection as game_connection
import genesis_prime/platform/recording/recorder
import genesis_prime/platform/recording/wire_recording.{
  Accepted, Client, Header, Read, Wrote,
}
import genesis_prime/platform/socket/cipher
import genesis_prime/platform/socket/frame
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/client_tables
import support/recording_support
import tools/dashboard/script
import tools/owned_test
import tools/recorded_message
import tools/server_frames
import tools/wire_replay_support as support
import unitest

const sweep_script = ".claude/skills/decoding-the-client/scripts/frame_sweep.py"

/// The file the planted game connection is written to.
fn game_file() -> String {
  recorder.file_name(rule_name: game_connection.rule_name, connection: 0)
}

fn planted_game() -> support.Planted {
  support.Planted(
    rule: game_connection.rule_name,
    seed: support.seed(1),
    ordinal: 1,
  )
}

/// The printed line of a frame: folder, file, line, depth, id, body in hex.
fn printed(
  folder folder: String,
  line line: Int,
  depth depth: Int,
  id id: String,
  body body: String,
) -> String {
  string.join(
    [folder, game_file(), int.to_string(line), int.to_string(depth), id, body],
    "\t",
  )
}

pub fn a_server_frame_is_listed_once_with_its_id_depth_and_body_and_a_client_frame_is_not_listed_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let assert Ok(pong) = frame.encode(message_id: 0x0001, body: <<5>>)
    as "a bare pong is within the size limit"
  support.write(folder:, connections: [planted_game()], steps: [
    support.In(0, support.now_at(1), Accepted),
    // line 2: a frame inside the server's wrapper 0x03DC
    support.Out(
      0,
      support.server_frame(id: 0x0111, body: <<1, 2, 3>>, cipher: cipher.base()),
    ),
    // line 3: a client's carrier 0x038C, its inner frame, and a frame outside a carrier
    support.In(
      0,
      support.now_at(3),
      Read(support.carried(id: 0x0FFD, body: <<9>>)),
    ),
    support.In(
      0,
      support.now_at(4),
      Read(support.sent(id: 0x0FFE, body: <<9>>)),
    ),
    // line 5: a frame as it crossed the wire, in no wrapper
    support.Out(0, pong),
    support.Closed(0, Client),
  ])
  let swept = server_frames.swept(folder)
  assert swept.ok && swept.messages == [] as "the folder reads whole"
  assert swept.lines
    == [
      printed(folder:, line: 2, depth: 1, id: "0x0111", body: "010203"),
      printed(folder:, line: 5, depth: 0, id: "0x0001", body: "05"),
    ]
    as "the frame in the wrapper at depth 1, the bare pong at depth 0, each once; the client's carrier, its inner frame and the client's bare frame are not the server's"
}

pub fn a_recording_made_for_another_client_build_than_the_exe_is_refused_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(folder:, connections: [planted_game()], steps: [
    support.In(0, support.now_at(1), Accepted),
    support.Out(
      0,
      support.server_frame(id: 0x0111, body: <<1>>, cipher: cipher.base()),
    ),
    support.Closed(0, Client),
  ])
  support.with_header(folder <> "/" <> game_file(), fn(header) {
    Header(..header, client_build: header.client_build + 1)
  })
  let swept = server_frames.swept(folder)
  assert !swept.ok
  assert swept.lines == []
    as "no frame of a recording made for another build is listed"
  let assert [message] = swept.messages as "one sentence names the refusal"
  assert string.contains(message, game_file())
  assert string.contains(message, "client build 16043")
    as "it names the build the recording was made for"
  assert string.contains(message, "build 16042")
    as "and the build the server is written for"
}

pub fn the_tool_reads_a_folder_still_being_written_up_to_its_last_whole_line_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(folder:, connections: [planted_game()], steps: [
    support.In(0, support.now_at(1), Accepted),
    support.Out(
      0,
      support.server_frame(id: 0x0111, body: <<1>>, cipher: cipher.base()),
    ),
    support.Out(
      0,
      support.server_frame(id: 0x0112, body: <<2>>, cipher: cipher.base()),
    ),
  ])
  // the writer is in the middle of its next line: no closing line, and a line cut short
  let path = folder <> "/" <> game_file()
  let assert Ok(text) = simplifile.read(path) as "the recording reads"
  let assert Ok(Nil) =
    simplifile.write(path, text <> "{\"w\":{\"sequence\":4,\"by")
    as "the recording was cut"
  let swept = server_frames.swept(folder)
  assert swept.ok
    as "a folder in the middle of being written is read, not refused"
  assert swept.lines
    == [
      printed(folder:, line: 2, depth: 1, id: "0x0111", body: "01"),
      printed(folder:, line: 3, depth: 1, id: "0x0112", body: "02"),
    ]
    as "the frames of the whole lines before the cut are listed"
}

/// A folder of one closed game recording: a good frame at line 2, then the
/// server's `written` bytes, then the closing line.
fn closed_after(folder folder: String, written written: BitArray) -> Nil {
  support.write(folder:, connections: [planted_game()], steps: [
    support.In(0, support.now_at(1), Accepted),
    support.Out(
      0,
      support.server_frame(id: 0x0111, body: <<1>>, cipher: cipher.base()),
    ),
    support.Out(0, written),
    support.Closed(0, Client),
  ])
}

pub fn a_closed_recording_cut_inside_a_frame_a_wrapper_that_does_not_unwrap_or_a_file_that_does_not_read_makes_the_folder_not_ok_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let good =
    support.server_frame(id: 0x0112, body: <<2, 3>>, cipher: cipher.base())
  let assert Ok(cut) = bit_array.slice(good, 0, bit_array.byte_size(good) - 1)
    as "a frame is longer than a byte"
  let assert Ok(bare_wrapper) = frame.encode(message_id: 0x03DC, body: <<1>>)
    as "a bare wrapper with a one-byte body is within the size limit"
  let cut_folder = folder <> "/cut"
  closed_after(folder: cut_folder, written: cut)
  let swept = server_frames.swept(cut_folder)
  assert !swept.ok as "the recording is closed, so the cut frame is a refusal"
  assert swept.lines
    == [
      printed(folder: cut_folder, line: 2, depth: 1, id: "0x0111", body: "01"),
    ]
    as "the frame before the cut is listed"
  let assert [message] = swept.messages as "one sentence names the stop"
  assert string.contains(message, game_file())
  assert string.contains(message, "stopped reading at line 3") as message

  let wrapper_folder = folder <> "/wrapper"
  closed_after(folder: wrapper_folder, written: bare_wrapper)
  let swept = server_frames.swept(wrapper_folder)
  assert !swept.ok as "a wrapper that does not unwrap is a refusal"
  assert swept.lines
    == [
      printed(
        folder: wrapper_folder,
        line: 2,
        depth: 1,
        id: "0x0111",
        body: "01",
      ),
    ]
  let assert [message] = swept.messages as "one sentence names the stop"
  assert string.contains(message, "stopped reading at line 3") as message

  let unread_folder = folder <> "/unread"
  closed_after(folder: unread_folder, written: good)
  let assert Ok(Nil) =
    simplifile.write(unread_folder <> "/other.game.1.jsonl", "not a recording")
    as "a file that is no recording was written"
  let swept = server_frames.swept(unread_folder)
  assert !swept.ok as "a file that does not read fails the folder"
  assert list.length(swept.lines) == 2 as "the recording that reads is listed"
}

/// The path of the python of the oracle venv, which the sweep runs under.
fn oracle_python() -> String {
  let assert Ok(python) = envoy.get("GENESIS_ORACLE_PYTHON")
    as "GENESIS_ORACLE_PYTHON names the python of the oracle venv (scripts/setup/oracle_venv.sh); run the test through scripts/workflow/with_env"
  python
}

/// The status and the text of a run of the sweep over the printed lines of a
/// folder, written into `folder` first.
fn judged(folder folder: String, lines lines: List(String)) -> #(Int, String) {
  let path = folder <> "/frames.tsv"
  let assert Ok(Nil) = simplifile.write(path, string.join(lines, "\n") <> "\n")
    as "the frames were written"
  let assert Ok(script.Finished(output:, status:)) =
    script.run_with(
      path: oracle_python(),
      arguments: ["-I", sweep_script, path],
      environment: [],
      deadline_ms: 50_000,
    )
    as "the sweep ran"
  let assert Ok(text) = bit_array.to_string(output) as "the sweep printed text"
  #(status, text)
}

/// The count of frames each verdict line of the sweep holds: the number before
/// "frame" in its third column.
fn frames_counted(text: String) -> Int {
  string.split(text, "\n")
  |> list.filter(string.starts_with(_, "0x"))
  |> list.map(fn(line) {
    let assert [_id, _verdict, counted, ..] = string.split(line, "  ")
      as "a verdict line has its id, verdict and count"
    let assert [number, ..] = string.split(counted, " ")
    let assert Ok(number) = int.parse(number)
    number
  })
  |> int.sum
}

// Whole client: the real oracle on the committed session's frames
pub fn every_server_frame_of_the_committed_session_is_accepted_whole_by_the_clients_reader_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  use folder <- recording_support.in_folder
  let swept = server_frames.swept(support.committed_session)
  assert swept.ok && swept.messages == [] as "the committed session reads whole"
  let #(status, text) = judged(folder:, lines: swept.lines)
  assert status == 0 as text
  assert frames_counted(text) == list.length(swept.lines)
    as "every frame is counted in some verdict line"
  assert !string.contains(text, "REFUSED")
    && !string.contains(text, "unread bits")
    && !string.contains(text, "no reader")
    && !string.contains(text, "not judged")
    as text
}

/// A copy of the committed session in `folder`, its game recording with the
/// last 0x00F1 frame cut short by one byte, and the line of the cut.
fn with_a_cut_frame(folder: String) -> Int {
  let rule = game_connection.rule_name
  let assert Ok(Nil) =
    simplifile.copy_directory(support.committed_session, folder)
    as "the session was copied"
  let assert Ok(opened) =
    list.find(list.reverse(support.committed_exchange(rule).opened), fn(opened) {
      opened.message_id == 0x00F1
      && opened.direction == recorded_message.ServerToClient
    })
    as "the committed game connection wrote a 0x00F1"
  let number = opened.line
  let assert [#(_, written)] =
    list.filter(support.committed_written(rule), fn(written) {
      let #(line, _) = written
      line == number
    })
    as "the line holds one frame"
  let cut =
    support.re_encoded(
      written:,
      cipher: { support.committed_readers(rule:)(number) }.cipher,
      change: fn(body) {
        let assert Ok(shorter) =
          bit_array.slice(body, 0, bit_array.byte_size(body) - 1)
          as "the body is longer than a byte"
        shorter
      },
    )
  let assert Ok(names) = simplifile.read_directory(folder) as "the copy reads"
  let assert Ok(file) = list.find(names, string.contains(_, ".game."))
    as "the copy holds the game recording"
  support.changed(folder <> "/" <> file, fn(lines) {
    list.index_map(lines, fn(line, index) {
      case index + 1 == number, line {
        True, Wrote(sequence:, ..) -> Wrote(sequence:, bytes: cut)
        _, _ -> line
      }
    })
  })
  number
}

// Whole client: the real oracle on a copy of the committed session with one frame cut
pub fn a_copy_of_the_committed_session_with_one_server_frame_cut_short_is_reported_refused_at_that_line_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  use folder <- recording_support.in_folder
  let copy = folder <> "/session"
  let number = with_a_cut_frame(copy)
  let swept = server_frames.swept(copy)
  assert swept.ok as "the copy reads"
  let #(status, text) = judged(folder:, lines: swept.lines)
  assert status == 1 as text
  let assert [refused] =
    list.filter(string.split(text, "\n"), string.contains(_, "REFUSED"))
    as text
  assert string.starts_with(refused, "0x00F1  REFUSED")
    as "the refusal names the id"
  assert string.contains(refused, copy)
  assert string.contains(refused, ".game.")
  assert string.contains(refused, "line " <> int.to_string(number) <> " ")
    as refused
  assert string.contains(refused, "client:") as "and the client's own text"
}
