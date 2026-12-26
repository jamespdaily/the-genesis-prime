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
//// - The facts `opcode.0x637` (the server sends no answer to a player's move:
////   no echo, no 0x638 for a unit under the client's control and no 0x639),
////   `opcode.0x63a`, `opcode.0xd5`, `opcode.0x63b`, `opcode.0xfb` and
////   `opcode.0xfc` (the client waits for no answer to any of them), and the
////   place the next save writes: the last position the client sent in the
////   world's frame (`movement_command.position_bound`).
//// - The most bytes held, 131,070 and one read of 16,384: a server choice
////   (`client_connection.hold`).
//// - The camp: 0xBF 1 is answered with a 0x92 of 285 bytes, the countdown then
////   the cancel bit and every bonus 0 (`opcode.0x92`, `vector.opcode.0x92.body`),
////   0xBF 0 is never answered (`lua.ExitWindow.OnPlayerCampCancel`), 0xC0 is
////   taken only while a camp runs (`opcode.0xc0`), and the client's 0x594 with
////   the byte 01 returns it to character select (`vector.opcode.0x594.body`).
//// - What follows a save or a leave that got no answer, or the wrong one: a
////   save goes on, a leave of a map that is gone is done, any other is the
////   server's bug and ends the connection with reason 8 (the failure table of
////   the game connection's save and camp tests, `genesis_prime/character/character_ask`).

import bots/game_client
import character/world_entry_support
import connection/intent_support
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  AskMap, Ends, SaveDone, StopsWaiting, ToLink, WaitsForTheStop,
}
import genesis_prime/character/chat/dev_command
import genesis_prime/character/message as character_message
import genesis_prime/connection/intent
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/camp_countdown.{CampCountdown}
import genesis_prime/data/message/camp_finished.{CampFinished}
import genesis_prime/data/message/camp_request.{CampRequest}
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/fell_below_floor.{FellBelowFloor}
import genesis_prime/data/message/impact_severity.{ImpactSeverity}
import genesis_prime/data/message/move_speed_setting.{MoveSpeedSetting}
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_mode.{MovementMode}
import genesis_prime/data/message/movement_state_flags.{MovementStateFlags}
import genesis_prime/data/message/world_entry_options.{WorldEntryOptions}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/start_place
import genesis_prime/link/character_select
import genesis_prime/link/link.{Do, InCharacterSelect, Log as LinkLog, TimerDue} as game_link
import genesis_prime/link/message as link_message
import genesis_prime/link/routing.{
  AtCharacterSelect, AtWorld, BeforeHelloReply, InsideWorldMessage, OnItsOwn,
}
import genesis_prime/map/message as map_message
import genesis_prime/platform/client_connection.{type Link, Flow}
import genesis_prime/platform/socket/exchange.{Asking, Continue, Done}
import genesis_prime/platform/socket/frame.{type Frame, type FrameError}
import genesis_prime/platform/step/step.{
  Effects, EffectsThenAsk, Log, LogError, LogInfo, LogLine, LogWarning, Stop,
  TimerId,
}
import genesis_prime/platform/store/store.{
  ForMove, NothingSaved, PlaceRefused, PlaceSaved, Unavailable,
}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/movement/movement
import genesis_prime/unit/movement/movement_step
import genesis_prime/unit/out
import genesis_prime/unit/player/camp
import genesis_prime/unit/state as unit_state
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import link/dropped_support.{type Recorded, Recorded}
import support/character_rule_driver_support as driver
import support/character_tables
import support/connection_rule_support as support
import support/facts_support
import support/game_connection_support as connection_support
import tools/owned_test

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
          link:,
          now: step.Now(monotonic_ms: ms, filetime: 0),
          relinked: fn(link) { link },
          ended: client_connection.ended_at_once(
            session: link,
            about: step.no_one,
          ),
        )
      {
        Ok(link) -> first_charge_refused(link:, index: index + 1, times: rest)
        Error(Done(_, effects)) -> Some(#(index, effects))
        Error(Continue(..)) | Error(Asking(..)) ->
          panic as "a refused charge ends the connection"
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
        held: <<0:size({ held * 8 })>>,
        bytes: <<0:size({ read * 8 })>>,
        ended: client_connection.ended_at_once(session: Nil, about: step.no_one),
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
      Error(Continue(..)) | Error(Asking(..)) ->
        panic as "a refused read ends the connection"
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
        link: session.link,
        now: step.Now(monotonic_ms: 0, filetime: 0),
        relinked: fn(link) { Session(..session, link:) },
        ended: client_connection.ended_at_once(session:, about: step.no_one),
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

/// The unit of a Dominion character of the class 4 as its entry builds it.
fn entered() -> unit_state.State {
  let #(_, entered) =
    world_entry_support.entry(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 1),
    )
  entered
}

/// The movement message of this id and body as the unit takes it.
fn taken(
  entered entered: unit_state.State,
  message_id message_id: Int,
  body body: BitArray,
) -> #(unit_state.State, List(out.Out)) {
  let #(state, outs, _) =
    movement_step.take(
      entered:,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      movement: intent_support.movement(message_id:, body:),
    )
  #(state, outs)
}

