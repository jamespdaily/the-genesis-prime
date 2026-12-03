//// The wire recording's file format (genesis_prime/platform/recording/wire_recording): one JSON
//// line for the header, one for each input the shell took and each write, and
//// a closing line saying which side closed. Expected values come from these
//// places.
//// - The layout in the module's doc comment: the keys of each line, their
////   order, the bytes as lower-case hex, one line feed ending each line, and
////   the sequence number growing from line to line.
//// - The time an input carries: the monotonic clock in milliseconds, which can
////   be negative, and a FILETIME of 100 ns intervals, which is above 2^53
////   (opcode.0x117 carries it in 64 bits).
//// - The rule that a file is whole only with its closing line: a file that
////   ends before it, or inside a line, is cut.
//// - The seed's size: the 32 bytes the server draws for each connection
////   (`step.Accepted`).

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/content/manifest.{type Manifest, Manifest}
import genesis_prime/platform/digest
import genesis_prime/platform/login/auth_connection
import genesis_prime/platform/login/sts_connection
import genesis_prime/platform/recording/recorder
import genesis_prime/platform/recording/wire_recording.{
  Accepted, Answer, Answered, Client, Closing, Cut, EndedBeforeAnswer, Header,
  NoAnswerInTime, NotALine, NotRunning, OtherFormat, PeerClosed, Read,
  ReadFailed, Recording, Server, StoppedWaiting, Stopping, TimerFired, Took,
  WatchEnded, Woken, WriteFailed, Wrote,
}
import genesis_prime/platform/seed
import genesis_prime/platform/step/step.{Now}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import simplifile
import tools/owned_test

/// The 32 bytes `00 01 FE FF` and 28 times `AB`.
fn seed_bytes() -> BitArray {
  <<0, 1, 254, 255, bit_array.concat(list.repeat(<<0xAB>>, 28)):bits>>
}

/// The same 32 bytes in lower-case hexadecimal.
fn seed_hex() -> String {
  "0001feff" <> string.repeat("ab", 28)
}

fn header() -> wire_recording.Header {
  let assert Ok(seed) = seed.from_bytes(seed_bytes()) as "32 bytes are a seed"
  Header(
    format: 1,
    rule: "genesis_prime/login/sts_connection",
    client_build: 16_042,
    tables_digest: Some("52E6"),
    seed:,
    accept_ordinal: 3,
    realm: None,
    character_slots: 2,
    camp_countdown_ms: None,
    dev_commands: None,
    content: None,
  )
}

/// A time as the 2026-11-01 session's first inputs carried it: a negative
/// monotonic reading and a FILETIME above 2^53.
fn at() -> step.Now {
  Now(monotonic_ms: -576_460_743_128, filetime: 134_380_604_412_280_090)
}

/// The names the three listeners recorded under before their modules moved: the recordings in
/// `~/.genesis-prime/sittings`, the play updater's open-connection check and the replay tool
/// find a connection by them.
pub fn a_recording_keeps_its_name_when_its_module_moves_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        game_connection.rule_name,
        "genesis_prime/game/connection",
        "genesis_prime.game.connection-7.jsonl",
      ),
      #(
        auth_connection.rule_name,
        "genesis_prime/login/auth_connection",
        "genesis_prime.login.auth_connection-7.jsonl",
      ),
      #(
        sts_connection.rule_name,
        "genesis_prime/login/sts_connection",
        "genesis_prime.login.sts_connection-7.jsonl",
      ),
    ],
    fn(row) {
      assert row.0 == row.1 as { row.1 <> " is the header's rule name" }
      assert recorder.file_name(rule_name: row.0, connection: 7) == row.2
        as { row.1 <> " is the file's name" }
    },
  )
}

pub fn the_header_is_one_json_line_with_its_keys_in_order_test() -> Nil {
  use <- owned_test.run(30_000)
  assert wire_recording.encode_header(header())
    == "{\"format\":1,\"rule\":\"genesis_prime/login/sts_connection\",\"client_build\":16042,\"tables_digest\":\"52E6\",\"seed\":\""
    <> seed_hex()
    <> "\",\"accept_ordinal\":3,\"realm\":null,\"character_slots\":2}\n"
    as "the header's keys are format, rule, client_build, tables_digest, seed, accept_ordinal, realm and character_slots, the seed in lower-case hex"
}

