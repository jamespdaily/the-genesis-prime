//// The three messages that give the client its path log at world entry: 0x6B4, which drops
//// every episode it holds, 0x6B5, one path episode and the progress of its missions, and 0x6BF,
//// which episode is current. Expected values come from these places.
//// - `opcode.0x6b4`: registered with record size 1 and the reader ReadEmptyBody, so the body is
////   empty and a byte after it is refused.
//// - `opcode.0x6b5`, reader `0x14008d770`: the episode in 14 bits (PathEpisode.ID), a mission
////   count in 16 bits, then for each mission the mission in 15 bits (PathMission.ID), completed in
////   1 bit and two 32-bit progress values. The bit stream puts each field from the lowest bit up
////   (`message_support.packed`), so the bodies below are the widths of the client's code in its
////   order, and the bytes owe nothing to the codec under test.
//// - `opcode.0x6bf`, reader `0x14008d850`: 15 bits the client does not use, then the episode in
////   14 bits.
////
//// - `opcode.0x6bb`, reader `0x14008d580`: one mission of 0x6B5; `vector.opcode.0x6bb.body`
////   is the client's reader run over the 10 bytes.
////
//// Gap: no client vector of 0x6B4, 0x6B5 or 0x6BF exists, so their bytes are the widths of the
//// readers and not a run of the client's reader over a body.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_clear.{PathClear}
import genesis_prime/data/message/path_current_episode.{PathCurrentEpisode}
import genesis_prime/data/message/path_episode_progress.{PathEpisodeProgress}
import genesis_prime/data/message/path_mission_progress.{PathMissionProgress}
import genesis_prime/data/message/path_mission_update.{PathMissionUpdate}
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/shared/player/path_log
import gleam/bit_array
import gleam/list
import qcheck
import support/message_support
import tools/owned_test

const largest_32_bit_value = 4_294_967_295

/// Whether the result is a value that does not fit its field's bits.
fn does_not_fit(result: Result(a, bit_stream.EncodeError)) -> Bool {
  case result {
    Error(bit_stream.ValueDoesNotFit(..)) -> True
    _ -> False
  }
}

/// The widths of the client's reader for 0x6B5, in its order: the episode, the count, then
/// each mission's id, completed bit and two progress values.
fn episode_body_of(
  episode episode: Int,
  missions missions: List(#(Int, Int, Int, Int)),
) -> BitArray {
  message_support.packed(
    list.flatten([
      [#(14, episode), #(16, list.length(missions))],
      list.flat_map(missions, fn(mission) {
        let #(id, completed, first, second) = mission
        [#(15, id), #(1, completed), #(32, first), #(32, second)]
      }),
    ]),
  )
}

pub fn path_episode_progress_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  // Any episode, any count of missions and any values, in the client's order, read back as
  // written.
  let mission =
    qcheck.tuple4(
      qcheck.bounded_int(from: 0, to: 32_767),
      qcheck.bounded_int(from: 0, to: 1),
      qcheck.bounded_int(from: 0, to: largest_32_bit_value),
      qcheck.bounded_int(from: 0, to: largest_32_bit_value),
    )
  use #(episode, missions) <- qcheck.given(qcheck.tuple2(
    qcheck.bounded_int(from: 0, to: 16_383),
    message_support.few(mission),
  ))
  message_support.assert_codec(
    name: "0x6B5 over any episode, count and values",
    body: episode_body_of(episode:, missions:),
    value: PathEpisodeProgress(
      path_episode_id: episode,
      missions: list.map(missions, fn(each) {
        let #(id, completed, first, second) = each
        PathMissionProgress(
          path_mission_id: id,
          completed:,
          objective_word: first,
          state_word: second,
        )
      }),
    ),
    encode: path_episode_progress.encode,
    decode: path_episode_progress.decode,
  )
}

