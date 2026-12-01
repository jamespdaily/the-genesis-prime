//// The decisions of the game connection's limits on what a client may send,
//// at the layer that makes them: the rate bucket (`client_connection.charge`),
//// the bytes held (`client_connection.hold`), and the frame loop that reads
//// the client's frames (`client_connection.drive` over `frame.take`).
//// Expected values come from these places.
//// - The bucket's rule (`client_connection.Bucket`): a client that has sent
////   nothing for a while may send `burst` at once, the bucket fills by
////   `per_second` a second, and the clock never counts a time before the last
////   one a second time.
//// - The client's frame size limit, 131,070 bytes (MessageSizeLimit
////   0x140335ec0), and its length field: four bytes, little-endian, counting
////   the whole frame (0x140331620).
//// - The client's own reader refuses a body of another size than the layout
////   of each message it sends (the layouts in `opcode.0x23c.body`,
////   `opcode.0x240.body`, `opcode.0x23f.body`, `opcode.0x23d`, `opcode.0x12b`,
////   `opcode.0x180`, `opcode.0x570` and the empty ones), tried on each body
////   of the thirteen dropped messages the client was seen to send
////   (`dropped_support`).
//// - The most bytes held, 131,070 and one read of 16,384: a server choice
////   (`client_connection.hold`).

import dropped_support.{type Recorded, Recorded}
import genesis_prime/client_connection.{type Link, Flow}
import genesis_prime/connection/exchange.{Continue, Done}
import genesis_prime/connection/frame.{type Frame, type FrameError}
import genesis_prime/game/intent
import genesis_prime/step.{
  Effects, EffectsThenAsk, Log, LogError, LogLine, LogWarning, Stop,
}
import gleam/bit_array
import gleam/list
import gleam/option.{type Option, None, Some}
import intent_support
import owned_test

type Effects =
  List(step.Effect(step.ConnectionEffect(exchange.Request(Nil))))

/// The link of a connection accepted at 0 ms with a full bucket.
fn link_with(burst burst: Int, per_second per_second: Int) -> Link {
  let assert Ok(bucket) =
    client_connection.bucket(burst:, per_second:, longest_wait_ms: 0)
    as "a bucket that holds one and fills by one a second at least"
  client_connection.link(
    connection: step.ConnectionId(1),
    peer: step.Peer(address: "127.0.0.1", port: 1),
    seed: <<0>>,
    ordinal: 1,
    bucket:,
    now: step.Now(monotonic_ms: 0, filetime: 0),
  )
}

/// The index of the first frame the bucket refuses when frame `i` is counted
/// at `times[i]` ms, and the effects that refusal gives.
fn first_charge_refused(
  link link: Link,
  index index: Int,
  times times: List(Int),
) -> Option(#(Int, Effects)) {
  case times {
    [] -> None
    [ms, ..rest] ->
      case
        client_connection.charge(
          session: link,
          link:,
          now: step.Now(monotonic_ms: ms, filetime: 0),
          about: step.no_one,
          relinked: fn(link) { link },
        )
      {
        Ok(link) -> first_charge_refused(link:, index: index + 1, times: rest)
        Error(Done(_, effects)) -> Some(#(index, effects))
        Error(_) -> panic as "a refused charge ends the connection"
      }
  }
}

/// The time of frame `k` of a client that sends at exactly `per_second`: the
/// first whole millisecond by which k / `per_second` seconds have passed.
fn due(per_second per_second: Int, k k: Int) -> Int {
  { k * 1000 + per_second - 1 } / per_second
}

pub fn the_rate_bucket_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    // #(name, burst, per_second, times of the frames in ms, index refused)
    #(
      "a full burst is taken and one more in the same millisecond is refused",
      5,
      2,
      list.repeat(0, 6),
      Some(5),
    ),
    #(
      "a client that waited an hour has the burst again and no more",
      5,
      2,
      list.flatten([list.repeat(0, 5), list.repeat(3_600_000, 6)]),
      Some(10),
    ),
    #(
      "a frame sent at exactly the rate is taken however many came before, and one a millisecond early is refused",
      2,
      3,
      list.flatten([
        [0, 0],
        list.index_map(list.repeat(Nil, 10_000), fn(_, index) {
          due(per_second: 3, k: index + 1)
        }),
        [due(per_second: 3, k: 10_001) - 1],
      ]),
      Some(10_002),
    ),
    #(
      "an input with an earlier time credits no time twice",
      3,
      100,
      [10, 0, 10, 10],
      Some(3),
    ),
    #(
      "an input with an earlier time still takes the frames the bucket holds",
      3,
      100,
      [10, 0, 10],
      None,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, burst, per_second, times, expected) = row
    case
      first_charge_refused(
        link: link_with(burst:, per_second:),
        index: 0,
        times:,
      )
    {
      None -> {
        assert expected == None as name
      }
      Some(#(index, effects)) -> {
        assert Some(index) == expected as name
        assert effects
          == [
            Log(LogLine(
              level: LogWarning,
              text: "the client sent faster than the rate allows",
              about: step.no_one,
            )),
            Stop,
          ]
          as {
            name <> ": a warning and the end, nothing written to the client"
          }
      }
    }
  })
}