pub fn the_realm_a_rule_writes_is_in_its_header_and_reads_back_test() -> Nil {
  use <- owned_test.run(30_000)
  let with_realm =
    Header(
      ..header(),
      realm: Some(wire_recording.Realm(
        id: 1,
        name: "Genesis",
        address: 3_232_237_696,
        port: 24_000,
      )),
    )
  let text = wire_recording.encode_header(with_realm)
  assert string.contains(
    text,
    "\"realm\":{\"id\":1,\"name\":\"Genesis\",\"address\":3232237696,\"port\":24000}",
  )
    as "the realm's id, name, address and port, in that order"
  let closing = Closing(sequence: 2, by: Client)
  assert wire_recording.read(text <> wire_recording.encode_closing(closing))
    == Ok(Recording(with_realm, [], Some(closing)))
    as "the header with its realm reads back as written"
}

pub fn a_seed_that_is_not_32_bytes_is_no_header_of_the_format_test() -> Nil {
  use <- owned_test.run(30_000)
  let closing = wire_recording.encode_closing(Closing(sequence: 2, by: Client))
  let header_with = fn(seed_text) {
    "{\"format\":1,\"rule\":\"x\",\"client_build\":16042,\"tables_digest\":null,\"seed\":\""
    <> seed_text
    <> "\",\"accept_ordinal\":1,\"realm\":null}\n"
    <> closing
  }
  let assert Ok(_) = wire_recording.read(header_with(seed_hex()))
    as "32 bytes are a seed"
  let assert Error(NotALine(line: 0, reason:)) =
    wire_recording.read(header_with("0001feff"))
    as "4 bytes are no seed"
  assert string.contains(reason, "a seed of 32 bytes")
    as "the reason says what the line should hold"
  let assert Error(NotALine(line: 0, ..)) =
    wire_recording.read(header_with(seed_hex() <> "ab"))
    as "33 bytes are no seed"
  let assert Error(NotALine(line: 0, ..)) = wire_recording.read(header_with(""))
    as "no bytes are no seed"
  Nil
}

pub fn a_rule_that_reads_no_table_has_a_null_tables_digest_test() -> Nil {
  use <- owned_test.run(30_000)
  let text =
    wire_recording.encode_header(Header(..header(), tables_digest: None))
  assert string.contains(text, "\"tables_digest\":null")
    as "no digest is null, never an empty string"
}

pub fn an_input_line_holds_its_sequence_its_whole_time_and_its_kind_test() -> Nil {
  use <- owned_test.run(30_000)
  assert wire_recording.encode_line(Took(41, at(), Read(<<1, 255>>)))
    == "{\"sequence\":41,\"monotonic_ms\":-576460743128,\"filetime\":134380604412280090,\"in\":\"read\",\"bytes\":\"01ff\"}\n"
    as "a read line: sequence, monotonic_ms, filetime, in and the bytes in hex"
  assert wire_recording.encode_line(Took(
      43,
      at(),
      Answered(outcome: NoAnswerInTime),
    ))
    == "{\"sequence\":43,\"monotonic_ms\":-576460743128,\"filetime\":134380604412280090,\"in\":\"answered\",\"outcome\":\"no_answer_in_time\"}\n"
    as "an answered line names how the ask ended and never the answer"
  assert wire_recording.encode_line(Took(47, at(), TimerFired(timer: 2)))
    == "{\"sequence\":47,\"monotonic_ms\":-576460743128,\"filetime\":134380604412280090,\"in\":\"timer_fired\",\"timer\":2}\n"
    as "a timer line names the timer's number"
  assert wire_recording.encode_line(Took(48, at(), PeerClosed))
    == "{\"sequence\":48,\"monotonic_ms\":-576460743128,\"filetime\":134380604412280090,\"in\":\"peer_closed\"}\n"
    as "an input with nothing more to keep is its kind alone"
  assert wire_recording.encode_line(wire_recording.TookBy(
      49,
      at(),
      Woken,
      shell: "genesis_prime/unit/process",
    ))
    == "{\"sequence\":49,\"monotonic_ms\":-576460743128,\"filetime\":134380604412280090,\"in\":\"woken\",\"shell\":\"genesis_prime/unit/process\"}\n"
    as "an input another shell of the player took names that shell after its kind"
}

