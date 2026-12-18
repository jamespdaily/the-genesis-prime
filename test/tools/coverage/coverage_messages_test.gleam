//// The coverage measure of the client's messages after the reports and window
//// requests are taken (`genesis_prime/link/dropped`). Expected values come from
//// these places.
//// - The rule of the measure's `partial` list: a handled type whose client
////   behaviour needs a server reply or state the engine lacks states it, with
////   its fact key (`measurement.status_of` gives `HandledWithGap`).
//// - The client's records of each message: the reply it waits for or the state
////   it lacks (`opcode.0x3ed` names reply 0x64D, `opcode.0x3ec` reply 0x64C,
////   `opcode.0x269` reply 0x26A, `opcode.0x18f` the trade begun by 0x192,
////   `opcode.0x180` the scanbot unit, `opcode.0x570` reply 0x56F, `opcode.0x12b`
////   the type 1 shared-challenge preference).
//// - 0x0072 is an id the client sends that no row takes yet, so the measure
////   counts it and the ranking lists it.
//// - The planted folder is written and read back as `unhandled_ranking_test`'s
////   is.

import genesis_prime/connection/connection as game_connection
import genesis_prime/platform/recording/wire_recording.{Accepted, Client, Read}
import gleam/int
import gleam/list
import gleam/string
import link/dropped_support.{type Recorded, Recorded}
import support/recording_support
import tools/coverage/engine
import tools/coverage/measurement.{Handled, HandledWithGap, Measured, TypeLine}
import tools/coverage/sent_message
import tools/coverage_support
import tools/owned_test
import tools/unhandled_ranking
import tools/wire_replay_support as wire
import unitest

/// The thirteen ids the reports and window requests take.
const dropped_ids = [
  0x023C, 0x0240, 0x023F, 0x023E, 0x023D, 0x0241, 0x012B, 0x0180, 0x03ED, 0x03EC,
  0x0269, 0x018F, 0x0570,
]

/// Each id taken with a stated gap: its fact key and words its reason holds.
const partial_ids = [
  #(0x03ED, "opcode.0x3ed", "0x64D"),
  #(0x03EC, "opcode.0x3ec", "0x64C"),
  #(0x0269, "opcode.0x269", "0x26A"),
  #(0x018F, "opcode.0x18f", "0x192"),
  #(0x0180, "opcode.0x180", "scanbot"),
  #(0x0570, "opcode.0x570", "0x56F"),
  #(0x012B, "opcode.0x12b", "shared-challenge"),
]

/// What the client sent, each recorded body of the thirteen ids, as it sends it:
/// 0x0241 on its own and the rest inside 0x038C.
fn as_sent(recorded: Recorded) -> BitArray {
  let Recorded(message_id:, body:, ..) = recorded
  case message_id {
    0x0241 -> wire.sent(id: message_id, body:)
    _ -> wire.carried(id: message_id, body:)
  }
}

pub fn a_flight_purchase_is_handled_with_the_ride_gap_stated_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("coverage")
  let routing = coverage_support.engine_named("Client message routing")
  let assert Measured(types:, ..) =
    measurement.from_values(
      engine: routing,
      values: sent_message.all(),
      starting: [],
    )
    as "the routing engine is measured over the ids the client sends"
  let assert Ok(TypeLine(status:, ..)) =
    list.find(types, fn(line) { line.type_number == 0x00FF })
    as "0x00FF is an id the client sends"
  let assert HandledWithGap(reason:, fact_key:, ..) = status
    as "0x00FF is handled with a stated gap: the player is not carried"
  assert fact_key == "opcode.0xff" as "the gap names the message's fact record"
  assert string.contains(reason, "not carried")
    as { "the reason says the ride is not built (" <> reason <> ")" }
  assert !string.contains(reason, "#") as "the reason names no issue"
}

pub fn a_random_roll_is_handled_with_the_group_gap_stated_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("coverage")
  let routing = coverage_support.engine_named("Client message routing")
  let assert Measured(types:, ..) =
    measurement.from_values(
      engine: routing,
      values: sent_message.all(),
      starting: [],
    )
    as "the routing engine is measured over the ids the client sends"
  let assert Ok(TypeLine(status:, ..)) =
    list.find(types, fn(line) { line.type_number == 0x071B })
    as "0x071B is an id the client sends"
  let assert HandledWithGap(reason:, fact_key:, ..) = status
    as "0x071B is handled with a stated gap: the result goes to the roller only"
  assert fact_key == "0x14040aa40"
    as "the gap names the client's print of a group member's roll"
  assert string.contains(reason, "roller only")
    as { "the reason says who is not told (" <> reason <> ")" }
  assert !string.contains(reason, "#") as "the reason names no issue"
}

