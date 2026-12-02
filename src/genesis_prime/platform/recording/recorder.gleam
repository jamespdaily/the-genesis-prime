//// Writes a connection's wire recording (genesis_prime/platform/recording/wire_recording) to a
//// file, a line for each input the shell takes and each write it makes. A
//// `WireRecorder` is made only by genesis_prime/root/sitting, when GENESIS_RECORD_DIR
//// names a folder; a connection with none writes nothing.
////
//// The connection's writer (genesis_prime/platform/recording/writer) takes each line's sequence
//// number from `runtime.unique_id` as the line's event happens (a write's before the socket is
//// given the bytes) and hands it in, since the runtime module calls this one.

import genesis_prime/data/content/manifest.{type Manifest}
import genesis_prime/platform/game_settings
import genesis_prime/platform/recording/wire_recording.{
  type Input, type Realm, type Side, Closing, Header, Took, TookBy, Wrote,
}
import genesis_prime/platform/seed.{type Seed}
import genesis_prime/platform/step/step.{type Now}
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import simplifile

/// Where and how each connection of a listener is recorded: a folder, and what
/// a recording's header holds besides the rule's name, the seed and the accept
/// ordinal, which the shell gives: the client build, the digest of the game
/// tables the rule reads (`None` for a rule that reads none) and the realm the
/// rule writes (`None` for a rule that writes none).
pub opaque type WireRecorder {
  WireRecorder(
    folder: String,
    client_build: Int,
    tables_digest: Option(String),
    realm: Option(Realm),
    character_slots: Int,
    camp_countdown_ms: Option(Int),
    dev_commands: Option(Bool),
    content: Option(Manifest),
  )
}

/// One open recording: the path of its file.
pub opaque type WireWriter {
  WireWriter(path: String)
}

/// The path of the recording's file.
pub fn path(wire wire: WireWriter) -> String {
  wire.path
}

/// Why a recording file could not be made or written.
pub type WriteError {
  WriteError(path: String, reason: String)
}

/// A recorder that writes one file for each connection into `folder`.
/// genesis_prime/root/sitting is its only caller.
pub fn new(
  folder folder: String,
  client_build client_build: Int,
  tables_digest tables_digest: Option(String),
  realm realm: Option(Realm),
  character_slots character_slots: Int,
  camp_countdown_ms camp_countdown_ms: Option(Int),
  dev_commands dev_commands: Option(Bool),
  content content: Option(Manifest),
) -> WireRecorder {
  WireRecorder(
    folder:,
    client_build:,
    tables_digest:,
    realm:,
    character_slots:,
    camp_countdown_ms:,
    dev_commands:,
    content:,
  )
}

/// The suffix of the file of a connection's recording: JSON lines.
pub const file_suffix = ".jsonl"

/// The name of the file of the connection numbered `connection` that ran the
/// rule `rule_name`: the rule's module with dots for slashes, a dash, the number
/// and the suffix.
pub fn file_name(
  rule_name rule_name: String,
  connection connection: Int,
) -> String {
  string.replace(rule_name, "/", ".")
  <> "-"
  <> int.to_string(connection)
  <> file_suffix
}

/// Opens the recording of one connection when there is a recorder; with none
/// there is no recording. The file is named after the rule and the connection,
/// starts with the header, and a file already there is never overwritten.
pub fn open_if(
  recorder recorder: Option(WireRecorder),
  rule_name rule_name: String,
  connection connection: Int,
  accept_ordinal accept_ordinal: Int,
  seed seed: Seed,
) -> Result(Option(WireWriter), WriteError) {
  case recorder {
    None -> Ok(None)
    Some(recorder) -> {
      let path = recorder.folder <> "/" <> file_name(rule_name:, connection:)
      use Nil <- result.try(
        case game_settings.allowed_character_slots(recorder.character_slots) {
          True -> Ok(Nil)
          False ->
            Error(WriteError(
              path:,
              reason: "character slots "
                <> int.to_string(recorder.character_slots)
                <> " are outside the client's range",
            ))
        },
      )
      let header =
        Header(
          format: wire_recording.format,
          rule: rule_name,
          client_build: recorder.client_build,
          tables_digest: recorder.tables_digest,
          seed:,
          accept_ordinal:,
          realm: recorder.realm,
          character_slots: recorder.character_slots,
          camp_countdown_ms: recorder.camp_countdown_ms,
          dev_commands: recorder.dev_commands,
          content: recorder.content,
        )
      use Nil <- result.try(
        simplifile.create_directory_all(recorder.folder)
        |> result.map_error(failed(path)),
      )
      use Nil <- result.try(
        simplifile.create_file(path) |> result.map_error(failed(path)),
      )
      use Nil <- result.map(
        simplifile.write(path, wire_recording.encode_header(header))
        |> result.map_error(failed(path)),
      )
      Some(WireWriter(path:))
    }
  }
}

/// Appends the line of an input a shell is taking, with the `Now` its clock gave it. `shell` is
/// the name of a shell of the player other than the connection's own (the unit's), and `None`
/// for the connection's. With no recording open it writes nothing.
pub fn taken(
  writer writer: Option(WireWriter),
  sequence sequence: Int,
  shell shell: Option(String),
  at at: Now,
  input input: Input,
) -> Result(Nil, WriteError) {
  append(writer, fn() {
    wire_recording.encode_line(case shell {
      None -> Took(sequence:, at:, input:)
      Some(shell) -> TookBy(sequence:, at:, input:, shell:)
    })
  })
}

/// Appends the line of bytes the shell gave the socket, with the sequence number taken before
/// they were given to it; a send the socket refused is told by a later `WriteFailed` input
/// line. With no recording open it writes nothing.
pub fn sent(
  writer writer: Option(WireWriter),
  sequence sequence: Int,
  bytes bytes: BitArray,
) -> Result(Nil, WriteError) {
  append(writer, fn() { wire_recording.encode_line(Wrote(sequence:, bytes:)) })
}

/// Ends the recording when one is open: appends the closing line, naming the
/// side that ended the connection.
pub fn close_if(
  writer writer: Option(WireWriter),
  sequence sequence: Int,
  by by: Side,
) -> Result(Nil, WriteError) {
  append(writer, fn() { wire_recording.encode_closing(Closing(sequence:, by:)) })
}

/// Appends the line `make` makes, which is made only when a recording is open:
/// a connection with none never pays for the line of a large write.
fn append(
  writer: Option(WireWriter),
  make: fn() -> String,
) -> Result(Nil, WriteError) {
  case writer {
    None -> Ok(Nil)
    Some(WireWriter(path:)) ->
      simplifile.append(path, make()) |> result.map_error(failed(path))
  }
}

/// A sentence that says which file failed and why, for the log.
pub fn describe(error error: WriteError) -> String {
  error.path <> ": " <> error.reason
}

fn failed(path: String) -> fn(simplifile.FileError) -> WriteError {
  fn(error) { WriteError(path:, reason: simplifile.describe_error(error)) }
}