pub fn a_write_line_holds_its_sequence_and_bytes_and_no_time_test() -> Nil {
  use <- owned_test.run(30_000)
  assert wire_recording.encode_line(Wrote(42, <<0, 171>>))
    == "{\"sequence\":42,\"out\":\"00ab\"}\n"
    as "the bytes depend on the time of the input whose step wrote them, so a write holds none"
}

pub fn the_closing_line_names_the_side_that_closed_test() -> Nil {
  use <- owned_test.run(30_000)
  assert wire_recording.encode_closing(Closing(52, Client))
    == "{\"sequence\":52,\"closed\":\"client\"}\n"
  assert wire_recording.encode_closing(Closing(53, Server))
    == "{\"sequence\":53,\"closed\":\"server\"}\n"
}

/// A line of every kind of input, each with a time of its own.
fn every_input() -> List(wire_recording.Input) {
  [
    Accepted,
    Read(<<>>),
    Read(<<0, 1, 2, 255>>),
    Answered(outcome: Answer),
    Answered(outcome: NotRunning),
    Answered(outcome: EndedBeforeAnswer),
    Answered(outcome: NoAnswerInTime),
    Answered(outcome: StoppedWaiting),
    TimerFired(timer: 7),
    PeerClosed,
    ReadFailed,
    WriteFailed,
    Woken,
    WatchEnded,
    Stopping,
  ]
}

pub fn a_recording_of_every_kind_of_line_reads_back_as_written_test() -> Nil {
  use <- owned_test.run(30_000)
  // Each kind of input as the connection's shell took it, then as the unit's.
  let lines =
    list.index_map(every_input(), fn(input, index) {
      let at =
        Now(monotonic_ms: -5 + index, filetime: 9_000_000_000_000_000 + index)
      [
        Took(sequence: 10 + 4 * index, at:, input:),
        wire_recording.TookBy(
          sequence: 12 + 4 * index,
          at:,
          input:,
          shell: "genesis_prime/unit/process",
        ),
      ]
    })
    |> list.flatten
  let written =
    list.flat_map(lines, fn(line) {
      case line {
        Took(sequence:, ..) | wire_recording.TookBy(sequence:, ..) -> [
          line,
          Wrote(sequence: sequence + 1, bytes: <<7>>),
        ]
        Wrote(..) -> [line]
      }
    })
  let closing = Closing(sequence: 100, by: Client)
  let text =
    wire_recording.encode_header(header())
    <> string.concat(list.map(written, wire_recording.encode_line))
    <> wire_recording.encode_closing(closing)
  assert wire_recording.read(text)
    == Ok(Recording(header(), written, Some(closing)))
    as "the header, every input kind with its outcome or number, the writes and the closing line read back as written"
}

pub fn a_file_without_its_closing_line_is_cut_and_counts_its_whole_lines_test() -> Nil {
  use <- owned_test.run(30_000)
  let text =
    wire_recording.encode_header(header())
    <> wire_recording.encode_line(Took(1, at(), Accepted))
    <> wire_recording.encode_line(Wrote(2, <<1>>))
  assert wire_recording.read(text) == Error(Cut(lines: 3))
    as "the header and two lines are whole, and no closing line follows"
  assert wire_recording.read(wire_recording.encode_header(header()))
    == Error(Cut(lines: 1))
    as "a header alone is a cut recording"
  assert wire_recording.read("") == Error(Cut(lines: 0))
    as "an empty file is cut before its header"
}