pub fn dropped_ids_are_handled_and_the_missing_replies_are_stated_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("coverage")
  let routing = coverage_support.engine_named("Client message routing")
  let handled = engine.handled_client_message_ids()
  list.each(dropped_ids, fn(id) {
    assert list.contains(handled, id)
      as {
        dropped_support.named(message_id: id)
        <> " is a routing row, so the measure counts it"
      }
  })
  assert !list.contains(handled, 0x0072) as "0x0072 has no row"
  let assert Measured(types:, breaches:, ..) =
    measurement.from_values(
      engine: routing,
      values: sent_message.all(),
      starting: [],
    )
    as "the routing engine is measured over the ids the client sends"
  assert breaches == [] as "every handled id is one the client sends"
  list.each(partial_ids, fn(entry) {
    let #(id, fact_key, words) = entry
    let label = dropped_support.named(message_id: id)
    let assert Ok(TypeLine(status:, ..)) =
      list.find(types, fn(line) { line.type_number == id })
      as { label <> " is an id the client sends" }
    let assert HandledWithGap(reason:, fact_key: stated_key, ..) = status
      as { label <> " is handled with a stated gap, not done" }
    assert stated_key == fact_key
      as { label <> ": the gap names the client's record" }
    assert string.contains(reason, words)
      as {
        label <> ": the reason says what the client lacks (" <> reason <> ")"
      }
    assert !string.contains(reason, "#")
      as { label <> ": the reason names no issue" }
  })
  let partial_numbers = list.map(partial_ids, fn(entry) { entry.0 })
  list.each(dropped_ids, fn(id) {
    case list.contains(partial_numbers, id) {
      True -> Nil
      False -> {
        let assert Ok(TypeLine(status:, ..)) =
          list.find(types, fn(line) { line.type_number == id })
          as {
            dropped_support.named(message_id: id)
            <> " is an id the client sends"
          }
        assert status == Handled
          as {
            dropped_support.named(message_id: id)
            <> " needs nothing the engine lacks"
          }
      }
    }
  })
  assert list.any(types, fn(line) { line.type_number == 0x0072 })
    && !list.any(types, fn(line) {
      line.type_number == 0x0072 && line.status == Handled
    })
    as "0x0072 is an id the client sends and is not handled"
  // The ranking of a planted folder in which the client sent every recorded body
  // of the thirteen ids and 0x0072.
  use folder <- recording_support.in_folder
  let planted =
    wire.Planted(
      rule: game_connection.rule_name,
      seed: wire.seed(1),
      ordinal: 1,
    )
  let reads =
    list.append(list.map(dropped_support.recorded(), as_sent), [
      wire.carried(id: 0x0072, body: <<>>),
    ])
  wire.write(
    folder:,
    connections: [planted],
    steps: list.flatten([
      [wire.In(0, wire.now_at(1), Accepted)],
      list.index_map(reads, fn(bytes, index) {
        wire.In(0, wire.now_at(index + 2), Read(bytes))
      }),
      [wire.Closed(0, Client)],
    ]),
  )
  let ranking = unhandled_ranking.rank([folder])
  let #(lines, stopped) = #(ranking.lines, ranking.problems)
  assert stopped == [] as "the recording reads whole"
  let ranked =
    list.map(lines, fn(line) {
      let assert [_, id, ..] = string.split(string.trim(line), "  ")
      id
    })
  assert ranked == ["0x0072"]
    as "the thirteen ids are taken, so only 0x0072, which no row takes yet, is ranked"
}

/// The client's two combat log option messages: each id with the fact record
/// that holds its client evidence (the record the gap cites).
const combat_log_option_ids = [0x0248, 0x0249]

pub fn the_coverage_lists_0x248_and_0x249_as_handled_and_the_other_players_stand_in_as_a_gap_test() -> Nil {
  use <- owned_test.run(30_000)
  use <- unitest.tag("coverage")
  let routing = coverage_support.engine_named("Client message routing")
  let handled = engine.handled_client_message_ids()
  list.each(combat_log_option_ids, fn(id) {
    assert list.contains(handled, id)
      as {
        dropped_support.named(message_id: id)
        <> " is a routing row, so the measure counts it"
      }
  })
  let assert Measured(types:, ..) =
    measurement.from_values(
      engine: routing,
      values: sent_message.all(),
      starting: [],
    )
    as "the routing engine is measured over the ids the client sends"
  // The measure counts what the engine handles and what the client sends: each id the routing
  // engine reports is a handled line, no other line is handled, and there is one line for each
  // id the client sends.
  assert list.length(types) == list.length(sent_message.all())
    as "the measure has one line for each id the client sends"
  list.each(handled, fn(id) {
    let assert Ok(line) = list.find(types, fn(line) { line.type_number == id })
      as {
        dropped_support.named(message_id: id) <> " is an id the client sends"
      }
    assert measurement.is_handled(line.status)
      as {
        dropped_support.named(message_id: id)
        <> " is reported by the engine, so its line is handled"
      }
  })
  let handled_count =
    list.count(types, fn(line) { measurement.is_handled(line.status) })
  assert handled_count == list.length(list.unique(handled))
    as {
      int.to_string(handled_count)
      <> " handled lines are not the engine's "
      <> int.to_string(list.length(list.unique(handled)))
      <> " ids"
    }
  let facts = coverage_support.fact_file()
  list.each(combat_log_option_ids, fn(id) {
    let label = dropped_support.named(message_id: id)
    let assert Ok(TypeLine(status:, ..)) =
      list.find(types, fn(line) { line.type_number == id })
      as { label <> " is an id the client sends" }
    let assert HandledWithGap(reason:, fact_key:, ..) = status
      as { label <> " is handled with a stated gap, not done" }
    assert string.contains(reason, "hide other players is not applied")
      as {
        label
        <> ": the reason says the other-players flag does nothing ("
        <> reason
        <> ")"
      }
    assert !string.contains(reason, "#")
      as { label <> ": the reason names no issue" }
    assert coverage_support.has_record(facts:, key: fact_key)
      as { label <> ": the fact file holds no record " <> fact_key }
  })
}