pub fn path_episode_progress_bytes_match_client_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  // Episode 28 with two missions, written out by hand from the reader's widths: 14 + 16 + 2 * 80
  // bits is 190 bits, 24 bytes.
  //   bits 0..13   the episode 28                    = 0x1C in byte 0
  //   bits 14..29  the count 2, from bit 6 of byte 1 = 0x80 in byte 1
  //   bits 30..44  mission 1262 = 0x4EE: 0x80 in byte 3, 0x3B in byte 4, 0x01 in byte 5
  //   bit 45       completed 0
  //   bits 46..109 two zero values
  //   bits 110..124 mission 1365 = 0x555, bit 125 completed 1, bits 126..157 0xDEADBEEF and
  //   bits 158..189 0x01020304: bytes 13 to 23
  let two_missions = <<
    0x1C, 0x80, 0x00, 0x80, 0x3B, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x40, 0x55, 0xE1, 0xBB, 0x6F, 0xAB, 0x37, 0xC1, 0x80, 0x40, 0x00,
  >>
  assert bit_array.byte_size(two_missions) == 24 as "190 bits are 24 bytes"
  message_support.assert_codec(
    name: "0x6B5 of episode 28 with missions 1262 and 1365",
    body: two_missions,
    value: PathEpisodeProgress(path_episode_id: 28, missions: [
      PathMissionProgress(
        path_mission_id: 1262,
        completed: 0,
        objective_word: 0,
        state_word: 0,
      ),
      PathMissionProgress(
        path_mission_id: 1365,
        completed: 1,
        objective_word: 0xDEADBEEF,
        state_word: 0x01020304,
      ),
    ]),
    encode: path_episode_progress.encode,
    decode: path_episode_progress.decode,
  )
  // An episode with no mission is the episode and a count of 0: 30 bits, 4 bytes.
  message_support.assert_codec(
    name: "0x6B5 of episode 70, which has no mission",
    body: <<0x46, 0x00, 0x00, 0x00>>,
    value: PathEpisodeProgress(path_episode_id: 70, missions: []),
    encode: path_episode_progress.encode,
    decode: path_episode_progress.decode,
  )
  // The widest values: 14 bits of 1 in the episode, 15 bits of 1 in the mission, and every
  // value bit set.
  message_support.assert_codec(
    name: "0x6B5 of the widest episode and mission",
    body: <<
      0xFF, 0x7F, 0x00, 0xC0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
      0xFF, 0x3F,
    >>,
    value: PathEpisodeProgress(path_episode_id: 16_383, missions: [
      PathMissionProgress(
        path_mission_id: 32_767,
        completed: 1,
        objective_word: 0xFFFFFFFF,
        state_word: 0xFFFFFFFF,
      ),
    ]),
    encode: path_episode_progress.encode,
    decode: path_episode_progress.decode,
  )
  // A value wider than its field is refused, never cut: the episode has 14 bits, the mission 15
  // and the completed flag 1.
  assert does_not_fit(
    path_episode_progress.encode(
      PathEpisodeProgress(path_episode_id: 16_384, missions: []),
    ),
  )
    as "episode 16384 needs 15 bits"
  let mission =
    PathMissionProgress(
      path_mission_id: 1,
      completed: 0,
      objective_word: 0,
      state_word: 0,
    )
  assert does_not_fit(
    path_episode_progress.encode(
      PathEpisodeProgress(path_episode_id: 1, missions: [
        PathMissionProgress(..mission, path_mission_id: 32_768),
      ]),
    ),
  )
    as "mission 32768 needs 16 bits"
  assert does_not_fit(
    path_episode_progress.encode(
      PathEpisodeProgress(path_episode_id: 1, missions: [
        PathMissionProgress(..mission, completed: 2),
      ]),
    ),
  )
    as "completed 2 needs 2 bits"
  assert does_not_fit(
    path_episode_progress.encode(
      PathEpisodeProgress(path_episode_id: 1, missions: [
        PathMissionProgress(..mission, state_word: 4_294_967_296),
      ]),
    ),
  )
    as "a progress value of 2^32 needs 33 bits"
  // A byte after the last field is left unread.
  assert path_episode_progress.decode(<<0x46, 0x00, 0x00, 0x00, 0x00>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the count 0 is no field"
  // A count that promises a mission the body lacks ends inside it.
  assert path_episode_progress.decode(<<0x1C, 0x40, 0x00, 0x00>>)
    == Error(bit_stream.EndOfData)
    as "the count 1 has no mission after it"
}

pub fn path_current_episode_round_trips_test() -> Nil {
  use <- owned_test.run(60_000)
  // Any 15 unused bits and any episode, in the client's order, read back as written.
  use #(unused, episode) <- qcheck.given(qcheck.tuple2(
    qcheck.bounded_int(from: 0, to: 32_767),
    qcheck.bounded_int(from: 0, to: 16_383),
  ))
  message_support.assert_codec(
    name: "0x6BF over any unused bits and episode",
    body: message_support.packed([#(15, unused), #(14, episode)]),
    value: PathCurrentEpisode(field_1: unused, path_episode_id: episode),
    encode: path_current_episode.encode,
    decode: path_current_episode.decode,
  )
  // The body the server sends: 15 zero bits, then episode 28 (28 << 15 = 0xE0000).
  message_support.assert_codec(
    name: "0x6BF of episode 28 with the unused bits 0",
    body: <<0x00, 0x00, 0x0E, 0x00>>,
    value: PathCurrentEpisode(field_1: 0, path_episode_id: 28),
    encode: path_current_episode.encode,
    decode: path_current_episode.decode,
  )
  // Episode 0 clears the current episode (`opcode.0x6bf`): it is a body like any other.
  message_support.assert_codec(
    name: "0x6BF of episode 0, which clears the current episode",
    body: <<0x00, 0x00, 0x00, 0x00>>,
    value: PathCurrentEpisode(field_1: 0, path_episode_id: 0),
    encode: path_current_episode.encode,
    decode: path_current_episode.decode,
  )
  assert does_not_fit(
    path_current_episode.encode(PathCurrentEpisode(
      field_1: 0,
      path_episode_id: 16_384,
    )),
  )
    as "episode 16384 needs 15 bits"
  assert does_not_fit(
    path_current_episode.encode(PathCurrentEpisode(
      field_1: 32_768,
      path_episode_id: 1,
    )),
  )
    as "the unused value 32768 needs 16 bits"
}

pub fn path_clear_message_has_an_empty_body_test() -> Nil {
  use <- owned_test.run(10_000)
  // The body is empty (`opcode.0x6b4`, ReadEmptyBody): the value is bare and writes no byte.
  message_support.assert_codec(
    name: "0x6B4 with its empty body",
    body: <<>>,
    value: PathClear,
    encode: path_clear.encode,
    decode: path_clear.decode,
  )
  // The codec refuses a byte after the empty body.
  assert path_clear.decode(<<0>>) == Error(bit_stream.TrailingBytes(1))
    as "one byte after the empty body is refused"
}

pub fn the_mission_progress_message_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(10_000)
  let progress =
    PathMissionProgress(
      path_mission_id: 1790,
      completed: 1,
      objective_word: 5,
      state_word: 1,
    )
  let body = <<0xfe, 0x86, 0x05, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00>>
  message_support.assert_vector(
    name: "vector.opcode.0x6bb.body",
    body:,
    value: PathMissionUpdate(mission: progress),
    encode: path_mission_update.encode,
    decode: path_mission_update.decode,
  )
  assert path_log.update_frame(progress:) == Frame(message_id: 0x06BB, body:)
    as "the server's frame of one mission's progress is that body"
}