pub fn a_file_without_its_closing_line_reads_so_far_up_to_its_last_whole_line_test() -> Nil {
  use <- owned_test.run(30_000)
  let whole_lines =
    wire_recording.encode_header(header())
    <> wire_recording.encode_line(Took(1, at(), Accepted))
  let cut_line = string.drop_end(wire_recording.encode_line(Wrote(2, <<1>>)), 3)
  assert wire_recording.read_so_far(whole_lines)
    == Ok(Recording(header(), [Took(1, at(), Accepted)], None))
    as "no closing line yet"
  assert wire_recording.read_so_far(whole_lines <> cut_line)
    == Ok(Recording(header(), [Took(1, at(), Accepted)], None))
    as "a line the writer had not finished is not read, and is no malformed line"
  assert wire_recording.read(whole_lines <> cut_line) == Error(Cut(lines: 2))
    as "`read` still refuses a recording that is not closed"
  assert wire_recording.read_so_far("") == Error(Cut(lines: 0))
    as "a file with no whole line has no header"
}

pub fn a_file_cut_inside_a_line_is_cut_even_when_the_part_reads_as_json_test() -> Nil {
  use <- owned_test.run(30_000)
  let whole =
    wire_recording.encode_header(header())
    <> wire_recording.encode_line(Took(1, at(), Accepted))
    <> wire_recording.encode_closing(Closing(2, Server))
  // Without the final line feed the closing line is whole JSON but was never
  // finished by the writer.
  let cut = string.drop_end(whole, 1)
  assert wire_recording.read(cut) == Error(Cut(lines: 2))
    as "a line is whole only with its line feed"
  let inside =
    wire_recording.encode_header(header())
    <> string.drop_end(wire_recording.encode_line(Took(1, at(), Accepted)), 6)
  assert wire_recording.read(inside) == Error(Cut(lines: 1))
    as "a line cut in the middle is not counted"
}

pub fn a_file_of_another_format_is_refused_by_its_header_alone_test() -> Nil {
  use <- owned_test.run(30_000)
  let text =
    "{\"format\":2,\"rule\":\"x\",\"unknown_key\":true}\nnot json at all\n"
  assert wire_recording.read(text) == Error(OtherFormat(found: 2))
    as "the header's format is read first, so a later format's other lines are never read"
}

pub fn a_line_that_is_no_line_of_the_format_names_its_number_test() -> Nil {
  use <- owned_test.run(30_000)
  let head = wire_recording.encode_header(header())
  let line = wire_recording.encode_line(Took(5, at(), Accepted))
  let closing = wire_recording.encode_closing(Closing(9, Client))
  let assert Error(NotALine(line: 0, ..)) = wire_recording.read("not json\n")
    as "line 0 is the header"
  let assert Error(NotALine(line: 2, ..)) =
    wire_recording.read(head <> line <> "{\"sequence\":6,\"in\":\"smell\"}\n")
    as "an input kind the format does not list"
  let assert Error(NotALine(line: 2, ..)) =
    wire_recording.read(head <> line <> "{\"sequence\":6,\"out\":\"zz\"}\n")
    as "bytes that are not hex"
  let assert Error(NotALine(line: 2, ..)) =
    wire_recording.read(
      head <> line <> "{\"sequence\":6,\"in\":\"accepted\"}\n" <> closing,
    )
    as "an input line with no time"
  let assert Error(NotALine(line: 3, ..)) =
    wire_recording.read(head <> line <> closing <> line)
    as "no line follows the closing line"
  Nil
}

pub fn a_sequence_number_that_does_not_grow_is_no_line_of_the_format_test() -> Nil {
  use <- owned_test.run(30_000)
  let head = wire_recording.encode_header(header())
  let assert Error(NotALine(line: 2, ..)) =
    wire_recording.read(
      head
      <> wire_recording.encode_line(Took(5, at(), Accepted))
      <> wire_recording.encode_line(Wrote(5, <<1>>))
      <> wire_recording.encode_closing(Closing(9, Client)),
    )
    as "the second line repeats the sequence number of the first"
  let assert Error(NotALine(line: 3, ..)) =
    wire_recording.read(
      head
      <> wire_recording.encode_line(Took(5, at(), Accepted))
      <> wire_recording.encode_line(Wrote(6, <<1>>))
      <> wire_recording.encode_closing(Closing(4, Client)),
    )
    as "the closing line's number is below the line before it"
  Nil
}