/// Whether the unit wrote to the client, logged or ended the connection.
fn answered_or_ended(outs: List(out.Out)) -> Bool {
  list.any(outs, fn(unit_out) {
    case unit_out {
      out.Write(..) | out.Log(..) | out.End(..) -> True
      out.TellMap(..)
      | out.TellMove(..)
      | out.StartTimer(..)
      | out.CancelTimer(..)
      | out.ToCharacter(..) -> False
    }
  })
}

fn position_of(entered: unit_state.State) -> #(Float, Float, Float) {
  let place = movement.place(entered.movement)
  #(start_place.x(place), start_place.y(place), start_place.z(place))
}

pub fn the_players_movement_messages_are_taken_with_no_answer_and_the_last_position_kept_test() -> Nil {
  use <- owned_test.run(20_000)
  let moves = fn(x) {
    game_client.moves_body(client_clock: 1, commands: [
      game_client.position_command(x:, y: 2.5, z: 3.5),
    ])
  }
  let #(first, outs) =
    taken(entered: entered(), message_id: 0x0637, body: moves(1.5))
  assert !answered_or_ended(outs)
    as "opcode.0x637: the server sends nothing in answer, logs nothing and does not end the connection"
  assert position_of(first) == #(1.5, 2.5, 3.5) as "the move is kept"
  let #(second, outs) =
    taken(entered: first, message_id: 0x0637, body: moves(2.5))
  assert !answered_or_ended(outs)
  assert position_of(second) == #(2.5, 2.5, 3.5)
    as "every later move is read, and the last is where the player stands"
  let #(beyond, _) =
    taken(
      entered: second,
      message_id: 0x0637,
      body: game_client.moves_body(client_clock: 1, commands: [
        game_client.position_command(x: 40_000.0, y: 3000.0, z: -40_000.0),
      ]),
    )
  assert position_of(beyond) == #(40_000.0, 3000.0, -40_000.0)
    as "movement_command.position_bound: x and z beyond 32768 and y above 2048 come from the client's own frames at the edge, so they are kept as sent"
  let assert Ok(zone) =
    world_zone_changed.encode(WorldZoneChanged(
      old_world_zone_id: 6009,
      new_world_zone_id: 4962,
    ))
  let assert Ok(options) =
    world_entry_options.encode(WorldEntryOptions(
      input_flags: 4,
      combat_log_hides_other_players: 1,
      combat_log_hidden_kinds: 14,
    ))
  let assert Ok(speed) =
    move_speed_setting.encode(MoveSpeedSetting(move_speed: 2))
  let assert Ok(severity) =
    impact_severity.encode(ImpactSeverity(impact_severity: 0x40490FDB))
  let assert Ok(floor) =
    fell_below_floor.encode(FellBelowFloor(
      no_ground: 1,
      camera_x: 0x3F800000,
      camera_y: 0x40000000,
      camera_z: 0xC0400000,
    ))
  list.each(
    [
      #(0x063A, zone, "0x063A"),
      #(0x00D5, options, "0x00D5"),
      #(0x063B, speed, "0x063B"),
      #(0x00FB, severity, "0x00FB"),
      #(0x00FC, floor, "0x00FC"),
    ],
    fn(row) {
      let #(message_id, body, name) = row
      let #(_, outs) = taken(entered: second, message_id:, body:)
      assert !answered_or_ended(outs)
        as {
          name
          <> ": taken with nothing written or logged, the connection goes on"
        }
    },
  )
}