/// The most the connection holds: 131,070 bytes of one whole frame
/// (MessageSizeLimit 0x140335ec0) and 16,384 of one read.
const held_limit = 147_454

pub fn the_bytes_held_rows_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [
    // #(name, bytes held, bytes read, refused)
    #("bytes up to the limit are kept", 0, held_limit, False),
    #(
      "the held bytes and the read together up to the limit",
      100_000,
      47_454,
      False,
    ),
    #("a read of nothing at the limit", held_limit, 0, False),
    #("one byte past the limit in one read", 0, held_limit + 1, True),
    #("one byte past the limit over two reads", held_limit, 1, True),
  ]
  list.each(rows, fn(row) {
    let #(name, held, read, refused) = row
    let result =
      client_connection.hold(
        session: Nil,
        held: <<0:size({ held * 8 })>>,
        bytes: <<0:size({ read * 8 })>>,
        about: step.no_one,
      )
    case result {
      Ok(kept) -> {
        assert !refused as name
        assert bit_array.byte_size(kept) == held + read as name
      }
      Error(Done(_, effects)) -> {
        assert refused as name
        let assert [Log(LogLine(level:, ..)), Stop] = effects
          as { name <> ": one log line, then the end, nothing written" }
        assert level == LogError
          as { name <> ": a client that is no client is an error" }
      }
      Error(_) -> panic as "a refused read ends the connection"
    }
  })
}

/// A connection as the frame loop sees it: its unread bytes, its link and the
/// message ids of the frames taken.
type Session {
  Session(pending: BitArray, link: Link, taken: List(Int))
}

/// The frame loop over real frames and a real bucket: each frame taken is
/// recorded by its id, an error in the bytes ends the connection with its
/// sentence as an error line.
fn frame_flow() -> client_connection.Flow(
  Session,
  Frame,
  FrameError,
  Session,
  Nil,
) {
  Flow(
    pending: fn(session: Session) { session.pending },
    take: frame.take,
    taking: fn(session: Session, whole: Frame, rest) {
      Continue(
        Session(..session, pending: rest, taken: [
          whole.message_id,
          ..session.taken
        ]),
        [],
      )
    },
    refused: fn(session, error) {
      Done(session, [
        Log(LogLine(
          level: LogError,
          text: frame.describe(error:),
          about: step.no_one,
        )),
        Stop,
      ])
    },
    charged: fn(session: Session) {
      client_connection.charge(
        session:,
        link: session.link,
        now: step.Now(monotonic_ms: 0, filetime: 0),
        about: step.no_one,
        relinked: fn(link) { Session(..session, link:) },
      )
    },
    asking: fn(_) { False },
    connected: fn(session) { session },
  )
}