pub fn the_bytes_of_a_line_are_lower_case_hex_of_every_byte_value_test() -> Nil {
  use <- owned_test.run(30_000)
  let every_byte =
    list.repeat(Nil, 256)
    |> list.index_map(fn(_, byte) { <<byte>> })
    |> bit_array.concat
  let text = wire_recording.encode_line(Wrote(1, every_byte))
  assert string.contains(
    text,
    string.lowercase(bit_array.base16_encode(every_byte)),
  )
    as "two lower-case hex digits for each byte"
  let recording =
    wire_recording.encode_header(header())
    <> text
    <> wire_recording.encode_closing(Closing(2, Server))
  assert wire_recording.read(recording)
    == Ok(Recording(header(), [Wrote(1, every_byte)], Some(Closing(2, Server))))
}

pub fn a_game_recording_header_holds_the_character_slots_the_server_ran_with_test() -> Nil {
  use <- owned_test.run(30_000)
  // Rows: the client's slots are 2 to 14 (`game_settings.gleam`); a header of the committed
  // sessions has no such key and reads as the default 2.
  let closing = Closing(sequence: 2, by: Client)
  let with_slots = Header(..header(), character_slots: 14)
  let text = wire_recording.encode_header(with_slots)
  assert string.contains(text, "\"character_slots\":14")
    as "the header holds the setting by its key"
  assert wire_recording.read(text <> wire_recording.encode_closing(closing))
    == Ok(Recording(with_slots, [], Some(closing)))
    as "the setting reads back as written"
  let old_header =
    "{\"format\":1,\"rule\":\"x\",\"client_build\":16042,\"tables_digest\":null,\"seed\":\""
    <> seed_hex()
    <> "\",\"accept_ordinal\":1,\"realm\":null}\n"
  let assert Ok(Recording(header: read, ..)) =
    wire_recording.read(old_header <> wire_recording.encode_closing(closing))
    as "a header without the key is a header"
  assert read.character_slots == 2
    as "and its slots are the default, the client's base of 2"
  list.each([1, 15, 0, -3], fn(slots) {
    let refused =
      wire_recording.read(
        wire_recording.encode_header(Header(..header(), character_slots: slots))
        <> wire_recording.encode_closing(closing),
      )
    let assert Error(NotALine(line: 0, reason:)) = refused
      as { "a header of " <> int.to_string(slots) <> " slots is refused" }
    assert string.contains(reason, "2 to 14")
      as "the reason names the client's range"
  })
}

const good_sha =
  "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

fn manifest_of(sha256 sha256: String) -> Manifest {
  Manifest(
    spawn_sha256: sha256,
    spawn_rows: 77_794,
    rows_sha256: good_sha,
    routes_sha256: good_sha,
    ground_sha256: good_sha,
  )
}