// ---- the camp: what each message is answered with, by whether a camp runs ----

/// The 0x92 the client waits for after a 0xBF 1: the countdown in 32 bits, then
/// 2248 zero bits (the cancel bit, the 32-bit experience and elder points and
/// the 15 currencies and 19 account currencies of 64 bits), 285 bytes
/// (`vector.opcode.0x92.body`).
fn countdown_frame(countdown_ms: Int) -> Frame {
  frame.Frame(message_id: 0x0092, body: <<
    countdown_ms:size(32)-little,
    0:size(2248),
  >>)
}

/// What a taken camp message writes, or the refusal.
fn camp_writes(
  taken: Result(#(camp.Camp, List(camp.Effect)), camp.Refusal),
) -> Result(List(camp.Effect), camp.Refusal) {
  case taken {
    Ok(#(_, effects)) -> Ok(effects)
    Error(refusal) -> Error(refusal)
  }
}

pub fn a_camp_message_is_answered_by_whether_a_camp_runs_and_the_countdown_is_the_one_given_test() -> Nil {
  use <- owned_test.run(5000)
  let start = intent_unit.CampAsked(request: CampRequest(start: 1))
  let cancel = intent_unit.CampAsked(request: CampRequest(start: 0))
  let finish = intent_unit.CampOver(finished: CampFinished)
  let taking = fn(from, asked) {
    camp.take(camp: from, asked:, countdown_ms: 12_345)
  }
  let assert Ok(#(running, _)) = taking(camp.none(), start)
  let assert Ok(#(cancelled, _)) = taking(running, cancel)
  let runs = fn(state) { camp.finished(camp: state) == Ok(camp.Finished) }
  let answered = Ok([camp.Write(frame: countdown_frame(12_345))])
  // #(the camp before, the message, what it writes, whether a camp runs after, reason)
  let rows = [
    #(
      camp.none(),
      start,
      answered,
      True,
      "opcode.0xbf: 0xBF 1 starts a camp and is answered with the 0x92",
    ),
    #(
      running,
      start,
      answered,
      True,
      "opcode.0xbf: a second 0xBF 1 restarts the client's countdown, so it is answered, and it is still one camp",
    ),
    #(
      running,
      cancel,
      Ok([]),
      False,
      "lua.ExitWindow.OnPlayerCampCancel: the client cleared its own camp, and a cancelling 0x92 would be answered by another 0xBF 0 without end",
    ),
    #(
      camp.none(),
      cancel,
      Ok([]),
      False,
      "lua.ExitWindow.OnPlayerCampCancel: the exit window sends 0xBF 0 after any cancelling 0x92, with no camp running: nothing written",
    ),
    #(
      running,
      finish,
      Ok([camp.LeaveWorld]),
      True,
      "opcode.0xc0: a camp that runs is finished, whenever the 0xC0 comes (a Quit sends it at once after the 0x92)",
    ),
  ]
  list.each(rows, fn(row) {
    let #(before, asked, writes, runs_after, reason) = row
    let taken = taking(before, asked)
    assert camp_writes(taken) == writes as reason
    let assert Ok(#(after, _)) = taken as reason
    assert runs(after) == runs_after as { reason <> ": a camp runs after" }
  })
  assert camp_writes(taking(camp.none(), finish))
    == Error(camp.FinishedWithNoCamp)
    as "opcode.0xc0: the client sends 0xC0 only while a camp runs, so with none it is refused"
  assert camp_writes(taking(cancelled, finish))
    == Error(camp.FinishedWithNoCamp)
    as "opcode.0xc0: a camp the client cancelled is no camp"
  // The countdown is the one given, whatever it is, under 60 s
  // (opcode.0x92.countdown_range), with the cancel bit and every bonus 0.
  list.each([0, 1, 12_345, 59_999], fn(countdown_ms) {
    let assert Ok(#(_, [camp.Write(frame:)])) =
      camp.take(camp: camp.none(), asked: start, countdown_ms:)
    assert frame == countdown_frame(countdown_ms)
      as "opcode.0x92: the countdown in ms, then the cancel bit and every bonus 0"
    assert bit_array.byte_size(frame.body) == 285
    let assert Ok(decoded) = camp_countdown.decode(frame.body)
    assert decoded
      == CampCountdown(
        countdown_ms:,
        cancel: 0,
        experience: 0,
        elder_points: 0,
        currencies: <<0:size(960)>>,
        account_currencies: <<0:size(1216)>>,
      )
      as "opcode.0x92: 15 currencies and 19 account currencies of 64 bits, none given"
  })
}

pub fn a_move_leaves_a_camp_running_and_the_place_a_camp_saves_is_the_last_one_moved_to_test() -> Nil {
  use <- owned_test.run(20_000)
  let assert Ok(#(running, _)) =
    camp.take(
      camp: camp.none(),
      asked: intent_unit.CampAsked(request: CampRequest(start: 1)),
      countdown_ms: 12_345,
    )
  let camping = unit_state.State(..entered(), camp: running)
  let moves = fn(x) {
    game_client.moves_body(client_clock: 1, commands: [
      game_client.position_command(x:, y: 2.5, z: 3.5),
    ])
  }
  let #(first, _) =
    taken(entered: camping, message_id: 0x0637, body: moves(1.5))
  let #(second, _) = taken(entered: first, message_id: 0x0637, body: moves(7.5))
  assert second.camp == running
    as "lua.ExitWindow.OnCancel: nothing cancels the camp on the client but its exit window, so moving leaves it running"
  assert camp.finished(camp: second.camp) == Ok(camp.Finished)
    as "and the 0xC0 that follows is taken"
  assert position_of(second) == #(7.5, 2.5, 3.5)
    as "the place the camp's final report carries is the last one the client said the player stood at"
}

// ---- what follows a save or a leave that got no answer, or the wrong one ----

pub fn a_save_or_a_leave_that_got_no_answer_or_the_wrong_one_ends_by_its_row_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let held = fn(kind) {
    character.State(..entered.character, asking: Some(kind))
  }
  let answered = fn(outcome) { character_message.Answered(outcome:) }
  let saving = fn(then) { character_ask.SavingPlace(then:) }
  let lost = after_save.Leaving(notice: Some(LostUserServer))
  let leaving = character_ask.LeavingMap(then: character_ask.ToCharacterSelect)
  let warned = fn(text) { character_rule.Log(level: LogWarning, text:) }
  let to_leave = AskMap(message: map_message.Leave(unit:), kind: leaving)
  // The outcome, its reason and the warning: a store that never took the request saved nothing;
  // one that gave no answer in time may have committed the place.
  let no_answers = [
    #(
      character_ask.Answered(answer: Unavailable),
      "the store is unavailable",
      "the place was not saved: the store is unavailable",
    ),
    #(
      character_ask.NotRunning,
      "the store was not running",
      "the place was not saved: the store was not running",
    ),
    #(
      character_ask.NoAnswerInTime,
      "the store gave no answer in time",
      "whether the place was saved is unknown: the store gave no answer in time",
    ),
    #(
      character_ask.EndedBeforeAnswer,
      "the store ended before it answered",
      "the place was not saved: the store ended before it answered",
    ),
  ]
  let not_a_saves = "the answer is none a save of the player's place asked for"
  let not_the_leaves = "the answer is none the leave of the map asked for"
  // The answers none of a save's: a map's, another process's, the store's of
  // something else.
  let wrong_for_a_save = [
    character_ask.Misdirected,
    character_ask.Mapped(answer: map_message.Left),
    character_ask.Answered(answer: store.ForItems(answer: store.ItemsSaved)),
  ]
  // The answers none of a leave's: the store's, another process's, the map's
  // of something else.
  let wrong_for_a_leave = [
    character_ask.Misdirected,
    character_ask.Answered(answer: ForMove(answer: PlaceSaved)),
    character_ask.Answered(answer: Unavailable),
    character_ask.Mapped(answer: map_message.Retire),
  ]
  let rows =
    list.flatten([
      // A 60 s save: the player goes on.
      list.map(no_answers, fn(no_answer) {
        #(
          "a 60 s save with no answer goes on with a warning: " <> no_answer.1,
          saving(after_save.Playing),
          no_answer.0,
          [warned(no_answer.2), SaveDone(then: after_save.Playing)],
        )
      }),
      // The save of a connection that is ending: it ends all the same.
      list.map(no_answers, fn(no_answer) {
        #(
          "the save of an end with no answer goes on to the end with a warning: "
            <> no_answer.1,
          saving(lost),
          no_answer.0,
          [warned(no_answer.2), SaveDone(then: lost)],
        )
      }),
      // The camp's save: the leave of the map follows.
      list.map(no_answers, fn(no_answer) {
        #(
          "the camp's save with no answer goes on to the leave with a warning: "
            <> no_answer.1,
          saving(after_save.Camped),
          no_answer.0,
          [warned(no_answer.2), to_leave],
        )
      }),
      list.map(wrong_for_a_save, fn(wrong) {
        #(
          "an answer none a 60 s save asked for is the server's bug",
          saving(after_save.Playing),
          wrong,
          [Ends(level: LogError, text: not_a_saves)],
        )
      }),
      list.map(wrong_for_a_save, fn(wrong) {
        #(
          "an answer none the camp's save asked for is the server's bug, with no leave",
          saving(after_save.Camped),
          wrong,
          [Ends(level: LogError, text: not_a_saves)],
        )
      }),
      list.map(wrong_for_a_save, fn(wrong) {
        #(
          "an answer none an end's save asked for is the server's bug, and the end goes on",
          saving(lost),
          wrong,
          [
            character_rule.Log(level: LogError, text: not_a_saves),
            SaveDone(then: lost),
          ],
        )
      }),
      [
        #(
          "the server stopping during a 60 s save leaves the player in the world",
          saving(after_save.Playing),
          character_ask.StoppedWaiting,
          [WaitsForTheStop],
        ),
        #(
          "the server stopping during the camp's save stops the connection",
          saving(after_save.Camped),
          character_ask.StoppedWaiting,
          [StopsWaiting],
        ),
        #(
          "the server stopping during an end's save with no time to ask again goes on to the end with a warning",
          saving(lost),
          character_ask.StoppedWaiting,
          [
            warned(
              "the place was not saved: the server's stop was noted before the ask",
            ),
            SaveDone(then: lost),
          ],
        ),
        #(
          "the server stopping during the leave stops the connection",
          leaving,
          character_ask.StoppedWaiting,
          [StopsWaiting],
        ),
        #(
          "a leave with no answer in time ends the connection with a warning",
          leaving,
          character_ask.NoAnswerInTime,
          [Ends(level: LogWarning, text: "the map gave no answer in time")],
        ),
      ],
      list.map(wrong_for_a_leave, fn(wrong) {
        #(
          "an answer none the leave asked for is the server's bug",
          leaving,
          wrong,
          [Ends(level: LogError, text: not_the_leaves)],
        )
      }),
    ])
  list.each(rows, fn(row) {
    let #(name, kind, outcome, expected) = row
    let #(_, outs) =
      driver.steps(state: held(kind), rules:, messages: [answered(outcome)])
    assert outs == expected as name
  })
  // The store's answer to a save that changed nothing is a note, and one the
  // database refused is a bug: the player goes on either way.
  let #(_, outs) =
    driver.steps(state: held(saving(after_save.Playing)), rules:, messages: [
      answered(character_ask.Answered(answer: ForMove(answer: NothingSaved))),
    ])
  let assert [character_rule.Log(level: LogInfo, text:), SaveDone(..)] = outs
    as "a save that changed nothing is an info line, then the player goes on"
  assert string.contains(text, "changed nothing")
  let #(_, outs) =
    driver.steps(state: held(saving(after_save.Playing)), rules:, messages: [
      answered(
        character_ask.Answered(
          answer: ForMove(answer: PlaceRefused(
            constraint: "character_position_is_finite",
          )),
        ),
      ),
    ])
  let assert [
    character_rule.Log(level: LogError, text:),
    character_rule.Log(level: LogWarning, ..),
    SaveDone(then: after_save.Playing),
  ] = outs
    as "a place the database refused is an error line naming the constraint and a warning that the place was not saved, then the player goes on"
  assert string.contains(text, "character_position_is_finite")
  // An end while an ask is out saves the place only while the player stands
  // in the world with nothing of its own saving it.
  let no_end_saves = [
    #(saving(after_save.Camped), "a save"),
    #(leaving, "the leave of a camp"),
    #(character_ask.Loading, "the load of the character"),
    #(character_ask.Joining, "the join of a map"),
  ]
  list.each(no_end_saves, fn(row) {
    assert !character_ask.end_saves(kind: row.0)
      as { row.1 <> ": the last save stands, a second would be one too many" }
  })
  let end_saves = [
    #(
      character_ask.Granting(grant: dev_command.Grant(
        currency_type_id: 1,
        held: 5,
      )),
      "a currency set",
    ),
    #(
      character_ask.Summoning(creature2_id: Creature2Id(1), level: None),
      "a summon",
    ),
    #(
      character_ask.Tradeskilling(
        changes: [],
        facts: facts_support.none(),
        seq: 0,
      ),
      "a tradeskill save",
    ),
    #(character_ask.SavingAchievements(changes: []), "an achievement save"),
  ]
  list.each(end_saves, fn(row) {
    assert character_ask.end_saves(kind: row.0)
      as { row.1 <> ": the player stands in the world, so its place is saved" }
  })
}