/// What a read of `bytes` does to a session: the session and whether the
/// connection ended.
fn read(session: Session, bytes: BitArray) -> #(Session, Bool) {
  let session =
    Session(..session, pending: <<session.pending:bits, bytes:bits>>)
  let #(session, taken) =
    client_connection.drive(session:, flow: frame_flow(), carried: [])
  let effects = case taken {
    Effects(effects) | EffectsThenAsk(effects, _) -> effects
  }
  #(session, list.contains(effects, Stop))
}

/// `count` bare pings (0x0000 with one byte of body): 7 bytes each.
fn pings(count count: Int) -> BitArray {
  let assert Ok(ping) = frame.encode(0x0000, <<0>>)
  bit_array.concat(list.repeat(ping, count))
}

/// Feeds the bytes one at a time until a read ends the connection: how many
/// bytes were fed and how many frames were taken.
fn fed_byte_by_byte(
  session session: Session,
  bytes bytes: BitArray,
  fed fed: Int,
) -> #(Int, Int) {
  case bytes {
    <<byte, rest:bytes>> -> {
      let #(session, ended) = read(session, <<byte>>)
      case ended {
        True -> #(fed + 1, list.length(session.taken))
        False -> fed_byte_by_byte(session:, bytes: rest, fed: fed + 1)
      }
    }
    _ -> #(fed, list.length(session.taken))
  }
}

pub fn the_frames_are_counted_whole_however_the_bytes_were_split_test() -> Nil {
  use <- owned_test.run(10_000)
  let fresh =
    Session(pending: <<>>, link: link_with(burst: 4, per_second: 1), taken: [])
  let #(whole, ended) = read(fresh, pings(count: 7))
  assert ended as "the 5th frame past a bucket of 4 ends the connection"
  assert list.length(whole.taken) == 4
    as "the 4 frames of the burst are taken in one read"
  assert fed_byte_by_byte(session: fresh, bytes: pings(count: 7), fed: 0)
    == #(5 * 7, 4)
    as "a ping is 7 bytes: fed one at a time, the 5th frame ends the connection on its last byte and no earlier, with the same 4 taken"
}

pub fn a_frame_length_is_refused_as_the_client_reader_would_test() -> Nil {
  use <- owned_test.run(10_000)
  let rows = [
    // #(name, bytes read after two pings, ended)
    #(
      "131,070 is the biggest length: the connection waits for the rest",
      <<0xFE, 0xFF, 0x01, 0x00, 0, 0>>,
      False,
    ),
    #(
      "131,071 is refused with its four length bytes, before the frame's bytes are waited for",
      <<0xFF, 0xFF, 0x01, 0x00>>,
      True,
    ),
    #("a length below the six header bytes is refused", <<5, 0, 0, 0>>, True),
  ]
  list.each(rows, fn(row) {
    let #(name, bytes, expected_end) = row
    let fresh =
      Session(
        pending: <<>>,
        link: link_with(burst: 10, per_second: 10),
        taken: [],
      )
    let #(session, ended) = read(fresh, <<pings(count: 2):bits, bytes:bits>>)
    assert ended == expected_end as name
    assert list.length(session.taken) == 2
      as { name <> ": the frames before are taken first" }
  })
}

/// Every recorded body one byte longer and, where it has bytes, one byte shorter.
fn wrong_sizes(recorded: Recorded) -> List(#(BitArray, String)) {
  let Recorded(body:, what:, ..) = recorded
  let longer = #(<<body:bits, 0>>, what <> ", one byte longer")
  case body {
    <<>> -> [longer]
    _ -> [
      longer,
      #(intent_support.cut_short(body), what <> ", one byte shorter"),
    ]
  }
}

pub fn a_body_of_a_dropped_message_of_another_size_is_refused_by_its_own_id_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(dropped_support.recorded(), fn(recorded) {
    list.each(wrong_sizes(recorded), fn(wrong) {
      let #(body, what) = wrong
      let named =
        dropped_support.named(message_id: recorded.message_id) <> ", " <> what
      assert intent_support.refused_as_undecoded(
        outcome: intent.for_link(message_id: recorded.message_id, body:),
        message_id: recorded.message_id,
      )
        as { named <> ": the client's reader refuses it" }
    })
  })
}
