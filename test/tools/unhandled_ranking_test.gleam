//// The unhandled ranking counts the messages the client sent that no rule
//// names, across the connections of a folder. Expected values come from these
//// places.
//// - The routing: the network layer's ping (0x0000) and the client's wrapper
////   (0x0244) are taken by every connection, and 0x038C is taken by the game
////   rule (`coverage/engine.handled_client_message_ids`); no rule names 0x07CC
////   (the client sends it through SendWorldMessageKind0B 0x1403f4740,
////   opcode.0x7cc) or 0x0FFF.
//// - 0x082D is the store-catalog request (opcode.0x82d), which no roadmap
////   system holds.
//// - The folder is a planted session of two game connections and one cut
////   connection, written into a folder of its own and read back, as
////   `wire_client_message_test`'s recordings are.

import genesis_prime/connection/connection as game_connection
import genesis_prime/platform/recording/wire_recording.{Accepted, Client, Read}
import genesis_prime/platform/socket/frame
import gleam/bit_array
import gleam/list
import gleam/string
import support/recording_support
import tools/owned_test
import tools/recording_dump
import tools/unhandled_ranking
import tools/wire_replay_support as support

/// The ranked lines and the stopped sentences of a planted folder: the first
/// connection sends 0x07CC twice, once inside a carrier, 0x082D once, 0x0FFF
/// once and the network layer's ping three times; the second sends 0x0FFF
/// twice and 0x0FFE once and the server writes a message; the third ends inside
/// a frame after one 0x0FFE.
fn planted_ranking(folder: String) -> #(List(String), List(String)) {
  let assert Ok(ping) = frame.encode(message_id: 0x0000, body: <<3>>)
    as "a ping is within the size limit"
  let assert Ok(server_message) = frame.encode(message_id: 0x0FFF, body: <<1>>)
    as "a frame is within the size limit"
  let whole = support.sent(id: 0x0FFE, body: <<>>)
  let assert Ok(cut) = bit_array.slice(whole, 0, bit_array.byte_size(whole) - 1)
    as "the frame is longer than one byte"
  let planted = fn(ordinal) {
    support.Planted(
      rule: game_connection.rule_name,
      seed: support.seed(ordinal),
      ordinal:,
    )
  }
  support.write(
    folder:,
    connections: [planted(1), planted(2), planted(3)],
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(1, support.now_at(2), Accepted),
      support.In(2, support.now_at(3), Accepted),
      support.In(
        0,
        support.now_at(4),
        Read(support.sent(id: 0x07CC, body: <<>>)),
      ),
      support.In(
        0,
        support.now_at(5),
        Read(support.carried(id: 0x07CC, body: <<>>)),
      ),
      support.In(
        0,
        support.now_at(6),
        Read(support.sent(id: 0x082D, body: <<>>)),
      ),
      support.In(
        0,
        support.now_at(7),
        Read(support.sent(id: 0x0FFF, body: <<>>)),
      ),
      support.In(0, support.now_at(8), Read(ping)),
      support.In(0, support.now_at(9), Read(<<ping:bits, ping:bits>>)),
      support.In(
        1,
        support.now_at(10),
        Read(support.sent(id: 0x0FFF, body: <<>>)),
      ),
      support.Out(1, server_message),
      support.In(
        1,
        support.now_at(11),
        Read(support.sent(id: 0x0FFF, body: <<>>)),
      ),
      support.In(
        1,
        support.now_at(12),
        Read(support.sent(id: 0x0FFE, body: <<>>)),
      ),
      support.In(2, support.now_at(13), Read(whole)),
      support.In(2, support.now_at(14), Read(cut)),
      support.Closed(0, Client),
      support.Closed(1, Client),
      support.Closed(2, Client),
    ],
  )
  let ranking = unhandled_ranking.rank([folder])
  #(ranking.lines, ranking.problems)
}