pub fn a_camp_whose_save_got_no_answer_still_leaves_the_map_and_ends_in_0x594_with_the_byte_01_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let unit = entered.unit.address
  let report =
    unit_report.Report(
      revision: 1,
      place: entered.unit.entered_at,
      health: Some(90),
    )
  let answered = fn(outcome) { character_message.Answered(outcome:) }
  // A save with no answer is asked again, five asks in all (`save_retry.periodic_tries`), and
  // the camp leaves once the fifth has none either.
  let unanswered = answered(character_ask.NoAnswerInTime)
  let asked_again = [character_message.SaveRetry, unanswered]
  list.each(
    [
      #("the store answered", [
        answered(character_ask.Answered(answer: ForMove(answer: PlaceSaved))),
      ]),
      #(
        "the store gave no answer",
        list.flatten([
          [unanswered],
          asked_again,
          asked_again,
          asked_again,
          asked_again,
        ]),
      ),
    ],
    fn(save) {
      let #(camping, _) =
        driver.steps(state: entered.character, rules:, messages: [
          character_message.Save(then: after_save.Camped),
        ])
      let assert Some(character.Pulling(request:, ..)) = camping.pulling
      let #(saving, _) =
        driver.steps(state: camping, rules:, messages: [
          character_message.Reported(from: unit, request:, report:),
        ])
      let #(leaving, outs) =
        driver.steps(state: saving, rules:, messages: save.1)
      let assert [AskMap(message: map_message.Leave(..), ..)] =
        list.filter(outs, fn(out) {
          case out {
            AskMap(..) -> True
            _ -> False
          }
        })
        as { save.0 <> ": the map is asked to take the player out" }
      let #(_, outs) =
        driver.steps(state: leaving, rules:, messages: [
          answered(character_ask.Mapped(answer: map_message.Left)),
          driver.unit_ended(unit),
        ])
      // The stay's timers are cancelled as the unit is gone, for a claim made again while the
      // camp waited starts them again.
      assert outs
        == [
          character_rule.CancelsStayTimers,
          ToLink(
            link_message.ToSelect(frames: [
              frame.Frame(message_id: 0x0594, body: <<1>>),
            ]),
          ),
        ]
        as {
          save.0
          <> ": vector.opcode.0x594.body: the byte 01 is the bit set and reason 0, which returns the client to character select"
        }
    },
  )
}