pub fn a_header_without_a_manifest_or_settings_reads_as_none_and_the_defaults_and_a_malformed_one_is_refused_test() -> Nil {
  use <- owned_test.run(30_000)
  let closing = Closing(sequence: 2, by: Client)
  let read = fn(header: wire_recording.Header) {
    wire_recording.read(
      wire_recording.encode_header(header)
      <> wire_recording.encode_closing(closing),
    )
  }
  // A header of the committed sessions holds none of the three new keys.
  let old_header =
    "{\"format\":1,\"rule\":\"x\",\"client_build\":16042,\"tables_digest\":null,\"seed\":\""
    <> seed_hex()
    <> "\",\"accept_ordinal\":1,\"realm\":null}\n"
  let assert Ok(Recording(header: legacy, ..)) =
    wire_recording.read(old_header <> wire_recording.encode_closing(closing))
    as "a header without the keys is a header"
  assert legacy.content == None
    && legacy.camp_countdown_ms == None
    && legacy.dev_commands == None
    as "and holds no manifest and the settings' defaults (10,000 ms, off)"
  assert !string.contains(
      wire_recording.encode_header(header()),
      "camp_countdown_ms",
    )
    && !string.contains(wire_recording.encode_header(header()), "dev_commands")
    && !string.contains(wire_recording.encode_header(header()), "content")
    as "a header that holds none writes none of the keys"
  let whole =
    Header(
      ..header(),
      camp_countdown_ms: Some(59_999),
      dev_commands: Some(True),
      content: Some(manifest_of(good_sha)),
    )
  assert read(whole) == Ok(Recording(whole, [], Some(closing)))
    as "every field reads back as written"
  let refused = [
    #(
      "a digest that is not 64 lower-case hex digits",
      Header(..header(), content: Some(manifest_of("0123ABCD"))),
      "SHA-256",
    ),
    #(
      "a digest in upper case",
      Header(..header(), content: Some(manifest_of(string.uppercase(good_sha)))),
      "SHA-256",
    ),
    #(
      "a row count below 0",
      Header(
        ..header(),
        content: Some(Manifest(..manifest_of(good_sha), spawn_rows: -1)),
      ),
      "row count",
    ),
    #(
      "a camp countdown of 60,000 ms",
      Header(..header(), camp_countdown_ms: Some(60_000)),
      "0 to 59999",
    ),
    #(
      "a camp countdown of -1 ms",
      Header(..header(), camp_countdown_ms: Some(-1)),
      "0 to 59999",
    ),
  ]
  list.each(refused, fn(row) {
    let #(what, header, range) = row
    let assert Error(NotALine(line: 0, reason:)) = read(header)
      as { what <> " is refused" }
    assert string.contains(reason, range)
      as { what <> ": the reason names " <> range }
  })
  let without_ground =
    string.replace(
      wire_recording.encode_header(whole),
      ",\"ground_sha256\":\"" <> good_sha <> "\"",
      "",
    )
  let assert Error(NotALine(line: 0, ..)) =
    wire_recording.read(
      without_ground <> wire_recording.encode_closing(closing),
    )
    as "a manifest holds all its digests or none"
  let without_routes =
    string.replace(
      wire_recording.encode_header(whole),
      ",\"routes_sha256\":\"" <> good_sha <> "\"",
      "",
    )
  // The 2026-12-02 sitting's five recordings were made before the route rows were
  // digested: their manifest has no routes_sha256. They must stay readable
  // (the dump tools read them); the replay refuses them as other content.
  let assert Ok(old) =
    wire_recording.read(
      without_routes <> wire_recording.encode_closing(closing),
    )
    as "a header recorded before the route rows were digested still reads"
  let assert Some(old_manifest) = old.header.content
    as "its manifest is still there"
  assert old_manifest.routes_sha256 == digest.of_lines([])
    as "no recorded routes read as the digest of no route rows"
  let dev_other =
    string.replace(
      wire_recording.encode_header(whole),
      "\"dev_commands\":1",
      "\"dev_commands\":2",
    )
  let assert Error(NotALine(line: 0, reason:)) =
    wire_recording.read(dev_other <> wire_recording.encode_closing(closing))
    as "a dev commands value other than 0 or 1 is refused"
  assert string.contains(reason, "0 or 1") as "the reason names the values"
  list.each(committed_recordings(), fn(path) {
    let assert Ok(text) = simplifile.read(path) as "a committed recording reads"
    let assert Ok(_) = wire_recording.read(text)
      as { path <> ": every committed header still reads" }
    Nil
  })
}

/// The path of every recording of every committed session.
fn committed_recordings() -> List(String) {
  let assert Ok(sessions) = simplifile.read_directory("test/wire_recording")
    as "the committed sessions' folder reads"
  list.flat_map(sessions, fn(session) {
    let folder = "test/wire_recording/" <> session
    case simplifile.read_directory(folder) {
      Ok(names) ->
        list.filter(names, string.ends_with(_, ".jsonl"))
        |> list.map(fn(name) { folder <> "/" <> name })
      Error(simplifile.Enotdir) -> []
      Error(error) ->
        panic as { folder <> " reads: " <> simplifile.describe_error(error) }
    }
  })
}