/// The words of a ranked line: its count, opcode, group and name.
fn columns(line: String) -> List(String) {
  string.trim(line) |> string.split("  ")
}

pub fn the_ranking_counts_each_unhandled_message_across_the_connections_most_frequent_first_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(lines, _) = planted_ranking(folder)
  assert list.map(lines, columns)
    == [
      ["3", "0x0FFF", "no group", "no decoder"],
      ["2", "0x07CC", "no group", "no decoder"],
      ["2", "0x0FFE", "no group", "no decoder"],
      ["1", "0x082D", "the store: no roadmap system", "no decoder"],
    ]
    as "0x0FFF 3 times, 0x07CC twice (once inside the carrier 0x038C), and 0x0FFE twice, listed by opcode among equals; the ping, the wrapper and the carrier are handled, and the server's write is no message of the client"
}

pub fn the_counts_of_two_folders_are_added_test() -> Nil {
  use <- owned_test.run(60_000)
  use first <- recording_support.in_folder
  use second <- recording_support.in_folder
  let #(_, _) = planted_ranking(first)
  let #(_, _) = planted_ranking(second)
  let ranking = unhandled_ranking.rank([first, second])
  assert list.map(ranking.lines, columns)
    == [
      ["6", "0x0FFF", "no group", "no decoder"],
      ["4", "0x07CC", "no group", "no decoder"],
      ["4", "0x0FFE", "no group", "no decoder"],
      ["2", "0x082D", "the store: no roadmap system", "no decoder"],
    ]
    as "each folder's counts are added to the other's"
  assert list.length(ranking.problems) == 2
    as "the cut connection of each folder is named"
}

pub fn a_connection_whose_bytes_stop_is_named_and_the_messages_before_it_are_counted_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let #(lines, stopped) = planted_ranking(folder)
  let assert [sentence] = stopped
    as "one connection stopped, and the others did not"
  assert string.contains(sentence, "stopped reading at line")
  assert string.contains(sentence, "CutShort")
    as "the recording ends inside a frame"
  assert list.any(lines, fn(line) {
    columns(line) == ["2", "0x0FFE", "no group", "no decoder"]
  })
    as "the 0x0FFE before the cut is counted, with the other connection's"
}

pub fn a_folder_with_no_unhandled_message_ranks_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  let assert Ok(ping) = frame.encode(message_id: 0x0000, body: <<3>>)
    as "a ping is within the size limit"
  support.write(
    folder:,
    connections: [
      support.Planted(
        rule: game_connection.rule_name,
        seed: support.seed(1),
        ordinal: 1,
      ),
    ],
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(0, support.now_at(2), Read(ping)),
      support.Closed(0, Client),
    ],
  )
  let ranking = unhandled_ranking.rank([folder])
  assert ranking.lines == [] && ranking.problems == [] && ranking.read
    as "a ping is the network layer's, and the folder read"
  assert recording_dump.load(folder).1 == [] as "the folder reads whole"
}

pub fn a_recording_with_no_closing_line_is_counted_and_named_as_unfinished_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  support.write(
    folder:,
    connections: [
      support.Planted(
        rule: game_connection.rule_name,
        seed: support.seed(1),
        ordinal: 1,
      ),
    ],
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(
        0,
        support.now_at(2),
        Read(support.sent(id: 0x0FFF, body: <<>>)),
      ),
      support.In(
        0,
        support.now_at(3),
        Read(support.sent(id: 0x0FFF, body: <<>>)),
      ),
    ],
  )
  assert recording_dump.load(folder).1 == []
    as "a recording still being written reads up to its last whole line"
  let ranking = unhandled_ranking.rank([folder])
  let #(lines, notes) = #(ranking.lines, ranking.problems)
  assert list.map(lines, columns) == [["2", "0x0FFF", "no group", "no decoder"]]
    as "the messages read before the end are counted"
  let assert [note] = notes as "one connection is unfinished"
  assert string.contains(note, "has no closing line yet")
}