// ---- the link: a timer it did not start ----

pub fn a_save_timer_firing_in_character_select_is_a_bug_that_ends_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let selecting =
    game_link.staged(
      settings: connection_state.link_settings(connection_support.settings()),
      connection: step.ConnectionId(1),
      cipher: connection_support.keyed(),
      stage: InCharacterSelect(
        holder: connection_support.holder(),
        select: character_select.new(),
      ),
    )
  let #(_, outs) =
    game_link.step(
      selecting,
      step.Now(monotonic_ms: support.now_ms, filetime: 0),
      TimerDue(TimerId(2)),
    )
  assert outs
    == [
      LinkLog(level: LogError, text: "a timer the rule did not start fired"),
      Do(Stop),
    ]
    as "no player is in the world, so no save timer runs: the 60 s timer firing is no timer the link started, and ends the connection with an error and nothing written"
}

// ---- the messages of the client's old world, after its camp ----

pub fn the_old_worlds_0x7ea_0x549_0xbf_and_0xc0_are_taken_at_no_stage_before_the_world_test() -> Nil {
  use <- owned_test.run(5000)
  // opcode.0x594.world_teardown: the client's old world may send 0x7EA and
  // 0x549 around its 0x7E0, and its camp messages are taken in the world only.
  list.each([0x07EA, 0x0549, 0x00BF, 0x00C0], fn(message_id) {
    list.each([BeforeHelloReply, AtCharacterSelect], fn(stage) {
      list.each([OnItsOwn, InsideWorldMessage], fn(arrival) {
        assert routing.route(stage:, arrival:, message_id:) == Error(Nil)
          as {
            "0x"
            <> int.to_base16(message_id)
            <> " has no row at character select: the link logs it as unhandled"
          }
      })
    })
  })
  list.each([OnItsOwn, InsideWorldMessage], fn(arrival) {
    assert routing.route(stage: AtWorld, arrival:, message_id: 0x0549)
      == Error(Nil)
      as "0x549 has no row in the world either"
  })
}

// ---- a movement message the client's code never sends ----

pub fn a_movement_message_the_clients_code_never_sends_ends_the_connection_and_keeps_nothing_of_itself_test() -> Nil {
  use <- owned_test.run(20_000)
  let before = entered()
  let moves = fn(commands) {
    game_client.moves_body(client_clock: 1, commands:)
  }
  let assert Ok(speed) =
    move_speed_setting.encode(MoveSpeedSetting(move_speed: 3))
  // #(message, body, the refusal the client's own code would never send, reason)
  let rows = [
    #(
      0x0637,
      moves([game_client.position_command(x: 0.0, y: -2048.5, z: 0.0)]),
      movement.BelowTheWorld(y: -2048.5),
      "movement_command.position_bound: a height below -2048",
    ),
    #(
      0x0637,
      moves([movement_command.StateFlags(MovementStateFlags(flags: 0x40000))]),
      movement.UnknownStateFlags(flags: 0x40000),
      "movement_command.kind_24: state flags above 0x3ffff",
    ),
    #(
      0x0637,
      moves([movement_command.Mode(MovementMode(mode: 2))]),
      movement.UnknownMode(mode: 2),
      "movement_command.kind_27: a mode other than 0, 1 and 3",
    ),
    #(
      0x0637,
      moves([
        game_client.position_command(x: 99.0, y: 99.0, z: 99.0),
        movement_command.Mode(MovementMode(mode: 2)),
      ]),
      movement.UnknownMode(mode: 2),
      "a refused command after a good one: nothing of the message is kept",
    ),
    #(
      0x063B,
      speed,
      movement.UnknownSpeedSetting(setting: 3),
      "0x140c45dd0: a move speed setting above 2",
    ),
  ]
  list.each(rows, fn(row) {
    let #(message_id, body, refusal, reason) = row
    let #(after, outs) = taken(entered: before, message_id:, body:)
    assert outs == [out.End(text: movement.describe(refusal:), notice: None)]
      as { reason <> ": the connection ends with the line and no notice" }
    assert after == before
      as {
        reason <> ": the unit is as it was, so the last good place is saved"
      }
  })
}
